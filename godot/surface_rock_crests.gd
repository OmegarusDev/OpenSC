extends RefCounted

const Ground = preload("res://world_loader.gd")
const Cache = preload("res://world_cache.gd")
const ROWS := [0.0, 0.015, 0.055, 0.17, 0.43, 0.72, 1.0]

class Edge:
	var a: Vector3
	var b: Vector3
	var key_a: Vector3i
	var key_b: Vector3i
	var uv_a: Vector2
	var uv_b: Vector2
	var normal_a: Vector3
	var normal_b: Vector3
	var lean: Vector2
	var approach: Vector3
	var u_gradient: Vector3
	var v_gradient: Vector3
	var texture: String
	var material: Material
	var height := 0.0
	var taper_a := 1.0
	var taper_b := 1.0

class CliffEnd:
	var edge: Edge
	var point: Vector3
	var heading: Vector3
	var key: Vector3i
	var uv: Vector2
	var normal: Vector3
	var at_start: bool

static func build(world: Node3D, parent: StaticBody3D) -> void:
	var level: float = world.get_meta("surface_height")
	var edges := _collect_edges(world, level)
	var by_vertex := {}
	for edge in edges:
		for key in [edge.key_a, edge.key_b]:
			if not by_vertex.has(key): by_vertex[key] = []
			by_vertex[key].append(edge)
	var continued_gaps := _continue_cliff_gaps(edges, by_vertex, level)
	var components := _assign_heights(edges, by_vertex)
	var probes := []
	var tools := {}
	for edge in edges:
		if edge.height <= 0.0: continue
		if not tools.has(edge.material):
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			tool.set_material(edge.material)
			tools[edge.material] = tool
		var join := _build_edge(tools[edge.material], edge, by_vertex)
		if not join.is_empty(): probes.append(join)
	var mesh := ArrayMesh.new()
	for tool: SurfaceTool in tools.values(): tool.commit(mesh)
	if mesh.get_surface_count() > 0:
		var crest := MeshInstance3D.new()
		crest.name = "ContinuedRockFaces"
		crest.mesh = mesh
		parent.add_child(crest)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(mesh.get_faces())
		var collider := CollisionShape3D.new()
		collider.name = "RockFaceCollision"
		collider.shape = shape
		parent.add_child(collider)
	parent.set_meta("rock_joins", probes)
	print("Continued %d rock edges across %d crests, joining %d cliff gaps" % [probes.size(), components, continued_gaps])

static func _continue_cliff_gaps(edges: Array[Edge], by_vertex: Dictionary, level: float) -> int:
	var ends: Array[CliffEnd] = []
	for key: Vector3i in by_vertex:
		if by_vertex[key].size() != 1: continue
		var edge: Edge = by_vertex[key][0]
		if not edge.texture.begins_with("CLIF"): continue
		var at_start := edge.key_a == key
		var point := edge.a if at_start else edge.b
		if absf(point.y - level) > 1.0: continue
		var heading := point - (edge.b if at_start else edge.a)
		if absf(heading.normalized().y) > 0.6: continue
		var end := CliffEnd.new()
		end.edge = edge
		end.point = point
		end.heading = Vector3(heading.x, 0.0, heading.z).normalized()
		end.key = key
		end.uv = edge.uv_a if at_start else edge.uv_b
		end.normal = edge.normal_a if at_start else edge.normal_b
		end.at_start = at_start
		ends.append(end)
	var nearest := {}
	for end in ends:
		var shortest := 14.0
		for other in ends:
			if end.at_start == other.at_start or absf(end.point.y - other.point.y) > 0.7: continue
			if end.edge.approach.dot(other.edge.approach) < 0.6: continue
			var gap := Vector3(other.point.x - end.point.x, 0.0, other.point.z - end.point.z)
			var distance := gap.length()
			if distance < 0.15 or distance >= shortest: continue
			var direction := gap / distance
			if end.heading.dot(direction) < 0.8 or other.heading.dot(-direction) < 0.8: continue
			shortest = distance
			nearest[end] = other
	var joined := 0
	for end in ends:
		if end.at_start or not nearest.has(end): continue
		var other: CliffEnd = nearest[end]
		if nearest.get(other) != end: continue
		_add_cliff_gap(end, other, level, edges, by_vertex)
		joined += 1
	return joined

