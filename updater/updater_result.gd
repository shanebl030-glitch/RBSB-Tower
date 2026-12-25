## Result of an updater check or step (SAFE-UPDATES-DESIGN, SU1). `code` is a stable short word
## for tests and logs; `error` is the plain-English reason shown to the player.
## Created By Shane BlackbuRn
class_name UpdaterResult
extends RefCounted

var ok := false
var code := ""
var error := ""
## Whatever the step produced (a parsed manifest, a staging folder path, ...).
var value: Variant = null
## Extra facts a caller may need (signer key id, manifest digest, reactivation, ...).
var info: Dictionary = {}


static func success(p_value: Variant = null, p_info: Dictionary = {}) -> UpdaterResult:
	var r := UpdaterResult.new()
	r.ok = true
	r.value = p_value
	r.info = p_info
	return r


static func failure(p_code: String, p_error: String) -> UpdaterResult:
	var r := UpdaterResult.new()
	r.code = p_code
	r.error = p_error
	return r
