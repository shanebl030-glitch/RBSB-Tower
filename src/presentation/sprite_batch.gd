## B1: collects sprite quads and builds one textured triangle mesh per atlas tier, so every
## sprite person on screen costs at most one draw call per tier. A per-sprite shade (people
## further back, queue lanes) is carried as a vertex colour that multiplies the texture.
## Created By Shane BlackbuRn
class_name SpriteBatch
extends RefCounted

var _verts: Dictionary[int, PackedVector2Array] = {}
var _uvs: Dictionary[int, PackedVector2Array] = {}
var _cols: Dictionary[int, PackedColorArray] = {}
var _count := 0
## Atlas sizes in pixels per tier (set by add() from the quad's source cells' texture).
var _atlas_size: Dictionary[int, Vector2] = {}


## Adds a quad; `atlas_size` is the tier texture's pixel size (for normalised UVs). When unknown
## (tests), UVs are in pixels.
func add(q: SpritePeople.Quad, shade: float, atlas_size: Vector2 = Vector2.ONE) -> void:
	if not _verts.has(q.tier):
		_verts[q.tier] = PackedVector2Array()
		_uvs[q.tier] = PackedVector2Array()
		_cols[q.tier] = PackedColorArray()
		_atlas_size[q.tier] = atlas_size
	var d := q.dest
	var u0 := q.src.position.x / atlas_size.x
	var u1 := q.src.end.x / atlas_size.x
	if q.flip:
		var t := u0
		u0 = u1
		u1 = t
	var v0 := q.src.position.y / atlas_size.y
	var v1 := q.src.end.y / atlas_size.y
	var a := d.position
	var b := Vector2(d.end.x, d.position.y)
	var c := d.end
	var e := Vector2(d.position.x, d.end.y)
	_verts[q.tier].append_array(PackedVector2Array([a, b, c, a, c, e]))
	_uvs[q.tier].append_array(PackedVector2Array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1)]))
	var col := Color(shade, shade, shade, 1.0)
	for i in 6:
		_cols[q.tier].append(col)
	_count += 1


func count() -> int:
	return _count


func tiers_used() -> Array[int]:
	var t: Array[int] = []
	t.assign(_verts.keys())
	t.sort()
	return t


## The mesh for one tier, or null when no sprite uses it.
func build(tier: int) -> ArrayMesh:
	if not _verts.has(tier) or _verts[tier].is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts[tier]
	arrays[Mesh.ARRAY_TEX_UV] = _uvs[tier]
	arrays[Mesh.ARRAY_COLOR] = _cols[tier]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
