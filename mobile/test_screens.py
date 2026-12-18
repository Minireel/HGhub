"""Run the shipped Android entry with a simulated handset and isolated host.

python3 mobile/test_screens.py /path/to/nsh
No APK, real video, real file access, or network is needed for this UI suite.
The build stages the Android entry alongside its shared brand assets.
"""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

mobile=Path(__file__).resolve().parent
project=mobile.parent
with tempfile.TemporaryDirectory(prefix="hghub-android-screens-") as work:
    entry=Path(work)
    shutil.copytree(project/"src",entry/"src")
    (entry/"App.tsx").write_text((mobile/"App.tsx").read_text().replace('"../src/','"./src/'))
    shutil.copy2(mobile/"nsh.json",entry/"nsh.json")
    shutil.copy2(mobile/"MobileScreens.test.tsx",entry/"MobileScreens.test.tsx")
    subprocess.run([str(Path(sys.argv[1]).resolve()),"test","MobileScreens.test.tsx"],cwd=entry,check=True,timeout=110)
