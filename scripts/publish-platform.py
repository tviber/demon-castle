"""Publish exactly one lane from this job's commit, using create-only GitHub operations."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

SUFFIX = {
    "macos": "macos-universal.tar.xz",
    "windows": "windows-x86_64.tar.xz",
    "android": "android-arm64.apk",
}


def gh(*args, **kwargs):
    return subprocess.run(["gh", *args], text=True, check=True, **kwargs)


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def publish(root, tag, target, commit, repo):
    if not re.fullmatch(r"v\d+\.\d+\.\d+", tag) or not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ValueError("Invalid release tag or SHA")
    root = root / tag
    asset = root / f"BloodSummonHD-{tag}-{SUFFIX[target]}"
    checks = root / f"SHA256SUMS.{target}"
    if (root / f"BUILD.{target}").read_text() != commit + "\n":
        raise ValueError("Lane artifact belongs to another commit")
    if checks.read_text() != f"{sha256(asset)}  ./{asset.name}\n":
        raise ValueError("Unexpected lane checksum")
    notes = Path(f"docs/releases/{tag}.md")
    if not notes.read_text().strip():
        raise ValueError("Missing release notes")

    # Atomically establish the tag on the intended commit, then resolve it
    # afresh. Concurrent creators may fail harmlessly; another SHA never wins.
    def verify_ref():
        resolved = gh("api", f"repos/{repo}/commits/refs/tags/{tag}", capture_output=True).stdout
        if json.loads(resolved)["sha"] != commit:
            raise ValueError("Release tag points to another commit")

    try:
        verify_ref()
    except subprocess.CalledProcessError:
        try:
            gh("api", f"repos/{repo}/git/refs", "-f", f"ref=refs/tags/{tag}", "-f", f"sha={commit}")
        except subprocess.CalledProcessError:
            pass
        verify_ref()

    marker = f"<!-- automated-platform-publisher:{commit} -->"

    def view():
        result = gh("release", "view", tag, "--json", "isDraft,body", capture_output=True)
        return json.loads(result.stdout)

    try:
        release = view()
    except subprocess.CalledProcessError:
        # This job holds the version's publication queue. Create a draft
        # before any asset uploads so a failed upload cannot expose (or
        # permanently lock) an empty release.
        with TemporaryDirectory() as dest:
            draft_notes = Path(dest) / "notes.md"
            draft_notes.write_text(notes.read_text() + "\n\n" + marker + "\n")
            gh("release", "create", tag, "--verify-tag", "--draft", "--title",
               f"血之召唤 HD {tag}", "--notes-file", str(draft_notes))
        release = view()
    if release["isDraft"] and marker not in release["body"].splitlines():
        raise ValueError("Existing draft is not owned by this release workflow")

    # A partial failure can leave a checksum without an archive, never the
    # other way around. Retry this publisher with the exact original artifact.
    for path in (checks, asset):
        verify_ref()
        # No --clobber. If a previous retry or another publisher won the
        # race, only identical bytes count as a successful publication.
        try:
            gh("release", "upload", tag, str(path))
        except subprocess.CalledProcessError:
            with TemporaryDirectory() as dest:
                gh("release", "download", tag, "--pattern", path.name, "--dir", dest)
                if sha256(Path(dest) / path.name) != sha256(path):
                    raise ValueError(f"Release already has a different {path.name}; preserved it")
    verify_ref()
    if release["isDraft"]:
        gh("release", "edit", tag, "--draft=false")
        if view()["isDraft"]:
            raise ValueError("Release is still a draft after publication")


if __name__ == "__main__":
    publish(Path(sys.argv[1]), os.environ["TAG"], os.environ["TARGET"],
            os.environ["GITHUB_SHA"], os.environ["GH_REPO"])
