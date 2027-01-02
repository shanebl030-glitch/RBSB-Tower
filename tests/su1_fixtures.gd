## Fixtures for the SU1 updater tests: per-run TEST keys (never a real key), valid manifests,
## and a ustar builder able to produce every malformed archive T3 needs.
## Created By Shane BlackbuRn
class_name Su1Fixtures
extends RefCounted

const TOP := "RBSB-Tower-0.2.0-test-linux-x86_64"
const RECORD := 10240

static var _keys: Array[CryptoKey] = []
static var _weak: CryptoKey = null


## Test key `i` (RSA-3072, generated once per run, in memory only).
static func key(i: int) -> CryptoKey:
	while _keys.size() <= i:
		_keys.append(Crypto.new().generate_rsa(3072))
	return _keys[i]


static func weak_key() -> CryptoKey:
	if _weak == null:
		_weak = Crypto.new().generate_rsa(2048)
	return _weak


static func pem(k: CryptoKey) -> String:
	return k.save_to_string(true)


static func der(k: CryptoKey) -> PackedByteArray:
	var body := ""
	for line: String in pem(k).split("\n"):
		if not line.begins_with("-----") and line != "":
			body += line
	return Marshalls.base64_to_raw(body)


static func sha256(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return h.finish().hex_encode()


static func key_id(k: CryptoKey) -> String:
	return sha256(der(k))


static func sign_bytes(bytes: PackedByteArray, k: CryptoKey) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return Crypto.new().sign(HashingContext.HASH_SHA256, h.finish(), k)


static func text(s: String) -> PackedByteArray:
	return s.to_utf8_buffer()


## Package files: path, content, mode (sorted by path, as in a real manifest).
static func files() -> Array:
	var pck := PackedByteArray()
	pck.resize(2000)
	for i in pck.size():
		pck[i] = (i * 7) % 251
	var exe := PackedByteArray()
	exe.resize(700)
	for i in exe.size():
		exe[i] = (i * 13 + 5) % 256
	return [
		{"path": "CHANGELOG.md", "data": text("# Changes\nCreated By Shane BlackbuRn\n"), "mode": "0644"},
		{"path": "RBSB-Tower.pck", "data": pck, "mode": "0644"},
		{"path": "RBSB-Tower.x86_64", "data": exe, "mode": "0755"},
		{"path": "play-test-profile.sh", "data": text("#!/bin/sh\necho test\n"), "mode": "0755"},
	]


static func file_entries(fs: Array) -> Array:
	var out := []
	for f: Dictionary in fs:
		out.append({"bytes": (f.data as PackedByteArray).size(), "mode": f.mode, "path": f.path,
				"sha256": sha256(f.data)})
	return out


static func ustar_size(fs: Array) -> int:
	var n := 512
	for f: Dictionary in fs:
		n += 512 + ceili((f.data as PackedByteArray).size() / 512.0) * 512
	n += 1024
	return ceili(n / float(RECORD)) * RECORD


## A valid manifest for `fs` and the given archive bytes, signed by `k`'s id.
static func manifest(fs: Array, k: CryptoKey, sequence: int = 5, archive := PackedByteArray([1, 2, 3])) -> Dictionary:
	var payload := 0
	for f: Dictionary in fs:
		payload += (f.data as PackedByteArray).size()
	return {
		"archive": {"bytes": archive.size(), "entries": fs.size() + 1, "name": TOP + ".tar.gz",
				"payload_bytes": payload, "sha256": sha256(archive), "tar_bytes": ustar_size(fs)},
		"build_commit": "0123456789abcdef0123456789abcdef01234567",
		"channel": "beta",
		"engine": "4.7.2-stable",
		"files": file_entries(fs),
		"key_id": key_id(k),
		"manifest_version": 1,
		"notes": "RBSB-Tower test build.\nCreated By Shane BlackbuRn",
		"platform": "linux-x86_64",
		"product": "RBSB-Tower",
		"saves": {"check_save_mode": false, "reads": {"7": [], "8": [], "9": []}, "writes": [9]},
		"sequence": sequence,
		"top_dir": TOP,
		"version": "0.2.0-beta.%d" % sequence,
	}


static func canonical(m: Variant) -> PackedByteArray:
	var r := CanonicalJson.encode(m)
	return (r.value as String).to_utf8_buffer() if r.ok else PackedByteArray()


## A rotation statement from `old` to `new`, proven by `prover` (normally `new`).
static func rotation(old: CryptoKey, new: CryptoKey, valid_from: int, prover: CryptoKey, status := "retired") -> Dictionary:
	var statement := {"new_key_id": key_id(new), "old_key_id": key_id(old), "product": "RBSB-Tower",
			"valid_from_sequence": valid_from}
	return {"new_key": Marshalls.raw_to_base64(der(new)), "new_key_id": key_id(new), "old_key_status": status,
			"proof": Marshalls.raw_to_base64(sign_bytes(canonical(statement), prover)), "valid_from_sequence": valid_from}


# --- ustar builder ------------------------------------------------------------------------

static func _octal(v: int, width: int) -> PackedByteArray:
	var s := ("%0" + str(width - 1) + "o") % v
	var b := s.to_ascii_buffer()
	b.append(0)
	return b


static func _put(block: PackedByteArray, at: int, data: PackedByteArray) -> void:
	for i in data.size():
		block[at + i] = data[i]


## One 512-byte ustar header. opts: magic, version, linkname, prefix, checksum_delta, raw_name.
static func header(name: String, type: String, size: int, opts := {}) -> PackedByteArray:
	var h := PackedByteArray()
	h.resize(512)
	var nb: PackedByteArray = opts.get("raw_name", name.to_ascii_buffer())
	_put(h, 0, nb)
	_put(h, 100, _octal(493 if type == "5" else 420, 8))
	_put(h, 108, _octal(0, 8))
	_put(h, 116, _octal(0, 8))
	_put(h, 124, _octal(size, 12))
	_put(h, 136, _octal(1766600000, 12))
	h[156] = type.to_ascii_buffer()[0] if type != "" else 0
	_put(h, 157, (opts.get("linkname", "") as String).to_ascii_buffer())
	_put(h, 257, opts.get("magic", PackedByteArray([0x75, 0x73, 0x74, 0x61, 0x72, 0])))
	_put(h, 263, opts.get("version", "00".to_ascii_buffer()))
	_put(h, 265, "root".to_ascii_buffer())
	_put(h, 297, "root".to_ascii_buffer())
	_put(h, 345, (opts.get("prefix", "") as String).to_ascii_buffer())
	for i in 8:
		h[148 + i] = 0x20
	var sum := 0
	for b in h:
		sum += b
	sum += int(opts.get("checksum_delta", 0))
	var cs := ("%06o" % sum).to_ascii_buffer()
	cs.append(0)
	cs.append(0x20)
	_put(h, 148, cs)
	return h


## Entries: {name, type ("0" default), data, size (override), pad (padding byte), opts}.
## extra: {end_blocks (2), after_end (bytes after the end blocks), pad_record (true)}.
static func ustar(entries: Array, extra := {}) -> PackedByteArray:
	var out := PackedByteArray()
	for e: Dictionary in entries:
		var data: PackedByteArray = e.get("data", PackedByteArray())
		var type: String = e.get("type", "0")
		out.append_array(header(e.name, type, int(e.get("size", data.size())), e.get("opts", {})))
		out.append_array(data)
		var rem := data.size() % 512
		if rem != 0:
			var pad := PackedByteArray()
			pad.resize(512 - rem)
			pad.fill(int(e.get("pad", 0)))
			out.append_array(pad)
	var end := PackedByteArray()
	end.resize(512 * int(extra.get("end_blocks", 2)))
	out.append_array(end)
	out.append_array(extra.get("after_end", PackedByteArray()))
	if extra.get("pad_record", true) and out.size() % RECORD != 0:
		var fill := PackedByteArray()
		fill.resize(RECORD - out.size() % RECORD)
		out.append_array(fill)
	return out


## The entries of a correct archive for `fs`.
static func good_entries(fs: Array, top := TOP) -> Array:
	var es: Array = [{"name": top + "/", "type": "5"}]
	for f: Dictionary in fs:
		es.append({"name": top + "/" + f.path, "data": f.data})
	return es


static func gz(tar: PackedByteArray) -> PackedByteArray:
	return tar.compress(FileAccess.COMPRESSION_GZIP)
