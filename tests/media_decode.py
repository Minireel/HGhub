"""Run python media_decode.py /absolute/path/to/hghub-broker[.exe].

Uses only generated video and an ephemeral local HTTP origin. Never changes
security in the app's user profile. FFmpeg must be on PATH.
"""
import contextlib, hashlib, json, os, re, subprocess, sys, tempfile, threading, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

def ff(*args):
    return subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-y", *args],
                          check=True, stdout=subprocess.PIPE, timeout=25, env=env).stdout

def fixtures():
    ff("-f","lavfi","-i","testsrc2=size=256x144:rate=24:duration=5","-f","lavfi","-i",
       "sine=frequency=550:duration=5", "-c:v","libx264","-g","24","-keyint_min","24",
       "-sc_threshold","0","-threads","1","-preset","veryfast","-c:a","aac","-movflags","+faststart","clip.mp4")
    for variant, ext in [("ts","mpegts"),("iso","fmp4")]:
        ff("-i","clip.mp4","-c","copy","-f","hls","-hls_time","1","-hls_segment_type",ext,
            "-hls_list_size","0", variant+".m3u8")
        Path(variant+".master").write_text("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\n"+variant+".m3u8\n")
    Path("test.srt").write_text("1\n00:00:00,100 --> 00:00:02,200\nHGhub test\n",encoding="utf8")

class Origin(BaseHTTPRequestHandler):
    calls=[]
    def log_message(self,*a): pass
    def do_GET(self):
        name=self.path.split("?")[0][1:]
        if not re.fullmatch(r"[A-Za-z0-9.]+",name) or not Path(name).is_file():return self.send_error(404)
        if name!="test.srt" and self.headers.get("X-HG-Evidence")!="local": return self.send_error(403)
        data=Path(name).read_bytes()
        start,end=0,len(data)-1
        limited=self.headers.get("Range","")
        if limited:
            fields=limited.split("=")[1].split("-")
            start,end=int(fields[0]),min(end,int(fields[1] or end))
        self.send_response(206 if limited else 200)
        if limited:self.send_header("Content-Range",f"bytes {start}-{end}/{len(data)}")
        self.send_header("Accept-Ranges","bytes")
        self.send_header("Content-Length",str(end-start+1))
        mime={"mp4":"video/mp4","m3u8":"application/vnd.apple.mpegurl","master":"application/vnd.apple.mpegurl",
              "m4s":"video/mp4","ts":"video/mp2t","srt":"text/plain; charset=utf-8"}
        self.send_header("Content-Type",mime[Path(name).suffix[1:]])
        self.end_headers()
        self.calls.append((name,limited))
        if self.command!="HEAD":
            # Players can cancel in-flight reads as soon as a seek completes.
            with contextlib.suppress(BrokenPipeError,ConnectionResetError):
                self.wfile.write(data[start:end+1])
    do_HEAD=do_GET

seq=0
def hpp(action,**a):
    global seq
    seq+=1
    a["requestId"]="case-"+str(seq)
    api.stdin.write(json.dumps(dict(id=seq,command="hpp_manage",args=dict(action=action,params=a)))+"\n")
    api.stdin.flush()
    r=json.loads(api.stdout.readline())
    assert r["id"]==seq and r["ok"],r
    return r["data"]

