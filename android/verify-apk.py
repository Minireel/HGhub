"""Static verification of a signed release split. Does not replace a device run."""
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import zipfile

file, abi, aapt, *selected = sys.argv[1:]
p=Path(file)
with p.open("rb") as stream:
    digest=hashlib.file_digest(stream,"sha256").hexdigest()
machine={"arm64-v8a":183,"armeabi-v7a":40,"x86_64":62}
expected=set(selected[0].split(",")) if abi=="universal" and selected else set(machine) if abi=="universal" else {abi}
with zipfile.ZipFile(p) as z:
    names=z.namelist()
    assert len(names)==len(set(names)) and z.testzip() is None, "APK ZIP corrupt"
    assert not any(re.search(r"\.(p12|keystore|jks|pem)$",n,re.I) for n in names), "No key material belongs in APK"
    assert {n.split("/")[1] for n in names if n.startswith("lib/") and n.endswith(".so")}==expected
    for arch in expected:
        lib=f"lib/{arch}/"
        for n in [lib+"libhghub_nsh_android.so",lib+"libnsh.so"]:
            e=z.read(n)
            assert e[:4]==b"\x7fELF" and struct.unpack_from("<H",e,18)[0]==machine[arch],n
    code=z.read("assets/nsh/bundle.nshc")
    assert len(code)>50_000 and code[0]==0x1d
    cap=json.loads(z.read("assets/nsh/capabilities.json"))
    assert cap["host"]==["hpp.invoke"] and cap["process"]["execute"]==[] and cap["network"]["hosts"]==["127.0.0.1"]
    assert "assets/nsh/assets/src/assets/hghub-mark.svg" in names
    dex=b"".join(z.read(n) for n in names if re.fullmatch(r"classes\d*\.dex",n))
    for cl in [b"Lcom/hghub/nsh/preview/MainActivity;",b"Lcom/longbridge/nsh/NshView;",b"Landroidx/media3/exoplayer/ExoPlayer;"]:
        assert cl in dex,cl
out=subprocess.check_output([aapt,"dump","badging",str(p)],text=True)
assert "package: name='com.hghub.nsh.preview'" in out and "application-debuggable" not in out
assert "launchable-activity: name='com.hghub.nsh.preview.MainActivity'" in out
assert set(re.findall(r"'([^']+)'", next(line for line in out.splitlines() if line.startswith("native-code:"))))==expected
xml=subprocess.check_output([aapt,"dump","xmltree","--file","AndroidManifest.xml",str(p)],text=True)
assert re.search(r'[:.]minSdkVersion\([^)]*\)=26(?:\s|$)',xml) and re.search(r'[:.]targetSdkVersion\([^)]*\)=35(?:\s|$)',xml)
for flag in ("debuggable","testOnly"):
    assert all(v in {"false","0x0","0x00000000"} for v in re.findall(r":"+flag+r"\([^)]*\)=(\S+)",xml)), flag
assert "assets/notices/Apache-2.0-NSH.txt" in names and "assets/notices/HGhub.txt" in names
assert all(perm not in xml for perm in ("MANAGE_EXTERNAL_STORAGE","READ_EXTERNAL_STORAGE","WRITE_EXTERNAL_STORAGE"))
print(f"PASS signed release file {p.name} {p.stat().st_size} bytes sha256={digest}; min API 26 / target 35; {abi}; approved native entry/grants/asset")
