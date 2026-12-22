#!/usr/bin/env bash
# Asset licensing gate: every tracked media file must appear in data/asset_inventory.json with a
# matching SHA-256 and the required provenance fields, and every listed file must exist.
# Created By Shane BlackbuRn
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import json, hashlib, subprocess, sys
EXTS = ('.png','.jpg','.jpeg','.webp','.svg','.ogg','.wav','.mp3','.flac','.ttf','.otf','.woff','.woff2')
REQUIRED = ("path","sha256","origin","author","source","licence","edits","owner_qa")
inv = json.load(open("data/asset_inventory.json"))
listed = {a["path"]: a for a in inv["assets"]}
tracked = {f for f in subprocess.run(["git","ls-files"],capture_output=True,text=True,check=True).stdout.split() if f.lower().endswith(EXTS)}
fail = []
for f in sorted(tracked - listed.keys()): fail.append("not in inventory: " + f)
for f in sorted(listed.keys() - tracked): fail.append("listed but not tracked: " + f)
for f, a in listed.items():
    miss = [k for k in REQUIRED if not str(a.get(k, "")).strip()]
    if miss: fail.append("%s missing %s" % (f, ", ".join(miss)))
    if f in tracked and hashlib.sha256(open(f,"rb").read()).hexdigest() != a["sha256"]:
        fail.append("checksum changed: " + f)
for f in fail: print("FAIL", f)
print("asset inventory: %d tracked media files, %d problems" % (len(tracked), len(fail)))
sys.exit(1 if fail else 0)
PY
