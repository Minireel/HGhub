"""Independent release audit. Runs without third-party packages. Never executes a ZIP member.
Usage: python verify_portable.py HGhub.zip
Reports PE and archive integrity, NOT a Windows machine boot or playback result.
"""
import hashlib,json,re,sys,struct,tempfile,zipfile,stat
from pathlib import Path, PurePosixPath
def check(c,msg):
 if not c:raise ValueError(msg)
def sha(p):
 with open(p,'rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
class PE:
 def __init__(self,path):
  self.d=path.read_bytes();self.p=path
  check(self.d[:2]==b'MZ','MZ')
  h=self.u(60);check(self.d[h:h+4]==b'PE\0\0','PE')
  arch,n,_,_,_,size,flags=struct.unpack_from('<HHIIIHH',self.d,h+4)
  check(arch==0x8664 and flags&2,'not AMD64 executable')
  self.dll=bool(flags&0x2000)
  self.o=h+24;check(self.h(self.o)==0x20b and size>=224,'not PE32+')
  self.subsystem=self.h(self.o+68)
  self.sections=[]
  for i in range(n):
   off=self.o+size+i*40
   virt,base,length,pointer=struct.unpack_from('<IIII',self.d,off+8)
   check(pointer+length<=len(self.d),'truncated section')
   self.sections.append((base,length,pointer))
 def u(self,p):return struct.unpack_from('<I',self.d,p)[0]
 def h(self,p):return struct.unpack_from('<H',self.d,p)[0]
 def index(self,rva):
  for base,length,pointer in self.sections:
   if 0<=rva-base<length:return pointer+rva-base
  raise ValueError('invalid RVA '+hex(rva))
 def cstr(self,rva):
  p=self.index(rva);return self.d[p:self.d.index(b'\0',p,p+1024)].decode('ascii')
 def directory(self,k):
  rva,size=struct.unpack_from('<II',self.d,self.o+112+8*k)
  return self.index(rva) if rva and size else None
 def imports(self,delay=False):
  p=self.directory(13 if delay else 1)
  if p is None:return {}
  result={}
  stride=32 if delay else 20
  while any(self.d[p:p+stride]):
   if delay:check(self.u(p)&1,'unhandled delay VA')
   dll=self.cstr(self.u(p+(4 if delay else 12))).lower()
   table=self.u(p+16) if delay else self.u(p) or self.u(p+16)
   tn=self.index(table)
   while True:
    imp=struct.unpack_from('<Q',self.d,tn)[0]
    if not imp:break
    if not imp>>63: result.setdefault(dll,set()).add(self.cstr(imp+2))
    else:result.setdefault(dll,set()).add('#'+str(imp&65535))
    tn+=8
   p+=stride
  return result
 def exports(self):
  p=self.directory(0)
  if p is None:return set()
  table=self.index(self.u(p+32))
  return {self.cstr(self.u(table+i*4)) for i in range(self.u(p+24))}
 def resources(self):
  p=self.directory(2)
  if p is None:return set()
  return {self.u(p+16+8*k) for k in range(self.h(p+12)+self.h(p+14))}
SYSTEM=set((x+'.dll') for x in '''advapi32 bcrypt bcryptprimitives cabinet cfgmgr32 comctl32 comdlg32 coremessaging crypt32 cryptbase d2d1 d3d11 d3d9 dcomp dnsapi dwrite dwmapi dxgi dxva2 gdi32 glu32 imm32 iphlpapi kernel32 kernelbase ktmw32 mf mfplat mfreadwrite mfuuid mpr msacm32 msvcrt ntdll ole32 oleaut32 opengl32 powrprof propsys psapi rpcrt4 secur32 setupapi uiautomationcore wldap32 avicap32 shell32 shlwapi user32 userenv uxtheme version win32u windowscodecs wininet winmm winhttp winspool wintrust ws2_32 wtsapi32 xaudio2_8 combase ucrtbase avrt dxcore dxcoreapi hid cryptui urlmon runtimeobject ncrypt winmmbase usp10 netapi32 normaliz winusb shcore d3dcompiler_47 dwmapi profapi dbghelp'''.split())
def verify(archive):
 print('SHA256',sha(archive),archive.name,archive.stat().st_size)
 with tempfile.TemporaryDirectory(prefix='HGhub 提取测试 ') as scratch, zipfile.ZipFile(archive) as z:
  paths=set()
  check(sum(i.file_size for i in z.infolist())<1024**3,'unreasonable unpack size')
  for info in z.infolist():
   raw=info.filename
   check(not re.search(r'[\\:*?"<>|\x00-\x1f]',raw),'bad Windows character')
   path=PurePosixPath(raw)
   check(path.parts and not path.is_absolute() and '..' not in path.parts,'unsafe path')
   check(not stat.S_ISLNK(info.external_attr>>16),'symlink')
   check(all(s.rstrip(' .')==s and not re.match(r'(?i)^(aux|prn|nul|con|com[1-9]|lpt[1-9])(\.|$)',s) for s in path.parts),'bad Windows name')
   check(not any(s.lower() in {'.git','.env','node_modules','hghub.data','session.lock','preferences.json','security.json'} for s in path.parts),'developer/user data')
   key=path.as_posix().casefold()
   check(key not in paths,'duplicate path after case fold');paths.add(key)
   check(info.compress_type in (zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED),'unsupported Explorer compression')
   check(not info.flag_bits & 1,'encrypted member')
   check(all(ord(c)<128 for c in raw) or info.flag_bits & 2048,'missing UTF-8 flag')
  check(z.testzip() is None,'CRC errors')
  z.extractall(scratch)
  candidates=list(Path(scratch).rglob('HGhub.exe'));check(len(candidates)==1,'HGhub.exe count')
  root=candidates[0].parent
  check(all(p.is_relative_to(root) for p in Path(scratch).rglob('*') if p.is_file()),'outside portable root')
  nsh=root/'nsh'; app=json.loads((nsh/'app.json').read_bytes())
  check(app['name']=='HGhub' and app['id']=='dev.hghub.desktop','identity')
  check((nsh/'bundle.nshc').stat().st_size>4096,'missing or probe bytecode')
  cap=json.loads((nsh/'capabilities.json').read_bytes())
  grants=cap['process']['execute'];check(set(grants).issubset({'asset:/@hghub/hghub-broker.exe','asset:/@hghub/hghub-broker'}),'process allowlist')
  check('*' not in cap['network']['hosts'],'network too broad')
  ico=(nsh/'icon.ico').read_bytes();check(ico[:4]==b'\0\0\1\0' and len(ico)>120,'ICO')
  broker=nsh/'assets/@hghub/hghub-broker.exe'
  loader=broker.with_name('WebView2Loader.dll')
  check(loader.is_file() and broker.is_file(),'missing DLL or broker')
  check((broker.parent/'mpv/mpv.exe').is_file() and (broker.parent/'mpv/vulkan-1.dll').is_file(),'missing portable fallback')
  check((broker.parent/'mpv/LICENSE-SOURCES.txt').is_file() and (root/'LICENSES/HGhub.txt').is_file(),'missing notices')
  executable={p:PE(p) for p in root.rglob('*') if p.suffix.lower() in {'.dll','.exe'}}
  check(not executable[candidates[0]].dll and executable[candidates[0]].subsystem==2,'main not GUI')
  check({3,14,16,24}<=executable[candidates[0]].resources(),'missing icon, version or manifest')
  check(not executable[broker].dll and executable[loader].dll,'wrong PE flags')
  check('webview2loader.dll' in executable[broker].imports(),'unexpected broker or loader dependency')
  for p,pe in executable.items():
   files={v.name.lower():obj for v,obj in executable.items() if v.parent==p.parent}
   immediate=pe.imports();delay=pe.imports(True)
   print('PE',p.relative_to(root),'sha256',sha(p),'resources',sorted(pe.resources()),'imports',len(immediate),'delay',sorted(delay))
   print(' | '.join(sorted(immediate)))
   for lib,methods in {**immediate,**delay}.items():
    if lib in files:
     missing=methods-files[lib].exports()
     check(not missing,f'{lib} missing exports {missing}')
     print('resolved',lib,len(methods),'imports')
    elif not lib.startswith(('api-ms-','ext-ms-')):check(lib in SYSTEM,'unreviewed external dependency: '+lib)
  print('PASS',len(paths),'ZIP entries;',len(executable),'AMD64 PE images; fresh extraction+CRC, icons, version, grants and dependencies.')
  print('Static PE checks only; excludes runtime module discovery, drivers, Windows N media components, and WebView2 runtime.')
if __name__=='__main__':verify(Path(sys.argv[1]))