def test():
    hpp("host.media.configure",codecs=["h264"],formats=["progressive","hls"])
    hpp("import",code="""export const meta={id:"example.media.check",name:"Media Check",version:"1.0.0",allowInsecureHttp:true,protocol:1};
    export default hg=>({media:{getDetail({id}){return {id,title:"Test",playlists:[{id:"main",episodes:[{id:"v",index:1}]}]}},
    resolvePlayback({episodeId}){return {streams:[{url:"ROOT/"+episodeId,format:episodeId.endsWith(".master")?"hls":"progressive",headers:{"X-HG-Evidence":"local"}}],
        subtitles:[{format:"srt",url:"ROOT/test.srt",default:true}]}}}});""".replace("ROOT",base))
    opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
    digest=None
    for name in ["clip.mp4","ts.master","iso.master"]:
        data=hpp("media.prepare",id="example.media.check",args=dict(episodeId=name,mediaId="v",playlistId="main",reason="play"))
        uri=data["url"]
        hpp("media.activity",sessionId=data["sessionId"],playing=True,version=data["version"])
        if name.endswith("master"):
            assert ".m3u8?" in uri,uri
            pl=opener.open(uri,timeout=5).read().decode()
            assert base not in pl and ".m3u8?" in pl
        else:
            req=urllib.request.Request(uri,headers={"Range":"bytes=127-255"})
            with opener.open(req,timeout=5) as r:
                assert r.status==206 and r.read()==Path(name).read_bytes()[127:256]
        assert b"WEBVTT" in opener.open(data["playback"]["subtitles"][0]["url"],timeout=5).read()
        frames=ff("-i",uri,"-map","0:v","-fps_mode","passthrough","-f","framemd5","-").decode()
        hashes=[line.split()[-1] for line in frames.splitlines() if not line.startswith("#")]
        assert len(hashes)==len(set(hashes))==120
        if digest is None:digest=hashes
        assert hashes==digest
        # FFmpeg 7.1.6 CLI input seeking after t=1 can produce no frames
        # even on the original local fMP4 playlist. Test a
        # real random segment fetch at t=2, not a fake seek by trimming output.
        fragmented=name=="iso.master"
        if fragmented:
            variant=next(x for x in pl.splitlines() if x.startswith("http"))
            child=opener.open(variant,timeout=5).read().decode()
            init=re.search(r'#EXT-X-MAP:URI="([^"]+)"',child)[1]
            third=[x for x in child.splitlines() if x.startswith("http")][2]
            assert base not in child and ".m4s?" in third
            Path("jump.mp4").write_bytes(opener.open(init,timeout=5).read()+opener.open(third,timeout=5).read())
            jump2=ff("-i","jump.mp4","-frames:v","1","-an","-f","framemd5","-").decode()
            assert jump2.strip().split()[-1]==hashes[48]
            resumed=[]
        else:
            jump=ff("-ss","2","-i",uri,"-frames:v","1","-an","-f","framemd5","-").decode()
            resumed=[line.split()[-1] for line in jump.splitlines() if not line.startswith("#")]
            assert len(resumed)==1 and resumed[0] in hashes[47:51], (name,[hashes.index(x) for x in resumed])
        pcm=ff("-i",uri,"-map","0:a","-f","s16le","-")
        assert len(pcm)>420000 and any(pcm)
        data2=hpp("media.refresh",sessionId=data["sessionId"],version=data["version"])
        assert data2["version"]>data["version"]
        for dead in [uri,data2["url"]]:
            if dead==data2["url"]:hpp("media.release",sessionId=data2["sessionId"])
            try:opener.open(dead,timeout=5)
            except urllib.error.HTTPError: pass
            else:raise AssertionError("stale media survived invalidation")
        print(json.dumps(dict(media=name,uniqueFrames=len(set(hashes)),pcmBytes=len(pcm),seekFrame=None if fragmented else hashes.index(resumed[0]),fragmentStartFrame=48 if fragmented else None,sha256=hashlib.sha256("".join(hashes).encode()).hexdigest(),vtt=True,refreshed=True,released=True)))
    assert any(n=="clip.mp4" and r for n,r in Origin.calls)
    print("PASS: original video, two HLS forms, audio decode, SRT/VTT, Range, seek, fragment jump, refresh and release.")

if __name__=="__main__":
    broker=str(Path(sys.argv[1]).resolve())
    with tempfile.TemporaryDirectory() as root,contextlib.chdir(root):
        env={k:v for k,v in os.environ.items() if not k.lower().endswith("_proxy")}
        env.update(HG_NSH_DATA_DIR=str(Path(root)/"profile"),HGHUB_STRICT="0",NO_PROXY="127.0.0.1")
        fixtures()
        with ThreadingHTTPServer(("127.0.0.1",0),Origin) as server:
            base="http://127.0.0.1:"+str(server.server_port)
            threading.Thread(target=server.serve_forever,daemon=True).start()
            with subprocess.Popen([broker],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,encoding="utf8",env=env) as api:
                try:test()
                finally:
                    api.stdin.close()
                    server.shutdown()
