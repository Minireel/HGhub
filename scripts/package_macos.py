"""Build the macOS desktop app bundle (and optional DMG) for HGhub."""
import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BROKER_NAME = "hghub-broker"
LOGIN_HELPER_NAME = "hghub-login"
LOGIN_HELPER_SRC = ROOT / "broker" / "macos-login" / "main.swift"

RUST_TARGETS = {
    "arm64": "aarch64-apple-darwin",
    "x86_64": "x86_64-apple-darwin",
}
SWIFT_TARGETS = {
    "arm64": "arm64-apple-macos13.0",
    "x86_64": "x86_64-apple-macos13.0",
}


def host_arch() -> str:
    machine = platform.machine().lower()
    if machine in ("arm64", "aarch64"):
        return "arm64"
    return "x86_64"


def run(*args, cwd=ROOT):
    subprocess.run(args, cwd=cwd, check=True)


def find_assets_dir(app_bundle: Path) -> Path:
    candidates = [
        app_bundle / "Contents" / "Resources" / "nsh",
        app_bundle / "nsh",
    ]
    for path in candidates:
        if path.is_dir():
            return path
    raise FileNotFoundError(f"Could not find NSH runtime directory inside {app_bundle}")


def build_broker_for_arch(target_dir: Path, arch: str, offline: bool) -> Path:
    rust_target = RUST_TARGETS[arch]
    cmd = [
        "cargo",
        "build",
        "--manifest-path",
        str(ROOT / "broker" / "Cargo.toml"),
        "--locked",
        "--release",
        "--target",
        rust_target,
        "--target-dir",
        str(target_dir),
    ]
    if offline:
        cmd.append("--offline")
    run(*cmd)
    broker = target_dir / rust_target / "release" / BROKER_NAME
    if not broker.is_file():
        raise FileNotFoundError(f"Expected compiled broker at {broker}")
    return broker


def build_broker(target_dir: Path, arch: str, offline: bool) -> Path:
    if arch != "universal":
        return build_broker_for_arch(target_dir, arch, offline)
    arm_bin = build_broker_for_arch(target_dir, "arm64", offline)
    x86_bin = build_broker_for_arch(target_dir, "x86_64", offline)
    out_dir = target_dir / "universal" / "release"
    out_dir.mkdir(parents=True, exist_ok=True)
    merged = out_dir / BROKER_NAME
    run("lipo", "-create", "-output", str(merged), str(arm_bin), str(x86_bin))
    return merged


def build_login_helper_for_arch(target_dir: Path, arch: str) -> Path:
    out_dir = target_dir / RUST_TARGETS[arch] / "release"
    out_dir.mkdir(parents=True, exist_ok=True)
    helper = out_dir / LOGIN_HELPER_NAME
    run(
        "swiftc",
        "-O",
        "-target",
        SWIFT_TARGETS[arch],
        "-framework",
        "AppKit",
        "-framework",
        "WebKit",
        "-o",
        str(helper),
        str(LOGIN_HELPER_SRC),
    )
    if not helper.is_file():
        raise FileNotFoundError(f"Expected compiled login helper at {helper}")
    return helper


def build_login_helper(target_dir: Path, arch: str) -> Path:
    if arch != "universal":
        return build_login_helper_for_arch(target_dir, arch)
    arm_bin = build_login_helper_for_arch(target_dir, "arm64")
    x86_bin = build_login_helper_for_arch(target_dir, "x86_64")
    out_dir = target_dir / "universal" / "release"
    out_dir.mkdir(parents=True, exist_ok=True)
    merged = out_dir / LOGIN_HELPER_NAME
    run("lipo", "-create", "-output", str(merged), str(arm_bin), str(x86_bin))
    return merged


def create_dmg(app_bundle: Path, dmg_path: Path, volume_name: str = "HGhub"):
    dmg_path.parent.mkdir(parents=True, exist_ok=True)
    if dmg_path.exists():
        dmg_path.unlink()
    with tempfile.TemporaryDirectory(prefix="hghub-dmg-") as staging:
        stage_dir = Path(staging)
        shutil.copytree(app_bundle, stage_dir / app_bundle.name, symlinks=True)
        os.symlink("/Applications", stage_dir / "Applications")
        run(
            "hdiutil",
            "create",
            "-volname",
            volume_name,
            "-srcfolder",
            str(stage_dir),
            "-ov",
            "-format",
            "UDZO",
            str(dmg_path),
        )


