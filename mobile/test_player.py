"""Android NSH player tests with deterministic host/native media events.

Run: python3 mobile/test_player.py /absolute/path/to/nsh
Native decoder and Android hardware are outside this suite.
"""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

mobile = Path(__file__).resolve().parent
with tempfile.TemporaryDirectory(prefix="hghub-android-player-") as root:
    project = Path(root)
    shutil.copytree(mobile.parent / "src", project / "src")
    shutil.copy2(mobile / "nsh.json", project / "nsh.json")
    (project / "App.tsx").write_text((mobile / "App.tsx").read_text().replace('"../src/','"./src/'))
    (project / "tests").mkdir()
    for asset in ("MobilePlayer.fixture.tsx", "MobilePlayback.test.tsx"):
        shutil.copy2(mobile / asset, project / "tests" / asset)
    subprocess.run([str(Path(sys.argv[1]).resolve()), "test", "tests/MobilePlayback.test.tsx"],
                   cwd=project, check=True, timeout=125)
