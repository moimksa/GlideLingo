#!/usr/bin/env python3
"""Fail closed on unexpected paths or obvious secrets in the Git index.

Reads only staged Git objects. Never print matching content. This is a
backstop, not a replacement for reviewing the diff and viewing every image.
"""
from pathlib import PurePosixPath
import re
import subprocess
import sys


def git(*args):
    return subprocess.check_output(["git", *args])


paths = re.compile(
    r"(README(?:\.en)?\.md|LICENSE|SECURITY\.md|CONTRIBUTING\.md|\.gitignore|"
    r"\.swift-format|build\.sh|Resources/(Info\.plist|PrivacyInfo\.xcprivacy)|"
    r"Sources/(App|Capture|UI|Translation)/\w+\.swift|(?:Tests|Tools)/\w+\.swift|"
    r"scripts/(cover\.sh|check-public\.py)|docs/[\w-]+\.md|"
    r"docs/images/[\w-]+\.(?:png|jpg)|\.github/ISSUE_TEMPLATE/[\w-]+\.yml)"
)
patterns = [
    rb"\b(?:sk-|gsk_|gh[pousr]_|github_pat_|AKIA|AIza|xox[baprs]-)[A-Za-z0-9_.-]{14,}",
    rb"-----BEGIN [A-Z ]*PRIVATE KEY-----",
    rb"(?i)(?:authorization:\s*bearer\s+|api[_-]?key[\"']?\s*[:=]\s*[\"'])[A-Za-z0-9._-]{15,}",
    rb"(?i)https?://[^\s/?]+:[^\s/]+@",
    rb"/(?:Users|home|var/folders)/[^/\s]+/",
    rb"(?i)[\w+.-]+@[\w-]+\.(?:com|net|edu|org|cn)\b",
]
def public_image(path, data):
    if path.endswith(".jpg"):
        return data.startswith(b"\xff\xd8\xff") and not any(
            mark in data for mark in (b"Exif\x00", b"http://ns.adobe.com", b"Photoshop 3.0")
        )
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        return False
    offset = 8
    while offset + 12 <= len(data):
        size = int.from_bytes(data[offset:offset + 4], "big")
        chunk = data[offset + 4:offset + 8]
        if chunk in (b"eXIf", b"tEXt", b"iTXt", b"zTXt", b"tIME"):
            return False
        offset += 12 + size
        if chunk == b"IEND":
            return offset == len(data)
    return False


bad = []
count = 0
for line in git("ls-files", "-s", "-z").split(b"\0"):
    if not line:
        continue
    count += 1
    meta, name = line.split(b"\t", 1)
    mode, sha, stage = meta.decode().split()
    path = name.decode()
    if not paths.fullmatch(path) or mode not in {"100644", "100755"} or stage != "0":
        bad.append((path, "unexpected file, mode or conflict"))
        continue
    data = git("cat-file", "blob", sha)
    if PurePosixPath(path).suffix in (".png", ".jpg"):
        if not public_image(path, data):
            bad.append((path, "unexpected image or private metadata"))
    elif b"\0" in data:
        bad.append((path, "binary file"))
    if any(re.search(pattern, data) for pattern in patterns):
        bad.append((path, "possible secret or personal data"))

for path, issue in bad:
    print(f"{path}: {issue}", file=sys.stderr)
print(f"Checked {count} staged files, {len(bad)} issue(s).")
sys.exit(bool(bad) or count == 0)
