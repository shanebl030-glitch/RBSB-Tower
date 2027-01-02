## SU2b-2: the save corpus has what T8 needs, and the in-process loader gives the expected
## verdicts (so the corpus really covers formats 1–9 and every refusal kind).
## Created By Shane BlackbuRn
extends TestCase


func test_the_corpus_covers_every_format_and_refusal() -> void:
	var c := SaveCorpus.build()
	var rules := shipped_rules()
	var formats := {}
	for n: String in c:
		var text: String = c[n].get_string_from_utf8() if c[n] is PackedByteArray else c[n]
		var res := SaveCodec.decode(text, rules)
		if n.begins_with("bad-"):
			check(not res.ok, "%s is refused (%s)" % [n, res.error])
		else:
			check(res.ok, "%s loads: %s" % [n, res.error])
			if res.ok:
				formats[res.schema_version] = n
	check_eq(formats.keys().size(), 9, "formats 1-9 all present: %s" % [formats.keys()])
	var mid := SaveCodec.decode(c["f7-mid-journey"], rules)
	var travelling := 0
	for p: Person in mid.sim.people.values():
		if p.state in [Person.State.WALKING, Person.State.WAITING, Person.State.RIDING]:
			travelling += 1
	check(travelling > 0, "the mid-journey save has people travelling (%d)" % travelling)
