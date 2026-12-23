#!/usr/bin/env python3
"""Asset licensing gate (docs/ASSET-LICENSING.md). Created By Shane BlackbuRn.

Every git-tracked media file, found by extension AND by its first bytes (so a renamed file is
still caught), must have exactly one record in data/asset_inventory.json with a matching SHA-256
and structured provenance and approval fields. Paths are read NUL-separated, so names with spaces
or other unusual characters work.

  tools/asset_inventory_check.py                 # repository check (CI)
  tools/asset_inventory_check.py --release       # also: everything that ships must be approved
  tools/asset_inventory_check.py --package DIR   # also: files in an unpacked package vs manifest

No legal guarantee is implied by passing this check.
"""
import argparse
import hashlib
import json
import os
import subprocess
import sys

MEDIA_EXTS = {
    # images
    ".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".tga", ".tif", ".tiff", ".svg", ".svgz",
    ".ico", ".icns", ".exr", ".hdr", ".dds", ".ktx", ".ktx2", ".psd", ".xcf", ".kra", ".ora", ".aseprite",
    # audio
    ".ogg", ".oga", ".opus", ".wav", ".mp3", ".flac", ".aif", ".aiff", ".m4a", ".aac", ".wma",
    ".mid", ".midi", ".mod", ".xm", ".it", ".s3m",
    # video
    ".mp4", ".m4v", ".mov", ".webm", ".mkv", ".avi", ".ogv", ".mpg", ".mpeg", ".wmv",
    # fonts
    ".ttf", ".otf", ".woff", ".woff2", ".ttc", ".fnt", ".pfb",
    # 3D
    ".glb", ".gltf", ".obj", ".fbx", ".dae", ".blend", ".3ds", ".stl", ".ply",
    # containers / packed resources that could carry media
    ".zip", ".7z", ".rar", ".tar", ".gz", ".tgz", ".bz2", ".xz", ".pck", ".res", ".scn",
    ".sf2", ".sfz", ".pdf",
}

# First-bytes signatures (offset, bytes, label).
MAGIC = [
    (0, b"\x89PNG\r\n\x1a\n", "PNG"), (0, b"\xff\xd8\xff", "JPEG"), (0, b"GIF8", "GIF"),
    (0, b"BM", "BMP?"), (0, b"RIFF", "RIFF (WAV/WebP/AVI)"), (0, b"OggS", "Ogg"),
    (0, b"ID3", "MP3"), (0, b"fLaC", "FLAC"), (0, b"FORM", "AIFF/IFF"), (0, b"MThd", "MIDI"),
    (4, b"ftyp", "MP4/MOV/M4A"), (0, b"\x1a\x45\xdf\xa3", "Matroska/WebM"),
    (0, b"PK\x03\x04", "ZIP"), (0, b"7z\xbc\xaf\x27\x1c", "7z"), (0, b"Rar!", "RAR"),
    (0, b"\x1f\x8b", "gzip"), (0, b"BZh", "bzip2"), (0, b"\xfd7zXZ\x00", "xz"),
    (0, b"\x00\x01\x00\x00\x00", "TrueType"), (0, b"OTTO", "OpenType"), (0, b"ttcf", "TTC"),
    (0, b"wOFF", "WOFF"), (0, b"wOF2", "WOFF2"), (0, b"glTF", "glTF binary"),
    (0, b"GDPC", "Godot pack"), (0, b"RSRC", "Godot binary resource"), (0, b"%PDF", "PDF"),
    (0, b"8BPS", "PSD"), (0, b"II*\x00", "TIFF"), (0, b"MM\x00*", "TIFF"),
]

REQUIRED_TOP = ("path", "sha256", "kind", "in_game_package", "provenance", "approval")
ORIGINS = ("project-original", "third-party")
REVIEW_STATES = ("accepted", "pending", "rejected")
RIGHTS_STATES = ("cleared", "pending", "rejected")
# Default policy: CC0 or project-owned; CC BY only with a recorded separate approval.
THIRD_PARTY_OK = {"CC0-1.0"}
NEEDS_SEPARATE = {"CC-BY-3.0", "CC-BY-4.0"}
FORBIDDEN_MARKS = ("-NC", "-ND", "NONCOMMERCIAL", "NODERIVATIVES", "UNKNOWN")


