## Street-level scenery around the plot and the optional construction grid.
class_name GroundLayer
extends Node2D

const EXTENT := 5000.0

var plot_width: int = 64
var floors: int = 30
var show_grid: bool = true:
	set(v):
		show_grid = v
		queue_redraw()
var building_mode: bool = false:
	set(v):
		building_mode = v
		queue_redraw()


var _mesh: ArrayMesh


## Static scenery is recorded into one mesh whenever it must be redrawn (rarely), so it costs a
## single draw call per frame instead of hundreds.
func _draw() -> void:
	var rec := ArtMesh.new()
	_paint(rec)
	_mesh = rec.build()
	draw_mesh(_mesh, null)


func _paint(ci: Object) -> void:
	var pw := plot_width * WorldGrid.BAY_W
	# Soil and foundations.
	Paint.vgrad(ci, Rect2(-EXTENT, 0, EXTENT * 2 + pw, 400), Color("5b4c3f"), Color("2f2721"))
	ci.draw_rect(Rect2(-EXTENT, 400, EXTENT * 2 + pw, 4000), Color("2f2721"))
	# Pavement and kerb.
	Paint.vgrad(ci, Rect2(-EXTENT, 0, EXTENT * 2 + pw, 14), Color("b9b4aa"), Color("9d978c"))
	var px := -EXTENT
	while px < EXTENT + pw:
		ci.draw_line(Vector2(px, 0), Vector2(px, 14), Color(0, 0, 0, 0.08), 1.0)
		px += 48.0
	ci.draw_rect(Rect2(-EXTENT, 14, EXTENT * 2 + pw, 4), Color("7c776e"))
	# Road with lane markings.
	Paint.vgrad(ci, Rect2(-EXTENT, 18, EXTENT * 2 + pw, 46), Color("3b3e43"), Color("2f3236"))
	var lx := -EXTENT
	while lx < EXTENT + pw:
		ci.draw_rect(Rect2(lx, 40, 36, 3), Color("d8d2c0"))
		lx += 84.0
	ci.draw_rect(Rect2(-EXTENT, 64, EXTENT * 2 + pw, 6), Color("6d685f"))
	# Plot: surveyed foundation pad.
	ci.draw_rect(Rect2(0, 0, pw, 6), Color("7e848c"))
	ci.draw_line(Vector2(0, 0.5), Vector2(pw, 0.5), Color("c6ccd3"), 1.0)
	for x: float in [0.0, pw]:
		ci.draw_rect(Rect2(x - 3, -14, 6, 20), Color("e2a63b"))
		ci.draw_rect(Rect2(x - 3, -14, 6, 4), Color("2b2f35"))
	# Street trees and lamps outside the plot.
	var rng := Paint.rng_for(42)
	for side in 2:
		for i in 7:
			var x := (-80.0 - i * 150.0) if side == 0 else (pw + 80.0 + i * 150.0)
			_tree(ci, Vector2(x, 2), rng)
			_lamp(ci, Vector2(x + (55.0 if side == 0 else -55.0), 2))
	if building_mode and show_grid:
		_grid(ci, pw)


func _grid(ci: Object, pw: float) -> void:
	var top := -floors * WorldGrid.FLOOR_H
	var col := Color(0.85, 0.93, 1.0, 0.10)
	var strong := Color(0.85, 0.93, 1.0, 0.22)
	for b in plot_width + 1:
		var x := b * WorldGrid.BAY_W
		ci.draw_line(Vector2(x, top), Vector2(x, 0), strong if b % 4 == 0 else col, 1.0)
	for f in floors + 1:
		var y := -f * WorldGrid.FLOOR_H
		ci.draw_line(Vector2(0, y), Vector2(pw, y), strong, 1.0)
	ci.draw_rect(Rect2(0, top, pw, -top), Color(0.95, 0.75, 0.3, 0.5), false, 2.0)


func _tree(ci: Object, base: Vector2, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(70, 110)
	ci.draw_line(base, base + Vector2(0, -h * 0.55), Color("4b3a2b"), 4.0)
	ci.draw_line(base + Vector2(0, -h * 0.4), base + Vector2(10, -h * 0.6), Color("4b3a2b"), 2.0)
	var green := Color("4d7f45").lerp(Color("6d9a4a"), rng.randf())
	Paint.leaf_cluster(ci, base + Vector2(0, -h * 0.62), h * 0.42, green, rng)
	ci.draw_rect(Rect2(base.x - 12, base.y - 2, 24, 4), Color("6a5a48"))


func _lamp(ci: Object, base: Vector2) -> void:
	ci.draw_line(base, base + Vector2(0, -84), Color("2c3137"), 2.5)
	ci.draw_line(base + Vector2(0, -84), base + Vector2(12, -88), Color("2c3137"), 2.0)
	ci.draw_rect(Rect2(base.x + 8, base.y - 90, 12, 4), Color("2c3137"))
	Paint.glow(ci, base + Vector2(14, -84), Vector2(10, 6), Color(1.0, 0.9, 0.65, 0.35), 12)
