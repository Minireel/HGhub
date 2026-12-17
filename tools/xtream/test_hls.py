"""HTTP playback contract. The player may only follow URLs on the relay."""
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Event, Thread
from unittest import TestCase
from urllib.error import HTTPError
from urllib.parse import urljoin, urlsplit
from urllib.request import Request, urlopen

from relay import Sessions
from server import Server


class Origin(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        root = f"http://127.0.0.1:{self.server.server_port}/hpp/"
        media = self.path == "/hpp/data"
        if self.path == "/hpp/main":
            data = f"#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=128000\n{root}variant\n".encode()
        elif self.path == "/hpp/variant":
            data = ("#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:1,\n"
                    f"{root}data\n#EXT-X-ENDLIST\n").encode()
        elif media:
            data = self.server.segment
        else:
            return self.send_error(404)
        header = self.headers.get("Range")
        self.server.requests.append((self.path, header, self.headers.get("If-Range")))
        if self.path == "/hpp/variant" and self.server.always_partial:
            header = "bytes=0-"
        self.send_response(206 if header else 200)
        if header:
            first, last = header.removeprefix("bytes=").split("-")
            start, end = int(first), int(last) if last else len(data) - 1
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(data)}")
            data = data[start:end + 1]
        self.send_header("Content-Type", "video/mp2t" if media else "application/vnd.apple.mpegurl")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


@contextmanager
def running(server):
    with server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield server
        finally:
            server.shutdown()
            thread.join()


SAMPLE = b"test-segment"


@contextmanager
def fixture(address=("127.0.0.1", 0), segment=SAMPLE):
    with running(ThreadingHTTPServer(("127.0.0.1", 0), Origin)) as origin:
        origin.segment, origin.requests = segment, []
        origin.always_partial = False

        class Host:
            def send(self, action, **kwargs):
                return dict(url=f"http://127.0.0.1:{origin.server_port}/hpp/main",
                            format="hls", sessionId="fake")

            def listing(self, live):
                return None, None, {1: ("live", "channel")}

        host = Host()
        with running(Server(address, {"viewer": ("test", host, Sessions(host))})) as relay:
            yield relay, origin


class Playback(TestCase):
    def follow(self, url, byte_range):
        request = Request(url, headers={"Range": byte_range, "If-Range": '"old"'})
        with urlopen(request, timeout=5) as reply:
            body = reply.read().decode()
            self.assertNotIn("127.0.0.1", body, f"unrewritten HTTP {reply.status} playlist")
            self.assertEqual(reply.status, 200)
            self.assertIsNone(reply.headers.get("Content-Range"))
            self.assertTrue(body.startswith("#EXTM3U"))
            link, = [line for line in body.splitlines() if line and not line.startswith("#")]
            target = urljoin(url, link)
            self.assertEqual(urlsplit(target).netloc, urlsplit(url).netloc)
            self.assertTrue(urlsplit(target).path.startswith("/resource/"))
            return target

    def play(self, base, segment):
        child = self.follow(base + "/live/viewer/test/1.m3u8", "bytes=0-")
        for value in ("bytes=0-", "bytes=5-9"):
            with self.subTest(byte_range=value):
                media = self.follow(child, value)
                with urlopen(media, timeout=5) as reply:
                    self.assertEqual(reply.read(), segment)
                with urlopen(Request(media, headers={"Range": "bytes=2-5"}), timeout=5) as reply:
                    self.assertEqual(reply.status, 206)
                    self.assertEqual(reply.headers["Content-Range"], f"bytes 2-5/{len(segment)}")
                    self.assertEqual(reply.read(), segment[2:6])

    def test_nested_playlist(self):
        with fixture() as (relay, origin):
            self.play(f"http://127.0.0.1:{relay.server_port}", origin.segment)
            variants = [req[1:] for req in origin.requests if req[0] == "/hpp/variant"]
            self.assertEqual(variants, [('bytes=0-', '"old"'), (None, None),
                                        ('bytes=5-9', '"old"'), (None, None)])

    def test_incomplete_retry_fails_closed(self):
        with fixture() as (relay, origin):
            origin.always_partial = True
            base = f"http://127.0.0.1:{relay.server_port}"
            child = self.follow(base + "/live/viewer/test/1.m3u8", "bytes=0-")
            with self.assertRaises(HTTPError) as exc:
                self.follow(child, "bytes=0-")
            with exc.exception as error:
                self.assertEqual(error.code, 502)
                self.assertNotIn(b"127.0.0.1", error.read())
            self.assertEqual(sum(r[0] == "/hpp/variant" for r in origin.requests), 2)


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="Run one side of the cross-device HLS test")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--serve", metavar="BIND_IP")
    mode.add_argument("--check", metavar="RELAY_URL")
    args = parser.parse_args()
    if args.serve:
        with fixture((args.serve, 0)) as (relay, _):
            print(f"http://{args.serve}:{relay.server_port}", flush=True)
            Event().wait()
    else:
        Playback().play(args.check.rstrip("/"), SAMPLE)
        print("HLS playlist and segment checks passed")