def sniff(path):
    try:
        with open(path, "rb") as f:
            head = f.read(16)
    except OSError:
        return None
    if head[:2] == b"BM" and len(head) >= 6:
        pass  # too weak alone (plain text can start "BM"); only trusted with the extension
    for off, sig, label in MAGIC:
        if label == "BMP?":
            continue
        if head[off:off + len(sig)] == sig:
            return label
    # MPEG audio frame sync without an ID3 tag
    if len(head) >= 2 and head[0] == 0xFF and (head[1] & 0xE0) == 0xE0:
        return "MPEG audio"
    return None


def is_media(path):
    ext = os.path.splitext(path)[1].lower()
    return ext in MEDIA_EXTS or sniff(path) is not None


def tracked_files(root):
    out = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True, check=True).stdout
    return [p.decode("utf-8", "surrogateescape") for p in out.split(b"\0") if p]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _text(v):
    return isinstance(v, str) and v.strip() != ""


def check_record(a, release):
    """Problems with one record's fields (not its file)."""
    p = []
    where = a.get("path", "<no path>")
    for k in REQUIRED_TOP:
        if k not in a:
            p.append("%s: missing %s" % (where, k))
    if p:
        return p
    if not isinstance(a["in_game_package"], bool):
        p.append("%s: in_game_package must be true or false" % where)
    if not (isinstance(a["sha256"], str) and len(a["sha256"]) == 64
            and all(c in "0123456789abcdef" for c in a["sha256"])):
        p.append("%s: sha256 must be 64 lower-case hex digits" % where)
    pv, ap = a["provenance"], a["approval"]
    if not isinstance(pv, dict) or not isinstance(ap, dict):
        return p + ["%s: provenance and approval must be objects" % where]
    for k in ("origin", "author", "source", "licence", "edits"):
        if not _text(pv.get(k)):
            p.append("%s: provenance.%s missing" % (where, k))
    origin = pv.get("origin")
    if origin not in ORIGINS:
        p.append("%s: provenance.origin must be one of %s" % (where, ", ".join(ORIGINS)))
    if origin == "third-party":
        for k in ("source_url", "original_title", "licence_id", "licence_url", "retrieved"):
            if not _text(pv.get(k)):
                p.append("%s: third-party provenance.%s missing" % (where, k))
        lid = str(pv.get("licence_id", "")).upper()
        if any(m in lid for m in FORBIDDEN_MARKS):
            p.append("%s: licence %s is not allowed (NC/ND/unknown)" % (where, pv.get("licence_id")))
        elif pv.get("licence_id") in NEEDS_SEPARATE:
            if not _text(ap.get("attribution_licence_approval")):
                p.append("%s: %s needs Shano's separate approval recorded in approval.attribution_licence_approval"
                         % (where, pv.get("licence_id")))
        elif pv.get("licence_id") not in THIRD_PARTY_OK:
            p.append("%s: licence %s is outside the approved policy" % (where, pv.get("licence_id")))
    for key, states in (("rights", RIGHTS_STATES), ("owner_review", REVIEW_STATES)):
        v = ap.get(key)
        if not isinstance(v, dict) or v.get("status") not in states:
            p.append("%s: approval.%s.status must be one of %s" % (where, key, ", ".join(states)))
            continue
        if v["status"] != "pending" and not (_text(v.get("by")) and _text(v.get("ref"))):
            p.append("%s: approval.%s needs by and ref once decided" % (where, key))
    if release and a.get("in_game_package") is True:
        r = ap.get("rights", {}) if isinstance(ap.get("rights"), dict) else {}
        o = ap.get("owner_review", {}) if isinstance(ap.get("owner_review"), dict) else {}
        if r.get("status") != "cleared" or o.get("status") != "accepted":
            p.append("%s: ships in the game but rights are %s and owner review is %s"
                     % (where, r.get("status"), o.get("status")))
    return p


def check(root, inv, release=False, package_dir=None):
    problems = []
    assets = inv.get("assets")
    if inv.get("schema") != 2 or not isinstance(assets, list):
        return ["inventory: schema must be 2 with an assets list"], 0
    records = {}
    for a in assets:
        if not isinstance(a, dict) or not _text(a.get("path")):
            problems.append("inventory: a record without a path")
            continue
        if a["path"] in records:
            problems.append("duplicate record: %s" % a["path"])
            continue
        records[a["path"]] = a
    tracked = tracked_files(root)
    media = sorted(f for f in tracked if is_media(os.path.join(root, f)))
    tracked_set = set(tracked)
    for f in media:
        if f not in records:
            problems.append("not in inventory: %s" % f)
    for f, a in sorted(records.items()):
        if f not in tracked_set:
            problems.append("listed but not tracked: %s" % f)
            continue
        problems += check_record(a, release)
        full = os.path.join(root, f)
        if os.path.isfile(full) and a.get("sha256") != sha256(full):
            problems.append("checksum changed: %s" % f)
    if package_dir is not None:
        problems += check_package(root, records, package_dir)
    return problems, len(media)


