## Strict integer conversion for values parsed from JSON.
##
## Godot's JSON parser returns every number as a float. This helper accepts only finite,
## integral values inside the exactly representable range (|n| <= 2^53) and rejects
## booleans, strings, fractions, NaN and infinity.
class_name JsonInt
extends RefCounted

const MAX_SAFE := 9007199254740992 # 2^53

var ok: bool = false
var value: int = 0


static func to_int(v: Variant) -> JsonInt:
	var r := JsonInt.new()
	match typeof(v):
		TYPE_INT:
			var i: int = v
			if absi(i) <= MAX_SAFE:
				r.ok = true
				r.value = i
		TYPE_FLOAT:
			var f: float = v
			if is_finite(f) and absf(f) <= float(MAX_SAFE) and f == floorf(f):
				r.ok = true
				r.value = int(f)
	return r
