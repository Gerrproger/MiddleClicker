#!/usr/bin/env python3
"""Build a universal macOS 13+ application using the installed Xcode SDK."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / ".build"
DIST = ROOT / "dist"
APP = DIST / "MiddleClicker.app"


def run(*command):
    subprocess.run(command, check=True)


def build_architecture(architecture):
    output = BUILD / ("MiddleClicker-" + architecture)
    sources = sorted((ROOT / "Sources/MiddleClicker").glob("*.swift"))
    run("xcrun", "swiftc", "-swift-version", "5", "-O", "-module-name", "MiddleClicker",
        "-target", architecture + "-apple-macos13.0", "-sdk", SDK,
        "-framework", "AppKit", "-framework", "ApplicationServices", "-framework", "CoreGraphics",
        "-framework", "IOKit", "-framework", "ServiceManagement",
        *map(str, sources), "-o", str(output))
    return output


def assemble_app(app, binaries):
    executable_folder = app / "Contents/MacOS"
    resources = app / "Contents/Resources"
    executable_folder.mkdir(parents=True)
    resources.mkdir(parents=True)
    binary = executable_folder / "MiddleClicker"
    run("xcrun", "lipo", "-create", *map(str, binaries), "-output", str(binary))
    binary.chmod(0o755)
    shutil.copyfile(ROOT / "packaging/Info.plist", app / "Contents/Info.plist")
    shutil.copyfile(ROOT / "Assets/AppIcon.icns", resources / "AppIcon.icns")
    shutil.copyfile(ROOT / "LICENSE", resources / "LICENSE")
    shutil.copyfile(ROOT / "packaging/Read Me.txt", resources / "Read Me.txt")
    (app / "Contents/PkgInfo").write_bytes(b"APPL????")
    identity = os.environ.get("MIDDLECLICKER_SIGNING_IDENTITY", "-")
    timestamp = "--timestamp=none" if identity == "-" else "--timestamp"
    run("/usr/bin/codesign", "--force", "--sign", identity, "--options", "runtime", timestamp, str(app))
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", str(app))
    architectures = subprocess.check_output(["xcrun", "lipo", "-archs", str(binary)], text=True).split()
    if set(architectures) != {"arm64", "x86_64"}:
        raise RuntimeError("The release must include both arm64 and x86_64.")
    with (app / "Contents/Info.plist").open("rb") as file:
        return plistlib.load(file)["CFBundleShortVersionString"]


def install_app(staged_app):
    backup = DIST / (".MiddleClicker-previous-" + uuid.uuid4().hex + ".app")
    if APP.exists():
        APP.rename(backup)
    try:
        staged_app.rename(APP)
    except OSError:
        if backup.exists():
            backup.rename(APP)
        raise
    if backup.exists():
        shutil.rmtree(backup)


if __name__ == "__main__":
    BUILD.mkdir(exist_ok=True)
    DIST.mkdir(exist_ok=True)
    SDK = subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip()
    with ThreadPoolExecutor(max_workers=2) as pool:
        binaries = list(pool.map(build_architecture, ["arm64", "x86_64"]))
    with tempfile.TemporaryDirectory(prefix=".MiddleClicker-", dir=DIST) as staging:
        staged_app = Path(staging) / "MiddleClicker.app"
        version = assemble_app(staged_app, binaries)
        install_app(staged_app)
    print("Built MiddleClicker " + version + " for Apple Silicon and Intel: " + str(APP))
