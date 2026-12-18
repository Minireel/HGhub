// NSH's Linux CLI deliberately skips Explorer resources; on Windows NSH
// embeds them itself. Use the NSH Common Controls / per-monitor DPI manifest.
import fs from "node:fs";
import assert from "node:assert/strict";
import path from "node:path";
import { NtExecutable, NtExecutableResource, Resource, Data } from "resedit";
const root = process.argv[2];
const { name, version } = JSON.parse(fs.readFileSync(path.join(root, "nsh/app.json"), "utf8"));
const file = path.join(root, name + ".exe");
const binary = NtExecutable.from(fs.readFileSync(file));
const res = NtExecutableResource.from(binary);
assert.equal(res.entries.length, 0, "Expected the original unsigned Linux-packaged NSH runner");
const icons = Data.IconFile.from(fs.readFileSync(path.join(root, "nsh/icon.ico")));
Resource.IconGroupEntry.replaceIconsForResource(res.entries, 1, 1033, icons.icons.map((entry) => entry.data));
const vi = Resource.VersionInfo.create(1033, {fileOS: 0x40004, fileType: 1}, []);
vi.setFileVersion(version, 1033);
vi.setProductVersion(version, 1033);
vi.setStringValues({lang: 1033, codepage: 1200}, {
  FileDescription: name + " (Windows NSH)",
  ProductName: name,
  OriginalFilename: name + ".exe",
  InternalName: name,
});
vi.outputToResourceEntries(res.entries);
const manifest = fs.readFileSync(new URL("app.manifest", import.meta.url));
res.entries.push({type: 24, id: 1, lang: 1033, codepage: 65001, bin: Uint8Array.from(manifest).buffer});
res.outputResource(binary);
const result = Buffer.from(binary.generate());
const decoded = NtExecutableResource.from(NtExecutable.from(result)).entries;
assert.equal(Resource.IconGroupEntry.fromEntries(decoded)[0].icons.length, icons.icons.length);
assert.equal(Resource.VersionInfo.fromEntries(decoded)[0].getStringValues({lang: 1033, codepage: 1200}).ProductName, name);
assert(Buffer.from(decoded.find((entry) => entry.type === 24).bin).equals(manifest));
fs.writeFileSync(file, result);
