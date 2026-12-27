#!/usr/bin/env python3
"""Set the CI bundle version and print it for the tagging job."""
from pathlib import Path
import plistlib
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PLIST = ROOT / "packaging/Info.plist"
VERSION = re.compile(r"v?(\d+)\.(\d+)\.(\d+)")


def parse_version(value):
    match = VERSION.fullmatch(value)
    return tuple(map(int, match.groups())) if match else None


def git_tags(*args):
    return subprocess.check_output(["git", "tag", *args], cwd=ROOT, text=True).splitlines()


def main():
    with PLIST.open("rb") as file:
        info = plistlib.load(file)
    base = parse_version(info["CFBundleShortVersionString"])
    if base is None:
        raise ValueError("CFBundleShortVersionString must be X.Y.Z")

    # A rerun of an already tagged commit keeps the original version.
    existing = [parse_version(tag) for tag in git_tags("--points-at", "HEAD")]
    existing = [version for version in existing if version is not None]
    if existing:
        version = max(existing)
    else:
        versions = [parse_version(tag) for tag in git_tags("--list")]
        latest = max((v for v in versions if v is not None), default=None)
        if latest is None or base > latest:
            version = base
        else:
            major, minor, patch = latest
            version = (major, minor, patch + 1)

    text = ".".join(map(str, version))
    info["CFBundleShortVersionString"] = text
    info["CFBundleVersion"] = text
    with PLIST.open("wb") as file:
        plistlib.dump(info, file, sort_keys=False)
    print(text)


if __name__ == "__main__":
    main()
