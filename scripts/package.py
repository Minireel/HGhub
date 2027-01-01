"""Build the private Win64 test kit. Uses a clean staging directory, never a live profile."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
RESOURCE = ROOT / 'scripts' / 'win-resource'
BROKER = 'hghub-broker.exe'
WEBVIEW = 'WebView2Loader.dll'
MEDIA = ['mpv.exe', 'vulkan-1.dll', 'Apache-2.0.txt', 'Copyright.txt',
         'GPL-2.txt','GPL-3.txt','LGPL-2.1.txt','VulkanRT-License.txt','LICENSE-SOURCES.txt']
SDK_NOTICES = ['WebView2-LICENSE.txt', 'WebView2-NOTICE.txt', 'WebView2-rs-LICENSE.txt']
DEPENDENCIES = {
    WEBVIEW: '86545b66cdb0603bc26b626fb9ad610cb6e71f28d468f5ea66df23b03dda96d5',
    'mpv.exe': '96339a3869bdbaeb4dde87bd38bada73dfdd7ac36a9b8b3139a27d947e5dc1f0',
    'vulkan-1.dll': 'e1fcfc9489beefa6a6d9d11d6c7517f6a2b7f16e0d3fb8f4103bee0210f314a3',
}


def digest(file):
    with file.open('rb') as src:
        return hashlib.file_digest(src, 'sha256').hexdigest()


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def pe_sections(path):
    # Confirm AMD64 PE32+, and retain the bytes loaded by Windows. GNU strip
    # may replace file padding after a section's virtual end with zeros.
    with path.open('rb') as f:
        if f.read(2) != b'MZ':
            raise ValueError(f'Not a Windows executable: {path}')
        f.seek(0x3c)
        f.seek(struct.unpack('<I',f.read(4))[0])
        sig, machine, count, size, magic = struct.unpack('<4sHH12xH2xH',f.read(26))
        if sig != b'PE\0\0' or machine != 0x8664 or magic != 0x20b:
            raise ValueError(f'Expected Windows x64: {path}')
        f.seek(size-2, 1)
        sections = {}
        for _ in range(count):
            name, virtual_size, address, raw_size, offset = struct.unpack('<8sIIII16x', f.read(40))
            save = f.tell()
            f.seek(offset)
            sections[name.rstrip(b'\0')] = (address, virtual_size,
                hashlib.sha256(f.read(min(raw_size, virtual_size))).digest())
            f.seek(save)
    return sections


def put(src, dest):
    if src.name in DEPENDENCIES and digest(src) != DEPENDENCIES[src.name]:
        raise ValueError(f'Unexpected upstream SHA-256: {src}')
    if src.suffix.lower() in ('.dll', '.exe'):
        pe_sections(src)
    shutil.copyfile(src, dest / src.name)


def stage(app, opts):
    exe = app / 'HGhub.exe'
    runtime = app / 'nsh'
    capabilities = json.loads((runtime / 'capabilities.json').read_bytes())
    if not set(capabilities['process']['execute']).issubset(
        {'asset:/@hghub/' + BROKER, 'asset:/@hghub/hghub-broker'}
    ):
        raise ValueError('Application must only launch its own packaged broker')
    if capabilities['network']['hosts'] != ['127.0.0.1']:
        raise ValueError('HPP owns the network; the UI only needs its loopback')
    for name in ['bundle.nshc', 'app.json', 'icon.ico']:
        if not (runtime / name).stat().st_size:
            raise ValueError(f'Missing resource: {name}')
    original = pe_sections(exe)
    if sys.platform != 'win32' and b'.rsrc' not in original:
        # NSH only uses UpdateResourceW on Windows. On the Linux build
        # worker, trim the COFF debug table before using resedit instead.
        run('x86_64-w64-mingw32-strip', '--strip-all', exe)
        run('node', RESOURCE / 'embed.mjs', app)
        result = pe_sections(exe)
        if b'.rsrc' not in result or any(result.get(k) != v for k,v in original.items()):
            raise ValueError('Unexpected executable section change after embedding resources')
    host = runtime / 'assets' / '@hghub'
    host.mkdir(parents=True, exist_ok=True)
    put(opts.broker, host)
    put(opts.sdk / WEBVIEW, host)
    (host / 'mpv').mkdir()
    for name in MEDIA:
        put(opts.mpv / name, host / 'mpv')
    licenses = app / 'LICENSES'
    licenses.mkdir()
    for name in SDK_NOTICES:
        put(opts.sdk_notices / name, licenses)
    shutil.copyfile(ROOT / 'LICENSE', licenses / 'HGhub.txt')
    shutil.copyfile(opts.nsh_license, licenses / 'NSH-Apache-2.0.txt')
    shutil.copyfile(ROOT / 'docs/windows-portable.md', app / 'README.md')


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--broker', required=True, type=Path, help='Release hghub-broker.exe')
    p.add_argument('--nsh', default='nsh')
    p.add_argument('--support-kit', type=Path,
                   help='Reuse the tested DLL, independent player and notices from a previous extracted HGhub folder')
    p.add_argument('--nsh-license', type=Path)
    p.add_argument('--sdk', type=Path, help='WebView2Loader.dll + SDK notices')
    p.add_argument('--mpv', type=Path, help='Verified optional player distribution')
    p.add_argument('--out', required=True, type=Path, help='Destination zip file')
    opts = p.parse_args()
    if opts.support_kit:
        if opts.sdk or opts.mpv or opts.nsh_license:
            p.error('Use either --support-kit or individual dependency paths')
        opts.sdk = opts.support_kit / 'nsh' / 'assets' / '@hghub'
        opts.sdk_notices = opts.support_kit / 'LICENSES'
        opts.mpv = opts.sdk / 'mpv'
        opts.nsh_license = opts.sdk_notices / 'NSH-Apache-2.0.txt'
    else:
        if not all((opts.sdk, opts.mpv, opts.nsh_license)):
            p.error('Expected --sdk, --mpv and --nsh-license, or --support-kit')
        opts.sdk_notices = opts.sdk
    if opts.broker.name != BROKER or opts.out.suffix.lower() != '.zip':
        p.error('Expected hghub-broker.exe and a .zip destination')
    if opts.out.exists():
        p.error('Choose a fresh output path; old packages are not overwritten')
    opts.out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=opts.out.parent.resolve()) as workspace:
        build = Path(workspace)
        run(opts.nsh, 'package', '--target', 'windows', '-o', build)
        app = build / 'HGhub'
        stage(app, opts)
        final = build / 'sealed.zip'
        with zipfile.ZipFile(final, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for f in sorted(app.rglob('*')):
                if f.is_file():
                    if f.is_symlink() or 'HGhub.data' in f.parts:
                        raise ValueError(f'Unexpected file in private kit: {f.name}')
                    z.write(f, f.relative_to(build).as_posix())
        with zipfile.ZipFile(final) as z:
            bad = z.testzip()
            if bad:
                raise ValueError('CRC failure: '+ bad)
        final.replace(opts.out)
    print(digest(opts.out), opts.out.stat().st_size, opts.out)


if __name__ == '__main__':
    main()
