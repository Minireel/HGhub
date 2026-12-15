"""Publish complete category snapshots. Keep opaque source identifiers server-side."""
from collections import defaultdict
import json
import sqlite3
import threading


class Library:
    def __init__(self, host, database, loop_series=False, extension="mp4"):
        self.host = host
        self.loop_series = loop_series
        if extension not in ("mp4", "m3u8"):
            raise ValueError("Expected mp4 or m3u8")
        self.extension = extension
        self.lock = threading.Lock()
        self.db = sqlite3.connect(database, check_same_thread=False, isolation_level=None)
        self.db.execute("CREATE TABLE IF NOT EXISTS ids (id INTEGER PRIMARY KEY, ref TEXT UNIQUE)")
        self.db.execute("CREATE TABLE IF NOT EXISTS catalogs (source TEXT PRIMARY KEY, groups_json TEXT)")
        cached = self.db.execute("SELECT groups_json FROM catalogs WHERE source=?", (host.id,)).fetchone()
        self.groups = json.loads(cached[0]) if cached else {}
        self.ids = dict(self.db.execute("SELECT ref,id FROM ids"))
        self.stop = threading.Event()

    def number(self, *parts):
        ref = json.dumps([self.host.id, *parts], separators=(",", ":"))
        with self.lock:
            if ref not in self.ids:
                self.ids[ref] = self.db.execute("INSERT INTO ids(ref) VALUES(?)", (ref,)).lastrowid
            return self.ids[ref]

    def pages(self, method, cursor=None, **args):
        seen = set()
        found = set()
        stale = 0
        while not self.stop.is_set():
            page = self.host.call(method, **args, **({"cursor": cursor} if cursor else {}))
            # Some ranking feeds return previously seen titles with fresh cursors forever.
            ids = {item["id"] for item in page["items"]}
            stale = stale + 1 if ids <= found else 0
            if stale >= 5:
                return
            found.update(ids)
            yield from page["items"]
            cursor = page.get("next")
            if not cursor:
                return
            if cursor in seen:
                raise RuntimeError("Repeated page cursor")
            seen.add(cursor)
            self.stop.wait(0.25)

    def publish(self, section, key, label, items):
        cid = str(self.number("category", section, key))
        unique = {}
        fields = ("id", "name") if section == "live" else ("id", "title", "description")
        for item in items:
            unique.setdefault(item["id"], {k: item[k] for k in fields if k in item})
        if self.stop.is_set():
            return
        self.groups = {**self.groups, cid: (section, label, tuple(unique.values()))}
        return cid

    def sync(self):
        current = {}

        def add(section, key, label, items):
            cid = self.publish(section, key, label, items)
            if cid:
                current[cid] = self.groups[cid]

        if "live.getGroups" in self.host.methods:
            groups = self.host.call("live.getGroups")
            if not groups:
                add("live", "", "Live", self.pages("live.listChannels"))
            for group in groups:
                add("live", group["id"], group["label"],
                    self.pages("live.listChannels", groupId=group["id"]))
        if "home.getSections" in self.host.methods:
            for section in self.pages("home.getSections"):
                add("home", section["id"], section.get("title") or section["id"], section["items"])
        if "catalog.getCategories" in self.host.methods:
            for parent in self.host.call("catalog.getCategories"):
                for category in parent.get("children") or [parent]:
                    add("catalog", category["id"], category["label"],
                        self.pages("catalog.list", categoryId=category["id"]))
        if not self.stop.is_set():
            with self.lock:
                self.db.execute("INSERT OR REPLACE INTO catalogs VALUES (?,?)",
                                (self.host.id, json.dumps(current, ensure_ascii=False)))
            self.groups = current

    def run(self):
        while not self.stop.is_set():
            try:
                self.sync()
            except (RuntimeError, OSError) as exc:
                print("Catalog sync interrupted", type(exc).__name__, flush=True)
                self.stop.wait(60)
            else:
                self.stop.wait(6 * 3600)

    def listing(self, live, category=None):
        categories = []
        rows = {}
        refs = {}
        for cid, (section, label, items) in self.groups.items():
            native = section == "live"
            if native != live and not (live and self.loop_series):
                continue
            if not items:
                continue
            categories.append(dict(category_id=cid, category_name=label, parent_id=0))
            if category not in (None, "", "-1", "0", cid):
                continue
            for item in items:
                kind = "live" if native else "series"
                number = self.number(kind, item["id"])
                if number not in rows:
                    row = dict(num=len(rows)+1, category_id=cid, category_ids=[],
                               name=item["name" if native else "title"])
                    if live:
                        row.update(stream_id=number, stream_type="live", stream_icon="",
                                   epg_channel_id=str(number), tv_archive=0, direct_source="")
                    else:
                        row.update(series_id=number, cover="", plot=item.get("description", ""))
                    rows[number] = row
                    refs[number] = (kind, item["id"])
                rows[number]["category_ids"].append(int(cid))
        return categories, rows, refs

    def episodes(self, media):
        detail = self.host.call("media.getDetail", id=media)
        lists = detail["playlists"]
        main = next((p for p in lists if p.get("kind", "main") == "main"), lists[0])
        args = dict(mediaId=media, playlistId=main["id"])
        entries = list(main["episodes"])
        if main.get("next"):
            entries.extend(self.pages("media.listEpisodes", main["next"], **args))
        return [(ep, dict(args, episodeId=ep["id"])) for ep in entries if not ep.get("locked")]

    def info(self, number):
        _, rows, refs = self.listing(False)
        media = refs[number][1]
        seasons = defaultdict(list)
        for ep, args in self.episodes(media):
            eid = self.number("episode", media, args["playlistId"], args["episodeId"])
            season = ep.get("season", 1)
            seasons[str(season)].append(dict(
                id=str(eid), season=season, episode_num=ep.get("episodeNumber", ep["index"]),
                title=ep.get("title") or ep.get("label") or str(ep["index"]),
                container_extension=self.extension, info={"duration_secs": ep.get("durationSec", 0)}))
        return dict(info=rows[number], episodes=seasons,
                    seasons=[dict(season_number=int(s), episode_count=len(e)) for s,e in seasons.items()])

    def episode(self, number):
        with self.lock:
            row = self.db.execute("SELECT ref FROM ids WHERE id=?", (number,)).fetchone()
        if not row:
            raise KeyError(number)
        ref = json.loads(row[0])
        if ref[:2] != [self.host.id, "episode"]:
            raise KeyError(number)
        return dict(mediaId=ref[2], playlistId=ref[3], episodeId=ref[4])
