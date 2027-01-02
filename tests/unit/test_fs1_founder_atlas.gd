## FS1: loading Shano's private sprite set. The founder's atlas and the generic one can never be
## swapped: each loader refuses the other's set. Created By Shane BlackbuRn
extends TestCase


func test_founder_and_generic_atlases_cannot_be_mixed_up() -> void:
	var founder_dir := B1Fixtures.write_atlas(8, 3, [48, 96, 192], "founder")
	var generic_dir := B1Fixtures.write_atlas(8, 3)
	check(SpritePeople.load_founder(founder_dir) != null, "his set loads as the founder's")
	check(SpritePeople.load_from(founder_dir) == null, "his set is refused as ordinary people (never in the NPC pool)")
	check(SpritePeople.load_founder(generic_dir) == null, "a generic set is refused as his")
	check(SpritePeople.load_from(generic_dir) != null, "the generic set still loads for ordinary people")


func test_packaged_builds_look_for_his_atlas_beside_the_executable() -> void:
	check_eq(SpritePeople.founder_candidate_dirs("/opt/rbsb"), ["res://private_assets/founder", "/opt/rbsb/founder_atlas"] as Array[String],
			"the project folder first (development), then beside the executable (private package)")
	check_eq(SpritePeople.founder_candidate_dirs(""), ["res://private_assets/founder"] as Array[String], "no executable folder")
	var dir := B1Fixtures.write_atlas(8, 3, [48, 96, 192], "founder")
	check(SpritePeople.load_founder_first(["user://missing_founder_atlas", dir]) != null, "the first folder that loads is used")
	check(SpritePeople.load_founder_first(["user://missing_founder_atlas"]) == null, "none: his Classic figure is used")