static func _add_cliff_gap(from: CliffEnd, to: CliffEnd, level: float, edges: Array[Edge], by_vertex: Dictionary) -> void:
	var distance := from.point.distance_to(to.point)
	var handle := distance / 3.0
	var waterline := minf(level - 0.65, minf(from.point.y, to.point.y))
	var segments := maxi(2, ceili(distance / 3.0) * 2)
	var a := from.point
	var key_a := from.key
	for index in range(1, segments + 1):
		var t := float(index) / segments
		var b := from.point.bezier_interpolate(from.point + from.heading * handle, to.point + to.heading * handle, to.point, t)
		# Dip the new rim through the waterline while leaving submerged openings clear.
		b.y = lerpf(b.y, waterline, sin(PI * t))
		var key_b := Vector3i((b * 100.0).round())
		if index == segments:
			b = to.point
			key_b = to.key
		var source := from if index <= segments / 2.0 else to
		var edge := Edge.new()
		edge.a = a
		edge.b = b
		edge.key_a = key_a
		edge.key_b = key_b
		edge.uv_a = source.uv + Vector2(source.edge.u_gradient.dot(a - source.point), source.edge.v_gradient.dot(a - source.point))
		edge.uv_b = source.uv + Vector2(source.edge.u_gradient.dot(b - source.point), source.edge.v_gradient.dot(b - source.point))
		edge.normal_a = from.normal.lerp(to.normal, float(index - 1) / segments).normalized()
		edge.normal_b = from.normal.lerp(to.normal, t).normalized()
		edge.lean = from.edge.lean.lerp(to.edge.lean, (float(index) - 0.5) / segments)
		edge.approach = source.edge.approach
		edge.u_gradient = source.edge.u_gradient
		edge.v_gradient = source.edge.v_gradient
		edge.texture = source.edge.texture
		edge.material = source.edge.material
		edges.append(edge)
		by_vertex[key_a].append(edge)
		if not by_vertex.has(key_b): by_vertex[key_b] = []
		by_vertex[key_b].append(edge)
		a = b
		key_a = key_b

static func _collect_edges(world: Node3D, level: float) -> Array[Edge]:
	var boundaries := {}
	for node in world.get_children():
		if not node is MeshInstance3D or not node.has_meta("terrain_texture"): continue
		var texture: String = node.get_meta("terrain_texture")
		var mesh: Mesh = Cache.terrain_source(node)
		if mesh.get_aabb().end.y + node.position.y < level - 1.25: continue
		for surface in range(mesh.get_surface_count()):
			var arrays: Array = mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var count := vertices.size() if indices.is_empty() else indices.size()
			var material := mesh.surface_get_material(surface)
			for index in range(0, count, 3):
				var points := PackedVector3Array()
				var texcoords := PackedVector2Array()
				var shading := PackedVector3Array()
				for corner in range(3):
					var vertex := index + corner if indices.is_empty() else indices[index + corner]
					points.append(node.transform * vertices[vertex])
					texcoords.append(uv[vertex])
					shading.append((node.transform.basis * normals[vertex]).normalized())
				if maxf(points[0].y, maxf(points[1].y, points[2].y)) < level - 1.25: continue
				for corner in range(3):
					var next := (corner + 1) % 3
					if minf(points[corner].y, points[next].y) < level - 1.25: continue
					_record(boundaries, points, texcoords, shading, corner, texture, material)
	var edges: Array[Edge] = []
	for entry in boundaries.values():
		if entry is Edge: edges.append(entry)
	return edges

