## RSA-3072 public keys for update signing: parsing, fingerprints and signature checks
## (SAFE-UPDATES-DESIGN §5.3). Uses Godot's Crypto (mbedTLS, bundled with the engine), which is
## cross-checked against OpenSSL by tools/su1/primitives_check.sh.
## Created By Shane BlackbuRn
class_name RsaKey
extends RefCounted

const SIGNATURE_BYTES := 384
## The DER SubjectPublicKeyInfo of an RSA-3072 key with exponent 65537 is exactly 422 bytes and
## starts with this header (sequence, rsaEncryption OID, NULL, bit string, 3073-bit modulus).
const SPKI_3072_HEAD := "308201a2300d06092a864886f70d01010105000382018f003082018a0282018100"
const SPKI_E65537_TAIL := "0203010001"

var der := PackedByteArray()
var key_id := ""
var key: CryptoKey = null


## Parses a PEM public key; refuses anything but RSA-3072 with exponent 65537.
static func from_pem(pem: String) -> UpdaterResult:
	var text := pem.strip_edges()
	if not text.begins_with("-----BEGIN PUBLIC KEY-----") or not text.ends_with("-----END PUBLIC KEY-----") or text.length() > 4096:
		return UpdaterResult.failure("bad_key", "That is not a PEM public key.")
	var body := ""
	for line: String in text.split("\n"):
		line = line.strip_edges()
		if not line.begins_with("-----"):
			body += line
	if not RegEx.create_from_string("^[A-Za-z0-9+/=]+$").search(body):
		return UpdaterResult.failure("bad_key", "That is not a PEM public key.")
	return from_der(Marshalls.base64_to_raw(body))


static func from_der(p_der: PackedByteArray) -> UpdaterResult:
	var hex := p_der.hex_encode()
	if p_der.size() != 422 or not hex.begins_with(SPKI_3072_HEAD) or not hex.ends_with(SPKI_E65537_TAIL):
		return UpdaterResult.failure("weak_key", "Update keys must be RSA-3072 with exponent 65537.")
	var k := CryptoKey.new()
	if k.load_from_string(pem_of(p_der), true) != OK:
		return UpdaterResult.failure("bad_key", "The key could not be read.")
	var r := RsaKey.new()
	r.der = p_der
	r.key_id = sha256_hex(p_der)
	r.key = k
	return UpdaterResult.success(r)


static func pem_of(p_der: PackedByteArray) -> String:
	var b64 := Marshalls.raw_to_base64(p_der)
	var lines := PackedStringArray(["-----BEGIN PUBLIC KEY-----"])
	for i in range(0, b64.length(), 64):
		lines.append(b64.substr(i, 64))
	lines.append("-----END PUBLIC KEY-----")
	return "\n".join(lines) + "\n"


static func sha256_raw(bytes: PackedByteArray) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty(): # HashingContext.update reports an engine error on empty input
		h.update(bytes)
	return h.finish()


static func sha256_hex(bytes: PackedByteArray) -> String:
	return sha256_raw(bytes).hex_encode()


## True if `signature` is this key's RSA PKCS#1 v1.5 signature of SHA-256(`bytes`).
func verifies(bytes: PackedByteArray, signature: PackedByteArray) -> bool:
	if signature.size() != SIGNATURE_BYTES:
		return false
	return Crypto.new().verify(HashingContext.HASH_SHA256, sha256_raw(bytes), signature, key)
