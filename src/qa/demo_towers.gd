## Fixed towers used by QA scenarios, the cross-process save check and screenshots, built
## through the normal TowerState rules (never a decorative mock-up).
class_name DemoTowers
extends RefCounted

## A block around one lift (bays 28-30): offices on the left, homes on the right, a café and
## four lobbies on the ground floor, and stairs to the first floor. With the default 6 upper
## floors (36 office staff, 18 residents) it is affordable from the standard starting capital;
## taller versions need QA staging capital. Returns "" on success or the first refusal.
static func people_tower(build: Callable, floors: int = 6) -> String:
	var plan: Array[Array] = [
		["cafe", 10, 0, 0], ["lobby", 16, 0, 0], ["lobby", 22, 0, 0], ["lift", 28, 0, floors + 1],
		["lobby", 31, 0, 0], ["lobby", 37, 0, 0], ["stairs", 43, 0, 0],
	]
	for f in range(1, floors + 1):
		plan.append(["office", 20, f, 0])
		plan.append(["apartment", 31, f, 0])
	for p: Array in plan:
		var r: ActionResult = build.call(p[0], p[1], p[2], p[3])
		if r == null or not r.is_ok():
			return "%s at bay %d, floor %d: %s" % [p[0], p[1], p[2], r.message if r != null else "no result"]
	return ""


## A small block whose café is in the first basement, reached by a lift spanning B1-3 (bays
## 28-30), with lobbies above the café and offices on floors 1-3. Café visitors ride down to B1
## and must be collected from B1 to leave: the P1 B1-dispatch evidence. Returns "" or a refusal.
static func basement_cafe_tower(build: Callable) -> String:
	var plan: Array[Array] = [
		["lobby", 16, 0, 0], ["lobby", 22, 0, 0], ["lift", 28, -1, 5], ["lobby", 31, 0, 0],
		["cafe", 22, -1, 0],
	]
	for f in range(1, 4):
		plan.append(["office", 20, f, 0])
	for p: Array in plan:
		var r: ActionResult = build.call(p[0], p[1], p[2], p[3])
		if r == null or not r.is_ok():
			return "%s at bay %d, floor %d: %s" % [p[0], p[1], p[2], r.message if r != null else "no result"]
	return ""