static func _record(boundaries: Dictionary, points: PackedVector3Array, uv: PackedVector2Array,
		normals: PackedVector3Array, corner: int, texture: String, material: Material) -> void:
	var next := (corner + 1) % 3
	var third := (corner + 2) % 3
	var a := points[corner]
	var b := points[next]
	var key_a := Vector3i((a * 100.0).round())
	var key_b := Vector3i((b * 100.0).round())
	if key_a == key_b: return
	var p := str(key_a)
	var q := str(key_b)
	var key := p + q if p < q else q + p
	if boundaries.has(key):
		boundaries[key] = null
		return
	# The original map uses BACKUP on parts of the exposed rock shelf between
	# cliff faces, including the southwest rim near Touka.
	var rock := Ground.is_natural_ground(texture) and not texture.begins_with("BEA") and not texture.begins_with("SAND")
	if not rock and texture != "BACKUP":
		boundaries[key] = null
		return
	var e := b - a
	var f := points[third] - a
	var normal := e.cross(f).normalized()
	var divisor := e.dot(f.cross(normal))
	if absf(divisor) < 0.0001:
		boundaries[key] = null
		return
	var along := f.cross(normal) / divisor
	var across := normal.cross(e) / divisor
	var delta_uv := uv[next] - uv[corner]
	var other_uv := uv[third] - uv[corner]
	var uphill := Vector3.UP.slide(normal).normalized()
	var edge := Edge.new()
	edge.a = a
	edge.b = b
	edge.key_a = key_a
	edge.key_b = key_b
	edge.uv_a = uv[corner]
	edge.uv_b = uv[next]
	edge.normal_a = normals[corner]
	edge.normal_b = normals[next]
	edge.lean = (Vector2(uphill.x, uphill.z) / maxf(0.35, uphill.y)).limit_length(1.0)
	var horizontal := Vector3(e.x, 0.0, e.z).normalized()
	var interior := Vector3(f.x, 0.0, f.z)
	edge.approach = interior.normalized() if horizontal.is_zero_approx() else interior.slide(horizontal).normalized()
	edge.u_gradient = along * delta_uv.x + across * other_uv.x
	edge.v_gradient = along * delta_uv.y + across * other_uv.y
	edge.texture = texture
	edge.material = material
	boundaries[key] = edge

static func _assign_heights(edges: Array[Edge], by_vertex: Dictionary) -> int:
	var seen := {}
	var components := 0
	for first in edges:
		if seen.has(first): continue
		var chain: Array[Edge] = [first]
		var index := 0
		var length := 0.0
		var outer := false
		var extent := AABB(first.a, Vector3.ZERO)
		seen[first] = true
		while index < chain.size():
			var edge := chain[index]
			index += 1
			length += edge.a.distance_to(edge.b)
			outer = outer or edge.texture.begins_with("CLIF")
			extent = extent.expand(edge.a).expand(edge.b)
			for key in [edge.key_a, edge.key_b]:
				for next in by_vertex[key]:
					if seen.has(next): continue
					seen[next] = true
					chain.append(next)
		if length < 3.0 or chain.size() < 4: continue
		components += 1
		var span := Vector2(extent.size.x, extent.size.z).length()
		var height := clampf(span * 0.54, 4.5, 33.0) if outer else clampf(span * 0.46, 3.7, 7.0)
		var taper := _terminal_distances(chain, by_vertex, clampf(height * 0.42, 2.5, 13.0))
		for edge in chain:
			edge.height = height
			edge.taper_a = taper.get(edge.key_a, 1.0)
			edge.taper_b = taper.get(edge.key_b, 1.0)
	return components

