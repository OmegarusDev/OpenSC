extends RefCounted
## Flotation runs on the existing player-body step and never changes the world's water level.

const WAVE := Vector4(0.09, 8.0, 1.35, 0.44)
const FLOAT_OFFSET := -0.08
const TRIM := deg_to_rad(20.0)
const DIVE_INPUT := -0.15
const COAST_LAYER := 1 << 6

var afloat := false
var time := 0.0
var dive_hold := 0.0

func reset() -> void:
	afloat = false
	dive_hold = 0.0

static func waves(point: Vector2, sample_time: float) -> Vector3:
	var first := Vector2.from_angle(WAVE.w)
	var second := Vector2.from_angle(WAVE.w + 1.2)
	var frequency := TAU / WAVE.y
	var a := point.dot(first) * frequency + sample_time * WAVE.z
	var b := point.dot(second) * frequency * 1.37 - sample_time * WAVE.z * 0.83
	var slope := WAVE.x * frequency * (cos(a) * first * 0.65 + cos(b) * second * 0.35 * 1.37)
	return Vector3(WAVE.x * (sin(a) * 0.65 + sin(b) * 0.35), slope.x, slope.y)

static func height(point: Vector3, level: float, sample_time: float) -> float:
	return level + waves(Vector2(point.x, point.z), sample_time).x

func visual_time() -> float:
	return maxf(0.0, time - (1.0 - Engine.get_physics_interpolation_fraction()) / Engine.physics_ticks_per_second)

func neutral_pitch(pose: Transform3D, vertical: float) -> float:
	if not afloat or vertical < DIVE_INPUT: return 0.0
	var heading := Vector2(-pose.basis.z.x, -pose.basis.z.z).normalized()
	var wave := waves(Vector2(pose.origin.x, pose.origin.z), time)
	return TRIM + 0.55 * atan(Vector2(wave.y, wave.z).dot(heading))

func apply(state: PhysicsDirectBodyState3D, level: float, vertical: float, thrust: Vector3, pitch_target: float) -> void:
	var step := state.step
	var pose := state.transform
	var point := Vector2(pose.origin.x, pose.origin.z)
	var wave := waves(point, time)
	var depth := pose.origin.y - level - wave.x
	var speed := state.linear_velocity
	if vertical < DIVE_INPUT and afloat:
		afloat = false
		dive_hold = 0.23
		# Start descending while the side pods rotate into position.
		speed.y = minf(speed.y, -0.65)
	dive_hold = maxf(0.0, dive_hold - step)
	if not afloat and dive_hold == 0.0 and vertical >= DIVE_INPUT and depth > -0.18 and speed.y > 0.0:
		afloat = true
	if afloat:
		var next_point := point + Vector2(speed.x, speed.z) * step
		var wave_speed := (waves(next_point, time + step).x - wave.x) / step
		speed.y += (25.0 * (FLOAT_OFFSET - depth) - 8.0 * (speed.y - wave_speed)
			- maxf(thrust.y, 0.0) * state.inverse_mass) * step
		var forward := -pose.basis.z
		var right := forward.cross(Vector3.UP).normalized()
		var long_wave := waves(point, time * 0.55)
		var roll_normal := Vector3(-long_wave.y, 1.0, -long_wave.z).normalized()
		var wave_roll := atan2(roll_normal.dot(right), roll_normal.y)
		var pitch_error := pitch_target - asin(clampf(forward.y, -1.0, 1.0))
		var roll_error := pose.basis.y.cross(roll_normal).dot(forward)
		var damping := state.angular_velocity - Vector3.UP * state.angular_velocity.y
		state.angular_velocity += (right * pitch_error * 7.0 + forward * (roll_error * 5.0 + wave_roll * 26.0)
			- damping * 1.8) * step
	elif depth > 0.0:
		speed.y -= 5.0 * step
	state.linear_velocity = speed
