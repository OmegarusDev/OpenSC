extends RefCounted

const RUNNER_COUNT := 29
const GRID_SIZE := Vector2i(56, 34)
const GRID_ORIGIN := Vector2i(-28, -17)
const BEAD_SCALES := [4.6, 9.8]
const BEAD_OFFSETS := [Vector2.ZERO, Vector2(0.081, 0.033)]
const GLASS_LIMIT := 3.0
const MAX_BEAD_RADIUS := 0.061

class Runner:
	var position: Vector2
	var radius: float
	var speed: float
	var delay: float
	var trail: float
	var live := true

var bead_map := Image.create_empty(GRID_SIZE.x, GRID_SIZE.y * 2, false, Image.FORMAT_RGBAF)
var bead_texture := ImageTexture.create_from_image(bead_map)
var runners: Array[Runner] = []
var rendered_runners := PackedVector4Array()
var downstream := Vector2.DOWN
var age := 0.0
var absorbed_beads := 0
var remaining_beads := 0
var running := false

func reset() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 71519
	age = 0.0
	running = true
	absorbed_beads = 0
	remaining_beads = 0
	bead_map.fill(Color(0, 0, 0, 0))
	for layer in range(2):
		var scale: float = BEAD_SCALES[layer]
		for y in range(GRID_SIZE.y):
			for x in range(GRID_SIZE.x):
				var cell := Vector2(Vector2i(x, y) + GRID_ORIGIN)
				if ((cell + Vector2(0.5, 0.5)) / scale).length() > GLASS_LIMIT: continue
				if random.randf() < 0.21: continue
				var size := lerpf(0.075, 0.218, pow(random.randf(), 1.35))
				var radii := Vector2(size, size * random.randf_range(0.91, 1.26))
				var center := Vector2(
					random.randf_range(radii.x, 1.0 - radii.x),
					random.randf_range(radii.y, 1.0 - radii.y))
				bead_map.set_pixel(x, y + GRID_SIZE.y * layer, Color(center.x, center.y, radii.x, radii.y))
				remaining_beads += 1
	bead_texture.update(bead_map)

	runners.clear()
	rendered_runners.resize(RUNNER_COUNT)
	for index in range(RUNNER_COUNT):
		var runner := Runner.new()
		var x := lerpf(-2.6, 2.6, (index + random.randf()) / RUNNER_COUNT)
		runner.position = Vector2(x, random.randf_range(-1.56, 0.56))
		runner.radius = random.randf_range(0.012, 0.034)
		runner.speed = random.randf_range(0.23, 1.12)
		runner.delay = random.randf_range(0.02, 0.72)
		runner.trail = random.randf_range(0.11, 0.45)
		runners.append(runner)
		rendered_runners[index] = Vector4(runner.position.x, runner.position.y, runner.radius, runner.trail)

func advance(delta: float, basis: Basis) -> void:
	if not running: return
	var last_age := age
	age += delta
	var local_down := Vector2(-basis.x.y, basis.y.y).normalized()
	downstream = local_down if not local_down.is_zero_approx() else Vector2.DOWN
	var previous_count := absorbed_beads
	for index in range(runners.size()):
		var runner := runners[index]
		if not runner.live: continue
		var step := age - maxf(last_age, runner.delay)
		if step <= 0.0: continue
		var previous := runner.position
		var side := Vector2(downstream.y, -downstream.x)
		var meander := sin(runner.position.y * 6.0 + index) * 0.14
		runner.position += (downstream + side * meander) * runner.speed * step
		_collect_beads(runner, previous)
		_collect_runners(index, runner, previous)
		if runner.position.y > 2.65 or absf(runner.position.x) > GLASS_LIMIT + 0.15:
			runner.live = false
		var width := runner.radius if runner.live else 0.0
		rendered_runners[index] = Vector4(runner.position.x, runner.position.y, width, runner.trail)
	if previous_count != absorbed_beads: bead_texture.update(bead_map)
	running = runners.any(func(runner: Runner) -> bool: return runner.live)

func _collect_beads(runner: Runner, start: Vector2) -> void:
	var reach := Vector2.ONE * (runner.radius * 1.85 + MAX_BEAD_RADIUS)
	for layer in range(2):
		var scale: float = BEAD_SCALES[layer]
		var offset: Vector2 = BEAD_OFFSETS[layer]
		var lower := Vector2i(((start.min(runner.position) - reach + offset) * scale).floor()) - GRID_ORIGIN
		var upper := Vector2i(((start.max(runner.position) + reach + offset) * scale).floor()) - GRID_ORIGIN
		for y in range(maxi(0, lower.y), mini(GRID_SIZE.y - 1, upper.y) + 1):
			for x in range(maxi(0, lower.x), mini(GRID_SIZE.x - 1, upper.x) + 1):
				var tile_y := y + layer * GRID_SIZE.y
				var bead := bead_map.get_pixel(x, tile_y)
				if bead.b == 0.0: continue
				var target := (Vector2(Vector2i(x, y) + GRID_ORIGIN) + Vector2(bead.r, bead.g)) / scale - offset
				var radius := (bead.b + bead.a) / (2.0 * scale)
				if not _touches(start, runner.position, target, runner.radius, radius): continue
				_grow(runner, radius)
				bead_map.set_pixel(x, tile_y, Color(0, 0, 0, 0))
				absorbed_beads += 1
				remaining_beads -= 1

func _collect_runners(index: int, runner: Runner, start: Vector2) -> void:
	for other_index in range(runners.size()):
		if other_index == index: continue
		var other := runners[other_index]
		if not other.live or (other.position - start).dot(downstream) < 0.0: continue
		if not _touches(start, runner.position, other.position, runner.radius, other.radius): continue
		_grow(runner, other.radius)
		other.live = false
		rendered_runners[other_index] = Vector4.ZERO

func _touches(start: Vector2, end: Vector2, point: Vector2, radius: float, other_radius: float) -> bool:
	var closest := Geometry2D.get_closest_point_to_segment(point, start, end)
	var gap := point - closest
	var travel := gap.dot(downstream)
	var crosswise := gap - downstream * travel
	return crosswise.length_squared() + pow(travel / 1.85, 2.0) <= pow(radius + other_radius, 2.0)

func _grow(runner: Runner, radius: float) -> void:
	# Conserve the combined droplet volume in the larger bead.
	runner.radius = pow(pow(runner.radius, 3.0) + pow(radius, 3.0), 1.0 / 3.0)
