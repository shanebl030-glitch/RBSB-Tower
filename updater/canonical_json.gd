## Canonical JSON for update manifests and the trust file (SAFE-UPDATES-DESIGN §5.2).
##
## The canonical form is the only accepted spelling:
## - printable ASCII only (0x20–0x7E); this replaces the design's NFC rule, since an ASCII-only
##   text has a single normal form;
## - object keys sorted, no whitespace;
## - integers only, |n| ≤ 2^53 − 1, no fractions, exponents or negative zero;
## - in strings, only `\"`, `\\` and `\n` escapes. No other control characters, no `\u`
##   escapes, no escaped slash.
##
## parse_strict() parses with Godot's JSON parser, re-encodes, and requires byte equality. That
## refuses duplicate keys, trailing commas, other number spellings and whitespace, even where
## Godot's parser is lenient.
## Created By Shane BlackbuRn
class_name CanonicalJson
extends RefCounted

const MAX_SAFE_INT := 9007199254740991


static func encode(value: Variant) -> UpdaterResult:
	var parts := PackedStringArray()
	var err := _enc(value, parts, 0)
	if err != "":
		return UpdaterResult.failure("not_encodable", err)
	return UpdaterResult.success("".join(parts))


## Parses `bytes` and accepts it only if it is exactly the canonical form. Integral numbers come
## back as int.
static func parse_strict(bytes: PackedByteArray, max_bytes: int) -> UpdaterResult:
	if bytes.size() > max_bytes:
		return UpdaterResult.failure("too_large", "The file is larger than %d bytes." % max_bytes)
	for b in bytes:
		if b < 0x20 or b > 0x7e:
			return UpdaterResult.failure("not_ascii", "The file contains a character outside printable ASCII.")
	var text := bytes.get_string_from_ascii()
	var json := JSON.new()
	if json.parse(text) != OK:
		return UpdaterResult.failure("not_json", "The file is not valid JSON (line %d: %s)." % [json.get_error_line(), json.get_error_message()])
	var again := encode(json.data)
	if not again.ok:
		return UpdaterResult.failure("not_canonical", "The file is not in canonical form: %s" % again.error)
	if again.value != text:
		return UpdaterResult.failure("not_canonical",
				"The file is not in canonical form (key order, spacing, number or escape spelling, or a duplicate key).")
	return UpdaterResult.success(normalize(json.data))


## Converts integral floats (as Godot's parser returns every number) to int, recursively. A
## fractional or unsafe number stays a float, so the schema refuses it.
static func normalize(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			var f: float = v
			if not is_nan(f) and not is_inf(f) and f == floorf(f) and absf(f) <= MAX_SAFE_INT:
				return int(f)
			return f
		TYPE_DICTIONARY:
			var d := {}
			for k: Variant in v:
				d[k] = normalize(v[k])
			return d
		TYPE_ARRAY:
			var a := []
			for e: Variant in v:
				a.append(normalize(e))
			return a
	return v


static func _enc(v: Variant, out: PackedStringArray, depth: int) -> String:
	if depth > 16:
		return "nested too deeply"
	match typeof(v):
		TYPE_DICTIONARY:
			var keys: Array = (v as Dictionary).keys()
			for k: Variant in keys:
				if typeof(k) != TYPE_STRING:
					return "an object key is not a string"
			keys.sort()
			out.append("{")
			for i in keys.size():
				if i > 0:
					out.append(",")
				var e := _string(keys[i], out)
				if e != "":
					return e
				out.append(":")
				e = _enc(v[keys[i]], out, depth + 1)
				if e != "":
					return e
			out.append("}")
		TYPE_ARRAY:
			out.append("[")
			for i in (v as Array).size():
				if i > 0:
					out.append(",")
				var e := _enc(v[i], out, depth + 1)
				if e != "":
					return e
			out.append("]")
		TYPE_STRING:
			return _string(v, out)
		TYPE_BOOL:
			out.append("true" if v else "false")
		TYPE_INT:
			if absi(v) > MAX_SAFE_INT:
				return "an integer is outside ±(2^53 − 1)"
			out.append(str(v))
		TYPE_FLOAT:
			var f: float = v
			if is_nan(f) or is_inf(f) or f != floorf(f) or absf(f) > MAX_SAFE_INT:
				return "a number is not a safe integer"
			out.append(str(int(f)))
		_:
			return "a value of type %s has no canonical form" % type_string(typeof(v))
	return ""


static func _string(s: String, out: PackedStringArray) -> String:
	var parts := PackedStringArray(["\""])
	for i in s.length():
		var c := s.unicode_at(i)
		if c == 0x22:
			parts.append("\\\"")
		elif c == 0x5c:
			parts.append("\\\\")
		elif c == 0x0a:
			parts.append("\\n")
		elif c < 0x20 or c > 0x7e:
			return "a string contains a character outside printable ASCII"
		else:
			parts.append(String.chr(c))
	parts.append("\"")
	out.append("".join(parts))
	return ""
