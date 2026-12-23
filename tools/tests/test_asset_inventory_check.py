#!/usr/bin/env python3
"""Self-test for tools/asset_inventory_check.py (review 7980106966): paths with spaces and odd
characters, media found by content when misnamed, video/3D/archive formats, duplicate records,
structured provenance and approval, licence policy, release mode and the package comparison.
Created By Shane BlackbuRn"""
import hashlib, json, os, subprocess, sys, tempfile
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.dont_write_bytecode = True
import asset_inventory_check as aic  # noqa: E402

PNG = b"\x89PNG\r\n\x1a\n" + b"\0" * 32
FAILS = []


def expect(cond, what):
    print(("ok   " if cond else "FAIL ") + what)
    if not cond:
        FAILS.append(what)


def rec(path, data, **over):
    r = {"path": path, "sha256": hashlib.sha256(data).hexdigest(), "kind": "test", "in_game_package": False,
         "provenance": {"origin": "project-original", "author": "t", "source": "t", "licence": "project-owned", "edits": "none"},
         "approval": {"rights": {"status": "cleared", "by": "t", "ref": "t"},
                      "owner_review": {"status": "accepted", "by": "Shano", "ref": "t"}}}
    r.update(over)
    return r


def repo(files):
    d = tempfile.mkdtemp(prefix="aic_")
    subprocess.run(["git", "init", "-q", d], check=True)
    for rel, data in files.items():
        full = os.path.join(d, rel)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        open(full, "wb").write(data)
    subprocess.run(["git", "-C", d, "add", "-A"], check=True)
    return d


def has(problems, needle):
    return any(needle in p for p in problems)


files = {
    "art/my sprite sheet.png": PNG,
    "art/tab\there é.png": PNG + b"x",
    "video/intro clip.mp4": b"\0\0\0\x18ftypisom" + b"\0" * 16,
    "models/car.glb": b"glTF\x02\0\0\0" + b"\0" * 8,
    "packs/sounds.zip": b"PK\x03\x04" + b"\0" * 20,
    "notes/readme.txt": b"plain text, not media\n",
    "misnamed/data.bin": b"OggS" + b"\0" * 20,
}
root = repo(files)
complete = [rec(p, d) for p, d in files.items() if p != "notes/readme.txt"]

probs, n = aic.check(root, {"schema": 2, "assets": complete})
expect(probs == [] and n == 6, "complete inventory passes; six media files found (%d): %s" % (n, probs))

probs, _ = aic.check(root, {"schema": 2, "assets": complete[1:]})
expect(has(probs, "not in inventory: art/my sprite sheet.png"), "path with spaces is found when unlisted")
probs, _ = aic.check(root, {"schema": 2, "assets": [r for r in complete if r["path"] != "misnamed/data.bin"]})
expect(has(probs, "not in inventory: misnamed/data.bin"), "misnamed Ogg is found by its content")
for p in ("video/intro clip.mp4", "models/car.glb", "packs/sounds.zip", "art/tab\there é.png"):
    probs, _ = aic.check(root, {"schema": 2, "assets": [r for r in complete if r["path"] != p]})
    expect(has(probs, "not in inventory: " + p), "unlisted %r is caught" % p)

probs, _ = aic.check(root, {"schema": 2, "assets": complete + [complete[0]]})
expect(has(probs, "duplicate record: art/my sprite sheet.png"), "duplicate record is rejected")

bad = json.loads(json.dumps(complete)); bad[0]["sha256"] = "0" * 64
probs, _ = aic.check(root, {"schema": 2, "assets": bad})
expect(has(probs, "checksum changed"), "changed checksum is caught")

bad = json.loads(json.dumps(complete)); del bad[0]["provenance"]["author"]
probs, _ = aic.check(root, {"schema": 2, "assets": bad})
expect(has(probs, "provenance.author missing"), "missing provenance field is caught")

bad = json.loads(json.dumps(complete)); bad[0]["approval"]["owner_review"] = {"status": "accepted"}
probs, _ = aic.check(root, {"schema": 2, "assets": bad})
expect(has(probs, "owner_review needs by and ref"), "a decision without who and where is caught")

bad = json.loads(json.dumps(complete)); bad[0]["approval"]["rights"] = "yes"
probs, _ = aic.check(root, {"schema": 2, "assets": bad})
expect(has(probs, "approval.rights.status"), "unstructured approval is caught")

tp = {"origin": "third-party", "author": "a", "source": "s", "licence": "l", "edits": "none",
      "source_url": "https://example.invalid/x", "original_title": "x", "licence_url": "u", "retrieved": "2026-12-23"}
