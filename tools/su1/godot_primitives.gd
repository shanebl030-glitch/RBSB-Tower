## SU1 feasibility check, Godot side (SAFE-UPDATES-DESIGN §14.3, James 8074288188 (d)). Test
## tooling: run by primitives_check.sh with a per-run test key; never a real key.
## Prints one "CHECK <name> <value>" line per fact; the shell script judges them.
## Created By Shane BlackbuRn
extends SceneTree

func _init() -> void:
	var d := OS.get_environment("SU1_DIR")
	var c := Crypto.new()
	var pub := CryptoKey.new()
	print("CHECK load_public %d" % pub.load(d + "/test.pub", true))
	var msg := FileAccess.get_file_as_bytes(d + "/vector.txt")
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(msg)
	var dig := h.finish()
	print("CHECK sha256 %s" % dig.hex_encode())
	var osig := FileAccess.get_file_as_bytes(d + "/vector.openssl.sig")
	print("CHECK verify_openssl_sig %s" % c.verify(HashingContext.HASH_SHA256, dig, osig, pub))
	var flipped := osig.duplicate()
	flipped[17] ^= 0x01
	print("CHECK verify_flipped_sig %s" % c.verify(HashingContext.HASH_SHA256, dig, flipped, pub))
	var other := HashingContext.new()
	other.start(HashingContext.HASH_SHA256)
	other.update(msg + PackedByteArray([0x21]))
	print("CHECK verify_other_message %s" % c.verify(HashingContext.HASH_SHA256, other.finish(), osig, pub))
	var priv := CryptoKey.new()
	print("CHECK load_private %d" % priv.load(d + "/test.pem", false))
	var gsig := c.sign(HashingContext.HASH_SHA256, dig, priv)
	var f := FileAccess.open(d + "/vector.godot.sig", FileAccess.WRITE)
	f.store_buffer(gsig)
	f.close()
	var gz := FileAccess.get_file_as_bytes(d + "/bomb.gz")
	print("CHECK gunzip_over_cap_size %d" % gz.decompress_dynamic(65536, FileAccess.COMPRESSION_GZIP).size())
	print("CHECK gunzip_under_cap_size %d" % gz.decompress_dynamic(4_000_000, FileAccess.COMPRESSION_GZIP).size())
	var w := FileAccess.open(d + "/g-write.txt", FileAccess.WRITE)
	w.store_string("new")
	w.flush()
	w.close()
	print("CHECK dir_rename_result %d" % DirAccess.rename_absolute(d + "/g-write.txt", d + "/g-existing.txt"))
	print("CHECK dir_rename_replaced %s" % (FileAccess.get_file_as_string(d + "/g-existing.txt") == "new"))
	quit(0)
