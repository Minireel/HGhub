"""Read-only Xtream HTTP interface to HPP sources."""
import argparse
import base64
import hmac
from http.client import HTTPException
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import itertools
import json
import os
from pathlib import Path
import re
import threading
import time
from urllib.parse import parse_qsl, unquote, urlsplit

from host import Host
from library import Library
from relay import Sessions


def programme_list(lib, params):
    if "live.getProgrammes" not in lib.host.methods:
        return []
    kind, uid = lib.listing(True)[2][int(params["stream_id"])]
    if kind != "live":
        return []
    start = int(time.time()*1000)
    items = lib.host.call("live.getProgrammes", channelId=uid,
                          **{"from": start, "to": start+86400000})

    def encoded(text):
        return base64.b64encode(text.encode()).decode()

    return [dict(title=encoded(i["title"]), description=encoded(i.get("description", "")),
                 start_timestamp=str(i["startAt"]//1000), stop_timestamp=str(i["endAt"]//1000),
                 channel_id=params["stream_id"]) for i in items[:int(params.get("limit", len(items)))]]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        # Both path and query string can contain credentials.
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "private, no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        super().end_headers()
        self.started = True

    def reply(self, data, status=200, mime="application/json"):
        if not isinstance(data, bytes):
            data = json.dumps(data, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def do_GET(self):
        self.started = False
        try:
            return self.route()
        except KeyError:
            code = 404
        except ValueError:
            code = 400
        except (BrokenPipeError, ConnectionResetError):
            return
        except (OSError, RuntimeError, HTTPException):
            code = 502
        if not self.started:
            self.reply({}, code)

    do_POST = do_HEAD = do_GET

    def route(self):
        url = urlsplit(self.path)
        api = url.path in ("/player_api.php", "/panel_api.php")
        if self.command == "POST" and not api:
            return self.reply({}, 405)
        if url.path.startswith("/resource/"):
            token = url.path[len("/resource/"):]
            for _, _, sessions in self.server.accounts.values():
                if token in sessions.resources:
                    return sessions.relay(self, token=token)
            return self.reply({}, 404)
        if api:
            params = dict(parse_qsl(url.query, max_num_fields=32))
            if self.command == "POST":
                size = int(self.headers.get("Content-Length", 0))
                if not 0 <= size <= 8192:
                    return self.reply({}, 413)
                params.update(parse_qsl(self.rfile.read(size).decode(), max_num_fields=32))
            user, secret = params.get("username", ""), params.get("password", "")
        else:
            match = re.fullmatch(r"/(series|live)/([^/]+)/([^/]+)/(\d+)(?:\.(mp4|m3u8|ts))?", url.path)
            if not match:
                return self.reply({}, 404)
            user, secret = unquote(match[2]), unquote(match[3])
        account = self.server.accounts.get(user)
        if not account or not hmac.compare_digest(account[0].encode(), secret.encode()):
            return self.reply({"user_info": {"auth": 0}}) if api else self.reply({}, 401)
        _, lib, sessions = account
        if api:
            return self.player(user, secret, lib, params)
        if match[1] == "series":
            return sessions.relay(self, args=lib.episode(int(match[4])))
        kind, uid = lib.listing(True)[2][int(match[4])]
        if kind == "live" and match[5] == "m3u8":
            return sessions.relay(self, args=dict(channelId=uid))
        if match[5] not in (None, "ts"):
            return self.reply({}, 404)
        if self.command == "HEAD":
            return self.reply(b"", mime="video/mp2t")
        if not self.server.slots.acquire(blocking=False):
            return self.reply({}, 503)
        try:
            items = [dict(channelId=uid)]
            if kind == "series":
                args = [a for _, a in lib.episodes(uid)]
                if not args:
                    return self.reply({}, 404)
                items = itertools.cycle(args)
            return sessions.transport(self, items)
        finally:
            self.server.slots.release()

    def player(self, user, secret, lib, params):
        action = params.get("action")
        if not action:
            host, port = self.connection.getsockname()[:2]
            return self.reply(dict(
                user_info=dict(auth=1, username=user, password=secret, status="Active",
                               exp_date=None, is_trial="0", allowed_output_formats=["ts"]),
                server_info=dict(url=host, port=str(port), server_protocol="http",
                                 timezone="UTC", timestamp_now=int(time.time()))))
        if action == "get_series_info":
            return self.reply(lib.info(int(params["series_id"])))
        if action in ("get_short_epg", "get_simple_data_table"):
            return self.reply(dict(epg_listings=programme_list(lib, params)))
        if action in ("get_live_categories", "get_live_streams", "get_series_categories", "get_series"):
            groups, rows, _ = lib.listing(action.startswith("get_live"), params.get("category_id"))
            return self.reply(groups if action.endswith("_categories") else list(rows.values()))
        return self.reply([])


class Server(ThreadingHTTPServer):
    def __init__(self, address, accounts):
        super().__init__(address, Handler)
        self.accounts = accounts
        self.slots = threading.BoundedSemaphore(4)

    def get_request(self):
        conn, peer = super().get_request()
        conn.settimeout(35)
        return conn, peer


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", required=True, help="Path to the HPP dev_host executable")
    parser.add_argument("--accounts", required=True, type=Path)
    parser.add_argument("--state", required=True, type=Path)
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    os.umask(0o077)
    accounts = {}
    try:
        for user, config in json.loads(args.accounts.read_text()).items():
            password = config["password"]
            if not re.fullmatch(r"[A-Za-z0-9_-]+", user) or not isinstance(password, str) or not password:
                parser.error("Invalid username or empty password")
            directory = args.state / user
            directory.mkdir(parents=True, exist_ok=True)
            host = Host(args.host, directory / "hpp", args.accounts.parent / config["plugin"])
            lib = Library(host, directory / "ids.sqlite", config.get("loop_series", False),
                          config.get("series_extension", "mp4"))
            accounts[user] = password, lib, Sessions(host)
            threading.Thread(target=lib.run, daemon=True).start()
        if not accounts:
            parser.error("Expected at least one account")
        with Server((args.bind, args.port), accounts) as server:
            def expire():
                while True:
                    time.sleep(30)
                    for _, _, sessions in accounts.values():
                        sessions.expire()
            threading.Thread(target=expire, daemon=True).start()
            server.serve_forever()
    finally:
        for _, lib, _ in accounts.values():
            lib.stop.set()
            lib.host.close()


if __name__ == "__main__":
    main()
