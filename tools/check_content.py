#!/usr/bin/env python3
"""Check manifest contents and authored asset digests without opening Godot."""
import hashlib
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
manifest = json.loads((ROOT / "assets/manifest.json").read_text())
version = manifest["version"]
errors = []
files = set()
checksums = 0


def check(ok, label):
    if not ok:
        errors.append(label)


for entry in manifest["assets"]:
    # Optional owner tracks are omitted by git archive and by the app export.
    optional = entry["name"] == "Optional randomized background playlist"
    present = 0
    for pattern in entry["files"]:
        matches = [p for p in ROOT.glob(pattern) if p.is_file()]
        if not optional:
            check(matches, "missing " + pattern)
        present += len(matches)
        files.update(p.relative_to(ROOT).as_posix() for p in matches)
    if optional:
        check(present in (0, len(entry["files"])), "partial optional soundtrack")
    for relative, expected in entry.get("sha256", {}).items():
        check(relative in entry["files"], "orphan digest " + relative)
        file = ROOT / relative
        if file.is_file():
            check(hashlib.sha256(file.read_bytes()).hexdigest() == expected, "changed " + relative)
        checksums += 1

for model in (ROOT / "assets/models").rglob("*.glb"):
    check(model.relative_to(ROOT).as_posix() in files, "unlisted " + model.name)
for folder in ("assets/models/combat", "assets/models/explore", "assets/collision"):
    for path in (ROOT / folder).rglob("*"):
        if path.is_file() and path.suffix in (".png", ".glb", ".res"):
            check(path.relative_to(ROOT).as_posix() in files, "missing provenance " + path.name)
for name, key in [
    ("project.godot", "config/version"),
    ("export_presets.cfg", "application/version"),
    ("export_presets.cfg", "application/short_version"),
    ("scripts/core/Game.gd", "const VERSION"),
]:
    pattern = re.escape(key) + r'\s*:?=\s*"' + re.escape(version) + r'"'
    check(re.search(pattern, (ROOT / name).read_text()), name + " version mismatch")

print(f'Content v{version} / {len(files)} files / {checksums} SHA-256 digests / {len(errors)} errors')
for label in errors:
    print(label, file=sys.stderr)
sys.exit(int(bool(errors)))