for lid, needle in (("CC-BY-NC-4.0", "not allowed"), ("CC-BY-ND-4.0", "not allowed"), ("unknown", "not allowed"),
                    ("CC-BY-4.0", "separate approval"), ("GPL-3.0", "outside the approved policy")):
    bad = json.loads(json.dumps(complete)); bad[0]["provenance"] = dict(tp, licence_id=lid)
    probs, _ = aic.check(root, {"schema": 2, "assets": bad})
    expect(has(probs, needle), "licence %s: %s" % (lid, needle))
ok = json.loads(json.dumps(complete)); ok[0]["provenance"] = dict(tp, licence_id="CC0-1.0")
probs, _ = aic.check(root, {"schema": 2, "assets": ok})
expect(probs == [], "a complete CC0 record passes: %s" % probs)
bad = json.loads(json.dumps(complete)); bad[0]["provenance"] = dict(tp, licence_id="CC0-1.0"); del bad[0]["provenance"]["source_url"]
probs, _ = aic.check(root, {"schema": 2, "assets": bad})
expect(has(probs, "source_url missing"), "third-party record without its source URL is caught")

ship = json.loads(json.dumps(complete)); ship[0]["in_game_package"] = True
ship[0]["approval"]["owner_review"] = {"status": "pending"}
probs, _ = aic.check(root, {"schema": 2, "assets": ship})
expect(probs == [], "pending review is allowed during development")
probs, _ = aic.check(root, {"schema": 2, "assets": ship}, release=True)
expect(has(probs, "ships in the game but"), "release mode refuses an unapproved shipped asset")

pkg = tempfile.mkdtemp(prefix="aic_pkg_")
ship[0]["approval"]["owner_review"] = {"status": "accepted", "by": "Shano", "ref": "t"}
probs, _ = aic.check(root, {"schema": 2, "assets": ship}, package_dir=pkg)
expect(has(probs, "listed in-game asset missing"), "package check: missing shipped asset")
open(os.path.join(pkg, "icon.png"), "wb").write(PNG)
open(os.path.join(pkg, "stray.ogg"), "wb").write(b"OggS" + b"\1" * 20)
open(os.path.join(pkg, "renamed"), "wb").write(PNG + b"x")
probs, _ = aic.check(root, {"schema": 2, "assets": ship}, package_dir=pkg)
expect(not has(probs, "missing: art/my sprite sheet.png"), "package check: shipped asset found by checksum")
expect(has(probs, "unlisted media stray.ogg"), "package check: unlisted media")
expect(has(probs, "recorded as not shipping"), "package check: listed but not-shipping file in the package")

# Godot packs: checked through the engine's listing of their contents (PCK-CONTENTS.txt).
pk = tempfile.mkdtemp(prefix="aic_pck_")
open(os.path.join(pk, "icon.png"), "wb").write(PNG)
pck = os.path.join(pk, "Game.pck")
open(pck, "wb").write(b"GDPC" + b"\0" * 60)
probs, _ = aic.check(root, {"schema": 2, "assets": ship}, package_dir=pk)
expect(has(probs, "no PCK-CONTENTS.txt listing"), "pack check: a pack without a listing is not passed unchecked")
def listing(lines, digest=None):
    with open(os.path.join(pk, "PCK-CONTENTS.txt"), "w") as f:
        f.write("# Files inside Game.pck\n# sha256 %s\n" % (digest or aic.sha256(pck)))
        f.write("".join(l + "\t1\n" for l in lines))
listing(["src/a.gdc"], digest="0" * 64)
probs, _ = aic.check(root, {"schema": 2, "assets": ship}, package_dir=pk)
expect(has(probs, "sha256 mismatch"), "pack check: a listing of another pack is refused")
shipped = ship[0]["path"]
base = os.path.basename(shipped)
listing(["src/a.gdc", shipped, ".godot/imported/%s-0123abcd.ctex" % base, ".godot/exported/1/export-x-main.scn"])
probs, _ = aic.check(root, {"schema": 2, "assets": ship}, package_dir=pk)
expect(not has(probs, "Game.pck"), "pack check: listed asset, its import and an exported scene pass: %s" % probs)
listing(["src/a.gdc", "audio/hidden.ogg", ".godot/imported/other.png-99.ctex"])
probs, _ = aic.check(root, {"schema": 2, "assets": ship}, package_dir=pk)
expect(has(probs, "contains unlisted media audio/hidden.ogg"), "pack check: unlisted audio inside a pack is caught")
expect(has(probs, "import of unlisted media other.png"), "pack check: an import of an unlisted source is caught")

probs, _ = aic.check(root, {"schema": 1, "assets": complete})
expect(has(probs, "schema must be 2"), "old schema is refused")

print("asset inventory self-test: %d problems" % len(FAILS))
sys.exit(1 if FAILS else 0)
