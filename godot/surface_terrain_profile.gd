extends RefCounted

const World = preload("res://world_loader.gd")
const Cache = preload("res://world_cache.gd")
const ROCK := 1
const SAND := 2
const CLIFF := 3

var bounds: AABB
var origin: Vector2
var step: float
var size: Vector2i
var heights := PackedFloat32Array()
var kinds := PackedByteArray()
var sand_edges: Array[SandEdge] = []

class SandEdge:
	var a: Vector3
	var b: Vector3
	var outward: Vector2
	var normal: Vector3

func _init(world: Node3D) -> void:
	bounds = world.get_meta("bounds")
	origin = Vector2(bounds.position.x, bounds.position.z)
	step = maxf(0.8, maxf(bounds.size.x, bounds.size.z) / 420.0)
	size = Vector2i((Vector2(bounds.size.x, bounds.size.z) / step).ceil()) + Vector2i.ONE
	heights.resize(size.x * size.y)
	heights.fill(-INF)
	kinds.resize(heights.size())
	var edges := {}
	for node in world.get_children():
		if not node is MeshInstance3D or not node.has_meta("terrain_texture"): continue
		var texture: String = node.get_meta("terrain_texture")
		if not World.is_natural_ground(texture): continue
		var kind := ROCK
		if texture.begins_with("CLIF"): kind = CLIFF
		elif texture.begins_with("BEA") or texture.begins_with("SAND"): kind = SAND
		var mesh: Mesh = Cache.terrain_source(node)
		var faces := mesh.get_faces()
		for first in range(0, faces.size(), 3):
			var a: Vector3 = node.transform * faces[first]
			var b: Vector3 = node.transform * faces[first + 1]
			var c: Vector3 = node.transform * faces[first + 2]
			_rasterize(a, b, c, kind)
			if kind == SAND:
				var normal := (b - a).cross(c - a).normalized()
				_record_sand_edge(edges, a, b, c, normal)
				_record_sand_edge(edges, b, c, a, normal)
				_record_sand_edge(edges, c, a, b, normal)
	for edge in edges.values():
		if edge != null: sand_edges.append(edge)

func _record_sand_edge(edges: Dictionary, a: Vector3, b: Vector3, inner: Vector3, normal: Vector3) -> void:
	var p := str(Vector3i((a * 100.0).round()))
	var q := str(Vector3i((b * 100.0).round()))
	var key := p + q if p < q else q + p
	if edges.has(key):
		edges[key] = null
		return
	var tangent := Vector2(b.x - a.x, b.z - a.z)
	if tangent.is_zero_approx() or absf(normal.y) < 0.0001: return
	var outward := tangent.orthogonal().normalized()
	if outward.dot(Vector2(inner.x - a.x, inner.z - a.z)) > 0.0: outward = -outward
	var edge := SandEdge.new()
	edge.a = a
	edge.b = b
	edge.outward = outward
	edge.normal = normal
	edges[key] = edge

func sand_edge_at(start: Vector2, outward: Vector2, approximate_radius: float) -> Vector4:
	var closest := INF
	var result := Vector4(INF, INF, INF, INF)
	for edge in sand_edges:
		if outward.dot(edge.outward) <= 0.1: continue
		var a := Vector2(edge.a.x, edge.a.z)
		var edge_span := Vector2(edge.b.x, edge.b.z) - a
		var divisor := outward.cross(edge_span)
		if absf(divisor) < 0.00001: continue
		var offset := a - start
		var radius := offset.cross(edge_span) / divisor
		var t := offset.cross(outward) / divisor
		var gap := absf(radius - approximate_radius)
		if t < -0.0001 or t > 1.0001 or gap >= minf(closest, 6.0): continue
		var gradient := -Vector2(edge.normal.x, edge.normal.z) / edge.normal.y
		if absf(gradient.dot(outward)) > 0.68: continue
		closest = gap
		result = Vector4(radius, lerpf(edge.a.y, edge.b.y, t), gradient.x, gradient.y)
	return result

func _rasterize(a: Vector3, b: Vector3, c: Vector3, kind: int) -> void:
	var start := (Vector2(a.x, a.z) - origin) / step
	var axis := Vector2(b.x - a.x, b.z - a.z) / step
	var other := Vector2(c.x - a.x, c.z - a.z) / step
	var divisor := axis.cross(other)
	if absf(divisor) < 0.0001: return
	var low := Vector2i(start.min(start + axis).min(start + other).ceil()).max(Vector2i.ZERO)
	var high := Vector2i(start.max(start + axis).max(start + other).floor()).min(size - Vector2i.ONE)
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var delta := Vector2(x, z) - start
			var u := delta.cross(other) / divisor
			var v := axis.cross(delta) / divisor
			if minf(u, v) < -0.0001 or u + v > 1.0001: continue
			var height := a.y + (b.y - a.y) * u + (c.y - a.y) * v
			var index := z * size.x + x
			if height <= heights[index]: continue
			heights[index] = height
			kinds[index] = kind

func index_at(point: Vector2) -> int:
	var pixel := Vector2i(((point - origin) / step).round())
	if pixel.x < 0 or pixel.x >= size.x or pixel.y < 0 or pixel.y >= size.y: return -1
	return pixel.y * size.x + pixel.x