def read_app_version() -> str:
    manifest = json.loads((ROOT / "nsh.json").read_bytes())
    return str(manifest.get("version", "0.1.0"))


def main():
    if sys.platform != "darwin":
        raise SystemExit("scripts/package_macos.py must be run on macOS")

    p = argparse.ArgumentParser(description="Build HGhub.app (and optional DMG) for macOS")
    p.add_argument("--nsh", default="nsh", help="Path to nsh CLI")
    p.add_argument(
        "--arch",
        choices=("arm64", "x86_64", "universal"),
        default=host_arch(),
        help="Target macOS architecture (default: host architecture)",
    )
    p.add_argument("--broker", type=Path, help="Prebuilt release hghub-broker binary")
    p.add_argument("--login-helper", type=Path, help="Prebuilt hghub-login binary")
    p.add_argument("--sign", default="-", help="Code signing identity (default: - for ad hoc)")
    p.add_argument("--offline", action="store_true", help="Pass --offline to cargo and nsh package")
    p.add_argument("--dmg", action="store_true", help="Also generate a compressed UDZO .dmg image")
    p.add_argument("--dmg-out", type=Path, help="Custom output path for the .dmg file")
    p.add_argument("--out", type=Path, default=ROOT / "dist" / "macos", help="Output directory")
    opts = p.parse_args()

    target_dir = ROOT / ".nsh" / "target"
    broker = opts.broker or build_broker(target_dir, opts.arch, opts.offline)
    if not broker.is_file():
        p.error(f"Broker binary not found: {broker}")
    login_helper = opts.login_helper or build_login_helper(target_dir, opts.arch)
    if not login_helper.is_file():
        p.error(f"Login helper binary not found: {login_helper}")

    opts.out.mkdir(parents=True, exist_ok=True)
    pkg_cmd = [
        opts.nsh,
        "package",
        "--target",
        "macos",
        "--arch",
        opts.arch,
        "-o",
        str(opts.out),
    ]
    if opts.sign:
        pkg_cmd.extend(["--sign", opts.sign])
    if opts.offline:
        pkg_cmd.append("--offline")
    run(*pkg_cmd)

    app_bundle = opts.out / "HGhub.app"
    if not app_bundle.is_dir():
        matches = list(opts.out.glob("*.app"))
        if not matches:
            raise FileNotFoundError(f"No .app bundle produced under {opts.out}")
        app_bundle = matches[0]

    runtime = find_assets_dir(app_bundle)
    cap_file = runtime / "capabilities.json"
    if cap_file.is_file():
        capabilities = json.loads(cap_file.read_bytes())
        allowed = {"asset:/@hghub/hghub-broker", "asset:/@hghub/hghub-broker.exe"}
        if not set(capabilities.get("process", {}).get("execute", [])).issubset(allowed):
            raise ValueError("Application must only launch its own packaged broker")

    host_dir = runtime / "assets" / "@hghub"
    host_dir.mkdir(parents=True, exist_ok=True)
    dest = host_dir / BROKER_NAME
    shutil.copyfile(broker, dest)
    os.chmod(dest, 0o755)
    helper_dest = host_dir / LOGIN_HELPER_NAME
    shutil.copyfile(login_helper, helper_dest)
    os.chmod(helper_dest, 0o755)
    if opts.sign:
        run("codesign", "--force", "--deep", "--sign", opts.sign, str(app_bundle))
    print(f"Packaged macOS app ({opts.arch}): {app_bundle}")
    print(f"Embedded broker: {dest}")
    print(f"Embedded login helper: {helper_dest}")

    if opts.dmg or opts.dmg_out:
        version = read_app_version()
        dmg_path = opts.dmg_out or (opts.out / f"HGhub-{version}-macos-{opts.arch}.dmg")
        create_dmg(app_bundle, dmg_path)
        print(f"Created DMG: {dmg_path}")


if __name__ == "__main__":
    main()