static func _terminal_distances(chain: Array[Edge], by_vertex: Dictionary, run: float) -> Dictionary:
	var distance := {}
	var queue: Array[Vector3i] = []
	for edge in chain:
		for key in [edge.key_a, edge.key_b]:
			if by_vertex[key].size() != 1: continue
			distance[key] = 0.0
			queue.append(key)
	var index := 0
	while index < queue.size():
		var key := queue[index]
		index += 1
		for edge: Edge in by_vertex[key]:
			var next := edge.key_b if key == edge.key_a else edge.key_a
			var cost: float = distance[key] + edge.a.distance_to(edge.b)
			if cost >= run or cost >= float(distance.get(next, INF)): continue
			distance[next] = cost
			queue.append(next)
	for key in distance: distance[key] = smoothstep(0.0, run, distance[key])
	return distance

static func _build_edge(tool: SurfaceTool, edge: Edge, by_vertex: Dictionary) -> Dictionary:
	var lean_a := _join_lean(by_vertex[edge.key_a])
	var lean_b := _join_lean(by_vertex[edge.key_b])
	var cap_a := edge.height * (0.93 + 0.09 * sin(edge.a.x * 0.24 + edge.a.z * 0.15)) * edge.taper_a
	var cap_b := edge.height * (0.93 + 0.09 * sin(edge.b.x * 0.24 + edge.b.z * 0.15)) * edge.taper_b
	if maxf(cap_a, cap_b) <= 0.001: return {}
	var bottom_a := edge.a
	var bottom_b := edge.b
	for index in range(1, ROWS.size()):
		var fraction: float = ROWS[index]
		var previous: float = ROWS[index - 1]
		var upper_a := _point(edge.a, lean_a, cap_a * fraction)
		var upper_b := _point(edge.b, lean_b, cap_b * fraction)
		_vertex(tool, edge, bottom_b, false, previous)
		_vertex(tool, edge, bottom_a, true, previous)
		_vertex(tool, edge, upper_a, true, fraction)
		_vertex(tool, edge, bottom_b, false, previous)
		_vertex(tool, edge, upper_a, true, fraction)
		_vertex(tool, edge, upper_b, false, fraction)
		bottom_a = upper_a
		bottom_b = upper_b
	var seam := (edge.a + edge.b) * 0.5
	var a := _point(edge.a, lean_a, cap_a * ROWS[1])
	var b := _point(edge.b, lean_b, cap_b * ROWS[1])
	var first_face := (edge.a + edge.b + a) / 3.0
	var normal := (edge.b - edge.a).cross(a - edge.a).normalized()
	if normal.is_zero_approx():
		first_face = (edge.b + a + b) / 3.0
		normal = (a - edge.b).cross(b - edge.b).normalized()
	return {"seam": seam, "approach": edge.approach, "height": minf(cap_a, cap_b),
		"point": first_face, "normal": normal, "material": edge.texture}

static func _join_lean(edges: Array) -> Vector2:
	var lean := Vector2.ZERO
	for edge in edges: lean += edge.lean
	return lean / float(edges.size())

static func _point(a: Vector3, lean: Vector2, lift: float) -> Vector3:
	var drift := lean * (1.0 - exp(-lift / 2.4)) * 2.4
	return a + Vector3(drift.x, lift, drift.y)

static func _vertex(tool: SurfaceTool, edge: Edge, point: Vector3, is_a: bool, height_fraction: float) -> void:
	var start := edge.a if is_a else edge.b
	var displacement := point - start
	var uv := edge.uv_a if is_a else edge.uv_b
	uv += Vector2(edge.u_gradient.dot(displacement), edge.v_gradient.dot(displacement))
	var normal := edge.normal_a if is_a else edge.normal_b
	var wall_normal := (edge.b - edge.a).cross(Vector3.UP).normalized()
	if wall_normal.dot(normal) < 0.0: wall_normal = -wall_normal
	tool.set_normal(normal.lerp(wall_normal, smoothstep(0.0, 0.38, height_fraction)).normalized())
	tool.set_uv(uv)
	tool.add_vertex(point)