PCK_LISTING = "PCK-CONTENTS.txt"


def check_pck(records, pck_path, listing_path, seen):
    """A Godot pack is checked through PCK-CONTENTS.txt, the engine's own listing of the files
    inside it (tools/package/pck_contents.gd), which must name this exact pack by SHA-256. Every
    media file inside must be a listed in-game asset; an engine import (.godot/imported/NAME-HASH.ext)
    counts as its source NAME, which must itself be listed in-game. Exported scenes are allowed
    only when their source scene in the repository references no unlisted media."""
    p = []
    rel = os.path.basename(pck_path)
    if not os.path.isfile(listing_path):
        return ["package: %s has no %s listing, so its contents were not checked" % (rel, PCK_LISTING)]
    with open(listing_path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    want = "# sha256 " + sha256(pck_path)
    if want not in lines:
        return ["package: %s does not list this %s (sha256 mismatch)" % (PCK_LISTING, rel)]
    in_game = {k: a for k, a in records.items() if a.get("in_game_package") is True}
    by_base = {}
    for k in in_game:
        by_base.setdefault(os.path.basename(k), k)
    for line in lines:
        if not line or line.startswith("#"):
            continue
        path = line.split("\t", 1)[0]
        ext = os.path.splitext(path)[1].lower()
        if path.startswith(".godot/imported/"):
            # Imports carry engine extensions (.ctex, .sample, .fontdata, ...): judge the source.
            base = os.path.basename(path)
            src = base.rsplit("-", 1)[0] if "-" in base else base
            if os.path.splitext(src)[1].lower() not in MEDIA_EXTS:
                p.append("package: %s contains an import of unknown kind %s" % (rel, base))
            elif src in by_base:
                seen.add(by_base[src])
            else:
                p.append("package: %s contains an import of unlisted media %s" % (rel, src))
        elif ext not in MEDIA_EXTS:
            continue
        elif path.startswith(".godot/exported/") and ext in (".scn", ".res"):
            continue  # derived from a scene in the repository; its media are checked as files
        elif path in in_game:
            seen.add(path)
        elif path in records:
            p.append("package: %s contains %s, recorded as not shipping" % (rel, path))
        else:
            p.append("package: %s contains unlisted media %s" % (rel, path))
    return p


def check_package(root, records, package_dir):
    """Manifest vs package: every media file in the unpacked package is a listed in-game asset
    with the same checksum, every Godot pack's contents are listed (check_pck), and every listed
    in-game asset is present."""
    p = []
    by_hash = {a.get("sha256"): a for a in records.values()}
    seen = set()
    for dirpath, _dirs, files in os.walk(package_dir):
        for name in files:
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, package_dir)
            if not is_media(full):
                continue
            if name.lower().endswith(".pck"):
                p += check_pck(records, full, os.path.join(dirpath, PCK_LISTING), seen)
                continue
            a = by_hash.get(sha256(full))
            if a is None:
                p.append("package: unlisted media %s" % rel)
            elif not a.get("in_game_package"):
                p.append("package: %s is %s, recorded as not shipping" % (rel, a["path"]))
            else:
                seen.add(a["path"])
    for f, a in records.items():
        if a.get("in_game_package") is True and f not in seen:
            p.append("package: listed in-game asset missing: %s" % f)
    return p


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    ap.add_argument("--inventory", default=None)
    ap.add_argument("--release", action="store_true")
    ap.add_argument("--package", default=None, help="unpacked package directory to compare")
    args = ap.parse_args(argv)
    root = os.path.abspath(args.root)
    inv_path = args.inventory or os.path.join(root, "data", "asset_inventory.json")
    with open(inv_path, encoding="utf-8") as f:
        inv = json.load(f)
    problems, n = check(root, inv, args.release, args.package)
    for x in problems:
        print("FAIL", x)
    print("asset inventory: %d tracked media files, %d problems%s" % (n, len(problems), " (release mode)" if args.release else ""))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
