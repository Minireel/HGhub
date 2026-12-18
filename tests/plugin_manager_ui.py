"""Exercise real NSH App.tsx with an isolated stdio fixture for HPP.

Linux: python3 tests/plugin_manager_ui.py /path/to/nsh
The Windows viewport is simulated; no third-party plugin or network executes.
All writes and destructive commands go to an ephemeral copy or in-memory state.
"""
import json
import subprocess
import sys
import tempfile
import shutil
from pathlib import Path

def broker():
    def plugin(id,name,enabled=True,kind="source"):
        meta={"id":id,"name":name,"kind":kind,"version":"1.0.0","protocol":1}
        methods=["home.getSections","media.resolvePlayback"] if kind=="source" else ["resolver.resolve"]
        return dict(meta=meta,enabled=enabled,status="ready" if enabled else "disabled",revision="1",methods=methods)
    installed={p["meta"]["id"]:p for p in [
       plugin("a","甲片源"),plugin("b","乙片源"),
       plugin("c","丙片源",False),plugin("r","解析器",kind="resolver"),
    ]}
    prefs={"tags":{"a":["蓝色"],"b":["蓝色"]},"homeExcluded":["b"]}
    def process(v):
        cmd,a=v["command"],v["args"]
        if cmd=="app_boot":return {"strict_security":True}
        if cmd=="prefs_get":return prefs
        if cmd=="prefs_set":prefs[a["key"]]=a["value"];return None
        if cmd=="media_capabilities":return {"formats":["progressive"],"codecs":["h264"]}
        op,p=a["action"],a["params"]
        if op=="list":return list(installed.values())
        if op=="proxy.get":return {"mode":"system"}
        if op=="updates.state":return {"policy":{"autoInstall":False,"checkOnStartup":False},"subscriptions":[],"items":[]}
        if op=="resolver.preferences.get":return {}
        if op=="library.list":return []
        if op in ("host.media.configure","cancel"):return None
        if op=="call" and p["method"]=="home.getSections":return {"items":[]}
        if op=="enable":
            row=installed[p["id"]]
            row["enabled"]=p["enabled"];row["status"]="ready" if p["enabled"] else "disabled"
            row.pop("error",None)
            if p["id"]=="c" and row["enabled"]:
                row.update(status="failed",error={"message":"模拟初始化失败","code":"DEVICE"})
            return row
        if op=="remove":
            if p["id"]=="c":raise RuntimeError("模拟删除失败")
            del installed[p["id"]]
            return None
        raise RuntimeError(f"unexpected command {cmd}: {op}")
    for line in sys.stdin:
        request=json.loads(line)
        result={"id":request["id"]}
        try: result.update(ok=True,data=process(request))
        except Exception as e: result.update(ok=False,error={"code":"FIXTURE","message":str(e)})
        print(json.dumps(result,ensure_ascii=False),flush=True)

def main(nsh):
    here=Path(__file__).resolve().parent
    app=here.parent
    with tempfile.TemporaryDirectory(prefix="hghub-plugin-ui-") as folder:
        root=Path(folder)
        shutil.copytree(app/"src",root/"src")
        shutil.copy2(app/"App.tsx",root/"App.tsx")
        shutil.copy2(here/"PluginManager.fixture.tsx",root/"PluginManager.test.tsx")
        exe=root/"broker"
        exe.write_text("#!/usr/bin/python3\n"+Path(__file__).read_text())
        exe.chmod(0o700)
        cfg=json.loads((app/"nsh.json").read_text())
        cfg["capabilities"]["fs"]={"write":[folder]}
        cfg["capabilities"]["process"]={"execute":[str(exe)]}
        (root/"nsh.json").write_text(json.dumps(cfg))
        bridge=root/"src/platform/broker.ts"
        bridge.write_text(bridge.read_text().replace('"asset:/@hghub/hghub-broker.exe"',json.dumps(str(exe)))
          .replace('{ stdin: "pipe" }','{ stdin: "pipe", cwd: '+json.dumps(folder)+' }'))
        subprocess.run([str(nsh),"test","PluginManager.test.tsx"],check=True,cwd=root,timeout=90)

if __name__=="__main__":
    broker() if Path(sys.argv[0]).name=="broker" else main(Path(sys.argv[1]).resolve())
