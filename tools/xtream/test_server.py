"""Offline contract tests for the Xtream adapter."""
import json
from pathlib import Path
import tempfile
import threading
import unittest
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from library import Library
from relay import Sessions
from server import Server


class Source:
    methods = {"catalog.getCategories", "live.getGroups", "live.getProgrammes"}

    def __init__(self, name):
        self.id = name
        self.calls = []

    def call(self, method, **args):
        self.calls.append((method, args))
        if method == "catalog.getCategories":
            return [{"id": "a", "label": "New"}, {"id": "b", "label": "Popular"}]
        if method == "catalog.list":
            if args["categoryId"] == "b":
                return {"items": [{"id": "x", "title": self.id}]}
            if "cursor" not in args:
                return {"items": [{"id": "x", "title": self.id}], "next": "more"}
            return {"items": [{"id": "y", "title": "Second"}]}
        if method == "live.getGroups":
            return [{"id": "a", "label": "News"}]
        if method == "live.listChannels":
            return {"items": [{"id": "x", "name": "Signal"}]}
        if method == "live.getProgrammes":
            return [dict(title="News", startAt=1000, endAt=3000)]
        if method == "media.getDetail":
            return {"playlists": [dict(id="main", episodes=[
                dict(id="closed", index=1, locked=True), dict(id="a/2", index=2)
            ], next="part2")]}
        if method == "media.listEpisodes":
            return {"items": [dict(id="final", index=3, season=2)]}
        raise AssertionError(method)

    def send(self, action, **args):
        self.calls.append((action, args))
        if action == "media.release":
            return
        return dict(url="http://127.0.0.1:1/hpp/session", sessionId="id", format="hls")


class Contracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.tmp.cleanup)
        accounts = {}
        for user in ("one", "two"):
            source = Source(user)
            if user == "two":
                source.methods = {"live.getGroups"}
            lib = Library(source, Path(cls.tmp.name)/user, loop_series=user == "one")
            cls.addClassCleanup(lib.db.close)
            lib.sync()
            accounts[user] = ("test", lib, Sessions(source))
        cls.lib = accounts["one"][1]
        cls.http = Server(("127.0.0.1", 0), accounts)
        cls.addClassCleanup(cls.http.server_close)
        threading.Thread(target=cls.http.serve_forever, daemon=True).start()
        cls.addClassCleanup(cls.http.shutdown)
        cls.base = "http://127.0.0.1:" + str(cls.http.server_port)

    def api(self, action="", user="one", password="test", post=False, **params):
        query = urlencode(dict(username=user, password=password, action=action, **params))
        url = self.base + "/player_api.php"
        request = Request(url, data=query.encode()) if post else Request(url + "?" + query)
        with urlopen(request, timeout=5) as response:
            return json.load(response)

    def test_auth_and_isolation(self):
        self.assertEqual(self.api(password="wrong")["user_info"]["auth"], 0)
        self.assertEqual(self.api(post=True)["user_info"]["auth"], 1)
        self.assertEqual(self.api("get_series", user="two"), [])
        self.assertEqual(len(self.api("get_live_streams", user="two")), 1)
        for path, status in [("/series/two/test/999.mp4", 404), ("/live/one/wrong/1.ts", 401),
                             ("/resource/unknown", 404)]:
            with self.assertRaises(HTTPError) as error:
                urlopen(self.base+path, timeout=5)
            self.assertEqual(error.exception.code, status)

    def test_categories_and_native_live(self):
        shows = self.api("get_series")
        self.assertEqual(len(shows), 2)
        self.assertEqual(len(shows[0]["category_ids"]), 2)
        second = self.api("get_series_categories")[1]["category_id"]
        self.assertEqual([s["series_id"] for s in self.api("get_series", category_id=second)],
                         [shows[0]["series_id"]])
        channels = self.api("get_live_streams")
        self.assertEqual(len(channels), 3)
        native = channels[0]["stream_id"]
        self.assertNotEqual(native, shows[0]["series_id"])
        epg = self.api("get_short_epg", stream_id=native)
        self.assertEqual(epg["epg_listings"][0]["start_timestamp"], "1")
        self.assertEqual(self.lib.host.calls[-1][1]["channelId"], "x")

    def test_opaque_episodes_and_restart(self):
        number = self.api("get_series")[0]["series_id"]
        info = self.api("get_series_info", series_id=number)
        self.assertEqual(list(info["episodes"]), ["1", "2"])
        self.assertEqual(len(info["episodes"]["1"]), 1)
        eid = int(info["episodes"]["1"][0]["id"])
        reopened = Library(Source("one"), Path(self.tmp.name)/"one")
        self.addCleanup(reopened.db.close)
        self.assertEqual(reopened.episode(eid),
                         dict(mediaId="x", playlistId="main", episodeId="a/2"))
        self.assertIn(number, reopened.listing(False)[1])

    def test_failed_snapshot(self):
        def incomplete():
            yield dict(id="z", title="Partial")
            raise RuntimeError("interrupted")

        before = self.lib.groups
        with self.assertRaises(RuntimeError):
            self.lib.publish("catalog", "a", "New", incomplete())
        self.assertIs(before, self.lib.groups)

    def test_session_scope_and_release(self):
        sessions = Sessions(Source("live"))
        with sessions.open(dict(channelId="signal")) as (key, entry, url):
            manifest = '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key"\nsegment.ts?part=2'
            result = sessions.playlist(key, entry, url, manifest)
            self.assertEqual(result.count(b"/resource/"), 2)
            self.assertNotIn(b"127.0.0.1", result)
            with self.assertRaises(RuntimeError):
                sessions.playlist(key, entry, url, "#EXTM3U\nhttps://invalid.example/part")
            self.assertEqual(sessions.host.calls[0][0], "live.prepare")
            self.assertEqual(sessions.host.calls[0][1]["args"]["channelId"], "signal")
        entry["used"] = 0
        sessions.expire()
        self.assertFalse(sessions.resources)
        self.assertEqual(sessions.host.calls[-1][0], "media.release")


if __name__ == "__main__":
    unittest.main()
