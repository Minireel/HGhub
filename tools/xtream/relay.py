"""Only forward media registered by HPP. Never accept a resource URL from a client."""
from contextlib import contextmanager
import http.client
import re
import secrets
import subprocess
import threading
import time
from urllib.parse import urljoin, urlsplit


def local(url, origin=None):
    part = urlsplit(url)
    if (part.scheme != "http" or part.hostname != "127.0.0.1" or not part.port
            or part.username is not None or not part.path.startswith("/hpp/")
            or (origin and part.netloc != urlsplit(origin).netloc)):
        raise RuntimeError("Expected an HPP session resource")
    return part


class Sessions:
    def __init__(self, host):
        self.host = host
        self.lock = threading.RLock()
        self.active = {}
        self.resources = {}

    def release(self, key):
        entry = self.active.pop(key)
        for token in entry["paths"].values():
            del self.resources[token]
        self.host.send("media.release", sessionId=entry["sessionId"])

    def expire(self):
        with self.lock:
            for key, entry in list(self.active.items()):
                if not entry["readers"] and time.monotonic() - entry["used"] > 300:
                    self.release(key)

    @contextmanager
    def open(self, args=None, token=None):
        with self.lock:
            if token:
                key, url = self.resources[token]
                entry = self.active[key]
            else:
                key = tuple(sorted(args.items()))
                if key not in self.active:
                    if len(self.active) >= 32:
                        idle = [k for k, v in self.active.items() if not v["readers"]]
                        if not idle:
                            raise RuntimeError("All playback slots busy")
                        self.release(min(idle, key=lambda k: self.active[k]["used"]))
                    action = "live.prepare" if "channelId" in args else "media.prepare"
                    media = self.host.send(action, args=dict(args, reason="play", codecs=["h264", "hevc"]))
                    try:
                        local(media.get("url", ""))
                    except (ValueError, RuntimeError):
                        if media.get("sessionId"):
                            self.host.send("media.release", sessionId=media["sessionId"])
                        raise
                    self.active[key] = dict(media, paths={}, readers=0)
                entry = self.active[key]
                url = entry["url"]
            entry["readers"] += 1
        try:
            yield key, entry, url
        finally:
            with self.lock:
                entry["used"] = time.monotonic()
                entry["readers"] -= 1
                if entry.get("failed") and not entry["readers"]:
                    self.release(key)

    def playlist(self, key, entry, url, text):
        def route(value):
            target = urljoin(url, value)
            local(target, entry["url"])
            with self.lock:
                paths = entry["paths"]
                if target not in paths:
                    if len(paths) >= 16384:
                        del self.resources[paths.pop(next(iter(paths)))]
                    paths[target] = secrets.token_urlsafe(24)
                    self.resources[paths[target]] = key, target
                return "/resource/" + paths[target]

        if not text.startswith("#EXTM3U"):
            raise RuntimeError("Invalid HLS playlist")
        lines = []
        for line in text.splitlines():
            if line.startswith("#"):
                line = re.sub(r'URI="([^"]+)"', lambda m: 'URI="' + route(m[1]) + '"', line)
            elif line.strip():
                line = route(line.strip())
            lines.append(line)
        return ("\n".join(lines) + "\n").encode()

    def relay(self, client, args=None, token=None):
        with self.open(args, token) as (key, entry, url):
            part = local(url, entry["url"])
            conn = http.client.HTTPConnection(part.hostname, part.port, timeout=35)
            try:
                headers = {h: client.headers[h] for h in ("Range", "If-Range") if h in client.headers}
                if not token and entry["format"] == "hls":
                    headers.clear()
                path = part.path + ("?" + part.query if part.query else "")
                conn.request(client.command, path, headers=headers)
                response = conn.getresponse()
                playlist = ((not token and entry["format"] == "hls")
                            or "mpegurl" in response.headers.get_content_type())
                if playlist and response.status == 206 and "Range" in headers:
                    # Byte offsets refer to the upstream manifest, not the rewritten one.
                    # Opaque resource tokens can identify either a playlist or a segment.
                    response.close()
                    conn.close()
                    conn.request(client.command, path)
                    response = conn.getresponse()
                with response as upstream:
                    if (upstream.status not in (200, 206, 416)
                            or (playlist and upstream.status == 206)):
                        # Drop the failed mapping when the last reader leaves.
                        with self.lock:
                            entry["failed"] = True
                        return client.reply({}, 502)
                    if playlist and upstream.status == 200:
                        data = b""
                        if client.command != "HEAD":
                            raw = upstream.read(4194305)
                            if len(raw) > 4194304:
                                raise RuntimeError("Oversized HLS playlist")
                            data = self.playlist(key, entry, url, raw.decode("utf-8-sig"))
                        return client.reply(data, mime="application/vnd.apple.mpegurl")
                    client.send_response(upstream.status)
                    for h in ("Content-Type", "Content-Length", "Content-Range", "Accept-Ranges"):
                        if h in upstream.headers:
                            client.send_header(h, upstream.headers[h])
                    client.end_headers()
                    if client.command != "HEAD":
                        while data := upstream.read(65536):
                            client.wfile.write(data)
            finally:
                conn.close()

    def transport(self, client, episodes):
        """Remux one native live stream or a sequence of episodes without transcoding."""
        sent = False
        for args in episodes:
            with self.open(args) as (_, entry, url):
                command = ["ffmpeg", "-nostdin", "-loglevel", "error", "-re",
                           "-protocol_whitelist", "http,tcp,crypto", "-rw_timeout", "15000000"]
                if entry["format"] == "hls":
                    command += ["-allowed_extensions", "ALL", "-extension_picky", "0"]
                command += ["-i", url, "-map", "0:v:0", "-map", "0:a:0?", "-c", "copy",
                            "-mpegts_flags", "+initial_discontinuity", "-f", "mpegts", "pipe:1"]
                with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as proc:
                    try:
                        produced = False
                        while data := proc.stdout.read1(65536):
                            produced = True
                            if not sent:
                                client.send_response(200)
                                client.send_header("Content-Type", "video/mp2t")
                                client.end_headers()
                                sent = True
                            client.wfile.write(data)
                        if proc.wait() != 0 or not produced:
                            with self.lock:
                                entry["failed"] = True
                            raise RuntimeError("Remux failed")
                    finally:
                        if proc.poll() is None:
                            proc.kill()
