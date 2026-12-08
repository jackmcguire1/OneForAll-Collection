#!/usr/bin/env python3
"""Check each addon folder against its TOC, and optionally zip or install it.

Every folder under addons/ with a TOC of the same name is an addon. Each one is checked,
zipped, released and uploaded to its own CurseForge project on its own.

WoW only loads the files the TOC lists, and says nothing about a listed file that
doesn't exist, so the check fails on either mismatch.

Usage:
  uv run tools/build.py                          # check every addon
  uv run tools/build.py --addon NAME --zip       # also write dist/NAME.zip
  uv run tools/build.py --install "<WoW>/_forever_/Interface/AddOns"
  uv run tools/build.py --matrix                 # the addons as JSON, for the CI matrix
"""
import argparse
import json
import re
import shutil
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADDONS = ROOT / "addons"
SKIP_FILES = {".gitkeep", ".DS_Store"}
# Each addon's notes for the repo and CurseForge live beside its code but aren't shipped.
REPO_ONLY = {"CHANGELOG.md", "DESCRIPTION.md", "README.md"}


class Addon:
    def __init__(self, folder: Path):
        self.folder = folder
        self.name = folder.name
        self.toc = folder / f"{self.name}.toc"

    def field(self, key: str) -> str | None:
        """A `## Key: value` line of the TOC, or None."""
        pattern = re.compile(rf"^##\s*{re.escape(key)}\s*:\s*(.*?)\s*$")
        for line in self.toc.read_text().splitlines():
            match = pattern.match(line)
            if match:
                return match.group(1)
        return None

    def toc_files(self) -> list[str]:
        """Files the TOC loads, as forward-slash paths relative to the addon folder."""
        files = []
        for line in self.toc.read_text().splitlines():
            line = line.strip()
            if line and not line.startswith("#"):
                files.append(line.replace("\\", "/"))
        return files

    def check(self) -> list[str]:
        listed = self.toc_files()
        on_disk = {path.relative_to(self.folder).as_posix() for path in self.folder.rglob("*.lua")}
        toc = f"{self.name}/{self.toc.name}"
        errors = [f"{toc} lists {name}, which doesn't exist" for name in listed
                  if not (self.folder / name).is_file()]
        errors += [f"{name} is listed twice in {toc}" for name in sorted({n for n in listed if listed.count(n) > 1})]
        # Compared without case: WoW's file lookups ignore it, but a Linux checkout doesn't.
        lowered = {name.lower() for name in listed}
        errors += [f"{self.name}/{name} isn't listed in {toc}, so WoW won't load it" for name in sorted(on_disk)
                   if name.lower() not in lowered]
        for key in ("Interface", "Title", "Version"):
            if not self.field(key):
                errors.append(f"{toc} has no ## {key}")
        return errors

    def files(self):
        for path in sorted(self.folder.rglob("*")):
            if path.is_file() and path.name not in SKIP_FILES and path.name not in REPO_ONLY:
                yield path

    def zip(self, dist: Path) -> Path:
        dist.mkdir(exist_ok=True)
        archive = dist / f"{self.name}.zip"
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as zf:
            for path in self.files():
                zf.write(path, path.relative_to(ADDONS))  # the zip holds the addon's folder
        return archive

    def install(self, addons_dir: Path) -> Path:
        target = addons_dir.expanduser() / self.name
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(self.folder, target, ignore=shutil.ignore_patterns(*SKIP_FILES, *REPO_ONLY))
        return target

    def matrix_entry(self) -> dict:
        return {
            "name": self.name,
            "title": self.field("Title"),
            "version": self.field("Version"),
            # Tags are per addon, since each has its own version and CurseForge project.
            "tag": f"{self.name}-v{self.field('Version')}",
        }


def discover() -> list[Addon]:
    return [Addon(folder) for folder in sorted(ADDONS.iterdir())
            if folder.is_dir() and (folder / f"{folder.name}.toc").is_file()]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--addon", action="append", metavar="NAME", help="only this addon (repeatable)")
    parser.add_argument("--zip", action="store_true", help="write dist/<addon>.zip for each addon")
    parser.add_argument("--install", metavar="ADDONS_DIR", help="copy the addons into this Interface/AddOns folder")
    parser.add_argument("--matrix", action="store_true", help="print the addons as a JSON list and stop")
    args = parser.parse_args()

    addons = discover()
    if args.addon:
        known = {addon.name: addon for addon in addons}
        missing = [name for name in args.addon if name not in known]
        if missing:
            print(f"error: no addon named {', '.join(missing)} under addons/", file=sys.stderr)
            return 1
        addons = [known[name] for name in args.addon]

    if args.matrix:
        print(json.dumps([addon.matrix_entry() for addon in addons]))
        return 0

    errors = [error for addon in addons for error in addon.check()]
    for error in errors:
        print(f"error: {error}", file=sys.stderr)
    if errors:
        return 1
    for addon in addons:
        print(f"{addon.name} {addon.field('Version')}: {len(addon.toc_files())} files listed, all present")

    for addon in addons:
        if args.zip:
            print(f"Wrote {addon.zip(ROOT / 'dist').relative_to(ROOT)}")
        if args.install:
            print(f"Installed to {addon.install(Path(args.install))}")
    if args.install:
        print("/reload picks up changed files; restart WoW after adding new ones.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
