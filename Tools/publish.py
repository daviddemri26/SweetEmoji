#!/usr/bin/env python3
"""Rehearse a release locally, or publish the DMG before announcing it on Pages."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
REPO = "github.com/daviddemri26/SweetEmoji"
SITE = "https://daviddemri26.github.io/SweetEmoji/"
DOWNLOAD = f"https://{REPO}/releases/download/"
BIN = ROOT / ".build/artifacts/sparkle/Sparkle/bin"
FEED = Path("docs/appcast.xml")
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def run(*args, capture=False, stdin=None):
    result = subprocess.run(args, check=True, text=True, input=stdin,
                            stdout=subprocess.PIPE if capture else None)
    return result.stdout.strip() if capture else None


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def version_tuple(version):
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version), f"Expected x.y.z, got {version}")
    return tuple(map(int, version.split(".")))


def check_version(version, build):
    # 1.0.0 (2) was the last release without an appcast.
    previous, number = "1.0.0", 2
    if FEED.exists():
        item = ET.parse(FEED).find("channel/item")
        previous = item.findtext(SPARKLE + "shortVersionString")
        number = int(item.findtext(SPARKLE + "version"))
    require(version_tuple(version) > version_tuple(previous) and int(build) > number,
            f"Increase both version and build in Resources/Info.plist beyond {previous} ({number}).")
    return "v" + previous


def download_pages(version):
    """Prepare changes in memory. Fail before uploading if the site template changed."""
    pages = {}
    for path in [Path("README.md"), Path("docs/index.html")]:
        text, count = re.subn(re.escape(DOWNLOAD) + r"v[0-9.]+/SweetEmoji-[0-9.]+\.dmg",
                              f"{DOWNLOAD}v{version}/SweetEmoji-{version}.dmg", path.read_text())
        require(count == 1, f"Expected one versioned download link in {path}")
        if path.name == "index.html":
            text, count = re.subn(r'(<p class="compatibility">)v[0-9.]+',
                                  rf"\g<1>v{version}", text)
            require(count == 1, "Expected one version label on the website.")
        pages[path] = text.encode()
    return pages


def check_source(tag, previous_tag, resume):
    require(run("git", "branch", "--show-current", capture=True) == "main" and
            not run("git", "status", "--porcelain", capture=True), "Publish from a clean main branch.")
    for option in [[], ["--push"]]:
        url = run("git", "remote", "get-url", *option, "origin", capture=True)
        require(url.removesuffix(".git") in (f"https://{REPO}", "git@" + REPO.replace("/", ":", 1)),
                "Unexpected origin for SweetEmoji.")
    head = run("git", "rev-parse", "HEAD", capture=True)
    tag_ref = "refs/tags/" + tag
    refs = run("git", "ls-remote", "origin", "refs/heads/main", tag_ref, tag_ref + "^{}", capture=True)
    remote = {ref: sha for sha, ref in (line.split() for line in refs.splitlines())}
    require(remote.get("refs/heads/main") == head, "Sync main with origin before publishing.")
    existing = remote.get(tag_ref + "^{}", remote.get(tag_ref))
    require(existing == (head if resume else None), "Unexpected tag. Never overwrite a public release.")
    latest = run("gh", "release", "view", "--repo", REPO, "--json", "tagName", "--jq", ".tagName", capture=True)
    require(latest == (tag if resume else previous_tag), f"Unexpected latest release {latest}.")
    return head


def preview_keys():
    # Keep the disposable secret in memory. Never sign a test update with the production key.
    return run("xcrun", "--sdk", "macosx", "swift", "-e", """
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
print(key.publicKey.rawRepresentation.base64EncodedString())
print(key.rawRepresentation.base64EncodedString())
""", capture=True).splitlines()


def appcast(dmg, notes, info, prefix, secret=None, resume=False):
    account = info["CFBundleIdentifier"]
    key = ["--ed-key-file", "-"] if secret else ["--account", account]
    feed = dmg.parent / "appcast.xml"
    if not resume:
        # Isolate this version so old builds, archives and deltas can never leak into the feed.
        with tempfile.TemporaryDirectory() as folder:
            archive = Path(folder) / dmg.name
            shutil.copyfile(dmg, archive)
            archive.with_suffix(".md").write_text(notes)
            run(BIN / "generate_appcast", *key, "--embed-release-notes", "--maximum-deltas", "0",
                "--download-url-prefix", prefix, "--link", SITE, folder, stdin=secret)
            shutil.copyfile(archive.with_name(feed.name), feed)
    run(BIN / "sign_update", *key, "--verify", feed, stdin=secret)
    channel = ET.parse(feed).find("channel")
    require(channel.findtext(SPARKLE + "bundleIdentifier") == account and len(channel.findall("item")) == 1,
            "Unexpected appcast bundle identifier or update count.")
    item = channel.find("item")
    for field, plist_key in [("version", "CFBundleVersion"), ("shortVersionString", "CFBundleShortVersionString"),
                             ("minimumSystemVersion", "LSMinimumSystemVersion")]:
        require(item.findtext(SPARKLE + field) == info[plist_key], f"Unexpected appcast {field}.")
    enclosure = item.find("enclosure")
    require(enclosure.get("url") == prefix + dmg.name and enclosure.get("length") == str(dmg.stat().st_size)
            and item.findtext("description", "").strip() == notes.strip(), "Incorrect DMG or release notes.")
    run(BIN / "sign_update", *key, "--verify", dmg, enclosure.attrib[SPARKLE + "edSignature"], stdin=secret)
    return feed.read_bytes()


def verify_public(url, expected, attempts=4):
    # Verify anonymous downloads and tolerate GitHub Pages deployment delays.
    with tempfile.TemporaryDirectory() as folder:
        target = Path(folder) / "download"
        for attempt in range(attempts):
            if attempt:
                time.sleep(10)
            result = subprocess.run(["curl", "-q", "--fail", "--silent", "--show-error", "--location",
                                     "--proto", "=https", "--max-time", "45", "-o", target, url])
            if result.returncode == 0 and target.read_bytes() == expected:
                return
    raise SystemExit(f"Could not verify public bytes at {url}")


def publish_pages(pages, version):
    for path, contents in pages.items():
        path.write_bytes(contents)
    run("git", "add", "--", *pages)
    run("git", "--no-pager", "diff", "--cached", "--", *pages)
    run("git", "commit", "--only", "-m", f"chore(release): publish SweetEmoji {version} update feed",
        "-m", "- Publish the signed Sparkle appcast\n- Refresh the website and README download links", "--", *pages)
    run("git", "push", "origin", "HEAD:refs/heads/main")
    verify_public(SITE + FEED.name, pages[FEED], attempts=31)
    verify_public(SITE, pages[Path("docs/index.html")], attempts=8)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--publish", action="store_true", help="Notarize, publish on GitHub and push the signed feed.")
    modes.add_argument("--resume", action="store_true", help="Finish Pages after a successful GitHub upload.")
    args = parser.parse_args()
    os.chdir(ROOT)
    preview = not (args.publish or args.resume)
    info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
    version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    previous_tag = check_version(version, build)
    tag = "v" + version
    prefix = DOWNLOAD + tag + "/"
    notes = Path("ReleaseNotes.md").read_text()
    require(notes.startswith(f"# SweetEmoji {version}\n") and notes.split("\n", 1)[1].strip(),
            "Update ReleaseNotes.md to match this version.")
    require(info["SUFeedURL"] == SITE + FEED.name, "Unexpected update URL.")
    pages = download_pages(version)
    folder = Path(".build") / ("preview" if preview else "publish-" + tag)
    folder.mkdir(parents=True, exist_ok=True)
    dmg = folder / f"SweetEmoji-{version}.dmg"
    checksum = dmg.with_suffix(".dmg.sha256")
    if not preview:
        head = check_source(tag, previous_tag, args.resume)
    secret = None
    if not args.resume:
        run(sys.executable, "-m", "unittest", "discover", "-s", "Tests")
        run("xcrun", "--sdk", "macosx", "swift", "test", "--disable-automatic-resolution")
    if preview:
        public, secret = preview_keys()
        run("./Tools/build.sh", "--preview-dmg", public)
    else:
        public = run(BIN / "generate_keys", "--account", info["CFBundleIdentifier"], "-p", capture=True)
        require(public == info["SUPublicEDKey"], "The Sparkle key in Keychain does not match Info.plist.")
        if args.publish:
            run("./Tools/build.sh", "--dmg")
            for path in (dmg, checksum):
                shutil.copyfile(Path(".build") / path.name, path)
        digest = hashlib.sha256(dmg.read_bytes()).hexdigest()
        require(checksum.read_text().split() == [digest, dmg.name], "DMG checksum mismatch.")
    pages[FEED] = appcast(dmg, notes, info, prefix, secret, args.resume)
    if preview:
        print(f"Verified local preview in {folder}. Nothing was uploaded.")
        return

    require(check_source(tag, previous_tag, args.resume) == head, "Source changed while building.")
    if args.publish:
        run("gh", "release", "create", tag, dmg, checksum, "--repo", REPO, "--target", head,
            "--title", "SweetEmoji " + version, "--notes-file", "ReleaseNotes.md", "--latest")
    for file in (dmg, checksum):
        verify_public(prefix + file.name, file.read_bytes())
    require(check_source(tag, previous_tag, True) == head, "Source changed during upload.")
    publish_pages(pages, version)
    print(f"Verified SweetEmoji {version} and {SITE}{FEED.name}")


if __name__ == "__main__":
    main()
