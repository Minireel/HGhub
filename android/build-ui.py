"""Build the Android bytecode/asset tree without changing the Windows app config."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

a = argparse.ArgumentParser()
a.add_argument("output",type=Path)
a.add_argument("--nsh",default="nsh")
x=a.parse_args()
app=Path(__file__).resolve().parents[1]
out=x.output.resolve()
if out.exists():
    a.error("Choose a fresh output directory")
with tempfile.TemporaryDirectory(prefix="hg-android-ui-") as d:
    repo=Path(d)
    staged=repo/"hghub-nsh"
    staged.mkdir()
    shutil.copytree(app/"src",staged/"src")
    # A root launcher keeps shared imported SVGs in the app's grant;
    # "mobile/App.tsx" would otherwise reset the compiler's asset root.
    entry=(app/"mobile/App.tsx").read_text()
    (staged/"App.tsx").write_text(entry.replace('"../src/', ' "./src/'.lstrip()))
    shutil.copyfile(app/"tsconfig.json",staged/"tsconfig.json")
    conf=json.loads((app/"mobile/nsh.json").read_bytes())
    conf.update(entry="App.tsx",icon="src/assets/hghub-mark.svg")
    (staged/"nsh.json").write_text(json.dumps(conf))
    subprocess.run([x.nsh,"check"],cwd=staged,check=True)
    built=repo/"built"
    subprocess.run([x.nsh,"build","--release","-o",str(built)],cwd=staged,check=True)
    if not (built/"assets/src/assets/hghub-mark.svg").is_file():
        raise ValueError("Brand SVG was not bundled")
    caps=json.loads((built/"capabilities.json").read_bytes())
    if caps["host"]!=["hpp.invoke"] or caps["process"]["execute"] or caps["network"]["hosts"]!=["127.0.0.1"]:
        raise ValueError("Expected the scoped Android bridge and loopback-only grants")
    out.mkdir(parents=True)
    for f in ("bundle.nshc","app.json","capabilities.json"):
        shutil.copyfile(built/f,out/f)
    shutil.copytree(built/"assets",out/"assets")
    print("NSH Android bytecode SHA-256",hashlib.sha256((out/"bundle.nshc").read_bytes()).hexdigest())
