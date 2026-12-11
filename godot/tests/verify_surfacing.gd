extends "res://tests/test_scene_tree.gd"

const Game = preload("res://game.gd")
const Storage = preload("res://player_storage.gd")
const Motion = preload("res://surface_motion.gd")
const Mods = preload("res://mod_registry.gd")

class ColdStartGame extends "res://game.gd":
	func _bootstrap() -> void:
		await _open_original_folder(OS.get_environment("OPENSC_TEST_GAME_FOLDER"), "en")

var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if ok: return
	failures += 1
	push_error(message)

func run() -> void:
	Storage.root_override = test_fixture_path("surfacing")
	Storage.ensure_parent(Storage.preferences_path())
	var config := ConfigFile.new()
	config.set_value("game", "folder", OS.get_environment("OPENSC_TEST_GAME_FOLDER"))
	var start_disabled := "--disabled-start" in OS.get_cmdline_user_args()
	if start_disabled: config.set_value("gameplay", "disable_surfacing", true)
	config.save(Storage.preferences_path())
	var use_replacement := not OS.get_environment("OPENSC_TEST_TERRAIN_MODS").is_empty()
	if use_replacement:
		Mods.initialize(false, OS.get_environment("OPENSC_TEST_TERRAIN_MODS"))
		check(Mods.apply(["high-poly-terrain"], ["high-poly-terrain"], false) == OK, "Terrain mod is selected")
	var game: Node3D = ColdStartGame.new() if start_disabled else Game.new()
	game.remember_preferences = start_disabled
	root.add_child(game)
	for frame in range(4000):
		if game.startup_complete: break
		await process_frame
	check(game.startup_complete, "Game reaches the main menu")
	if not game.startup_complete: quit(1); return
	var menu = game.front_end.gameplay_menu
	menu.fmvs_enabled = false
	await game._begin_new_game()
	if DisplayServer.get_name() != "headless":
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
	var pilot: RigidBody3D = game.pilot
	var level: float = pilot.surface_height
	var surface = game.surfacing
	if use_replacement: check(game.world_root.has_meta("terrain_asset_hash"), "The game loaded replacement terrain")
	if start_disabled:
		check(not pilot.surfacing_enabled and pilot.collision_mask & 4 != 0 and surface.coast == null,
			"Underwater-only startup retains the ceiling and skips the above-water scenery")
		menu._toggle_surfacing()
		await physics_frame
		await physics_frame
	check(pilot.surfacing_enabled and pilot.collision_mask & 4 == 0, "Player can pass the water ceiling by default")
	check(game.world_root.get_node("WaterSurfaceCollision").collision_layer == 4, "Original ceiling remains for the rest of the world")
	check(surface.coast.visible and surface.coast.collision_layer == Motion.COAST_LAYER, "Authored coastal continuation is installed")
	var space := game.get_world_3d().direct_space_state
	var wall := PhysicsRayQueryParameters3D.create(Vector3(309.7, level + 3.0, 266.4), Vector3(290.0, level + 3.0, 282.0), Motion.COAST_LAYER)
	var cave := PhysicsRayQueryParameters3D.create(Vector3(344.0, level - 5.5, 260.0), Vector3(354.0, level - 5.5, 260.0), Motion.COAST_LAYER)
	check(space.intersect_ray(wall).get("collider") == surface.coast and space.intersect_ray(cave).is_empty(),
		"Touka shelf rises above the surface with the cave entrance clear")
	var beach_samples: Array = surface.coast.get_meta("beach_probes")
	check(not beach_samples.is_empty() and int(surface.coast.get_meta("coast_anchors")) > 100
		and int(surface.coast.get_meta("sandy_stations")) > 0 and surface.coast.get_meta("rock_joins").size() > 100,
		"Coast uses original rock edges and shallow beach slopes")
	for beach in beach_samples:
		var a: Vector3 = beach[0]
		var b: Vector3 = beach[1]
		var first := space.intersect_ray(PhysicsRayQueryParameters3D.create(a + Vector3.UP, a - Vector3.UP, Motion.COAST_LAYER))
		var last := space.intersect_ray(PhysicsRayQueryParameters3D.create(b + Vector3.UP, b - Vector3.UP, Motion.COAST_LAYER))
		var distance := Vector2(b.x - a.x, b.z - a.z).length()
		check(not first.is_empty() and not last.is_empty() and absf((last.position.y - first.position.y) / distance - beach[2]) < 0.002,
			"Extended beach collision retains the original grade")
	pilot.reset_at(Vector3(325.53, level - 3.0, 256.265), Basis.looking_at(Vector3.LEFT))
	game._set_camera_mode(true)
	check(await emerge(game), "Side pods reach a surfaced cockpit from ordinary piloting")
	var cockpit = game.perspex_cockpit
	for frame in range(110): await physics_frame
	var pitch := rad_to_deg(asin(clampf(-pilot.global_basis.z.y, -1.0, 1.0)))
	check(absf(pitch - 20.0) < 4.0, "Afloat sub settles near a 20-degree trim")
	check(surface.runoff != null and surface.runoff.remaining_beads > 0, "Canopy water starts on emergence")
	check(game.camera.environment == surface.environment and game.camera.attributes == null,
		"Surface sky is visible through the 3D cockpit")
	if DisplayServer.get_name() != "headless":
		check(cockpit.source_camera != null and cockpit.source_camera.attributes == surface.surface_lens,
			"Only the outside scene is blurred in the 3D cockpit")
		check(surface.ambience != null and surface.ambience.playing and surface.ambience.stream.loop, "Surface ambience starts and loops")
		await capture("surface-cockpit.png")
	Input.action_press("pitch_down")
	Input.action_press("thrust_forward")
	for frame in range(75): await physics_frame
	Input.action_release("thrust_forward")
	Input.action_release("pitch_down")
	pitch = rad_to_deg(asin(clampf(-pilot.global_basis.z.y, -1.0, 1.0)))
	check(pilot.surface_motion.afloat and absf(pitch - 20.0) < 4.0, "Pitch down and forward power cannot initiate a dive")
	var rotor := pilot.visual.get_node("Hull/RearPropeller").get_child(0) as MeshInstance3D
	var rotor_depth := INF
	for point in rotor.mesh.get_faces():
		var vertex := rotor.to_global(point)
		rotor_depth = minf(rotor_depth, Motion.height(vertex, level, pilot.surface_motion.time) - vertex.y)
	check(rotor_depth > 0.0, "The original rear propeller stays submerged during surface travel")
	await force_crest(game)
	game._set_camera_mode(false)
	for frame in range(5): await process_frame
	check(game.camera.attributes == surface.chase_lens and game.camera.global_position.y > level, "Chase view clears the water and blurs distant terrain")
	check(game.camera.far > surface.environment.fog_depth_end, "Haze reaches the horizon before distant objects are clipped")
	await capture("surface-chase.png")
	game._set_camera_mode(true)
	Input.action_press("thrust_down")
	for frame in range(225):
		await physics_frame
		if pilot.global_position.y < level - 0.85: break
	Input.action_release("thrust_down")
	check(not pilot.surface_motion.afloat and pilot.global_position.y < level - 0.85 and not surface.view_above,
		"Deliberate pod dive restores underwater presentation")
	check(await emerge(game), "The sub can resurface after diving")
	menu._toggle_surfacing()
	for frame in range(8): await physics_frame
	check(menu.disable_surfacing and not pilot.surfacing_enabled and pilot.collision_mask & 4 != 0, "Live option restores the original player ceiling")
	check(not surface.coast.visible and surface.coast.collision_layer == 0 and not surface.ocean.visible
		and game.camera.environment == null and game.camera.attributes == null and surface.air_exposure == 0.0,
		"Disabling removes the surface presentation and barrier")
	Input.action_press("thrust_up")
	for frame in range(100): await physics_frame
	Input.action_release("thrust_up")
	check(pilot.global_position.y <= level - pilot.surface_clearance(pilot.global_basis) + 0.005,
		"Disabled surfacing returns the hull below the ceiling and prevents another ascent")
	menu._toggle_surfacing()
	check(await emerge(game), "Switching the option back on restores surfacing in the same session")
	if game.photo_mode.enter():
		game.photo_mode.move(Vector3.ZERO, 1.0, 0.3)
		game.photo_mode._update_camera_lighting()
		check(game.photo_mode.view.environment == surface.environment, "Photo camera can frame the surface")
		var replay = game.photo_mode.replay
		check(replay.playback != null and replay.surface_time > 0.0, "A replay records the wave clock during live piloting")
		if replay.playback != null:
			var live_time: float = replay.surface_time
			replay.seek(replay.cursor - 0.7)
			game.photo_mode._update_camera_lighting()
			check(replay.surface_time < live_time, "Rewinding photo mode restores an earlier wave phase")
			if DisplayServer.get_name() != "headless":
				check(is_equal_approx(surface.sea.get_shader_parameter("sea_time"), replay.surface_time),
					"The visible surface uses the replayed wave phase")
		game.photo_mode.leave()
	else:
		check(false, "Photo mode opens during surfaced piloting")
	print("Surfacing integration: %d checks, %d failures" % [checks, failures])
	game.queue_free()
	await process_frame
	await process_frame
	_finalize()
	quit(1 if failures else 0)

func emerge(game: Node3D) -> bool:
	Input.action_press("thrust_up")
	for frame in range(320):
		await physics_frame
		if game.pilot.surface_motion.afloat and game.surfacing.glass_above: break
	Input.action_release("thrust_up")
	return game.pilot.surface_motion.afloat and game.surfacing.glass_above

func force_crest(game: Node3D) -> void:
	var pilot: RigidBody3D = game.pilot
	var pose := pilot.global_transform
	var eye: Vector3 = pose * game.game_camera.eye_offset()
	var y := Motion.height(eye, pilot.surface_height, pilot.surface_motion.visual_time())
	var drained: float = game.surfacing.drain_time
	pilot.freeze = true
	pilot.global_transform = pose.translated(Vector3.UP * (y - 0.055 - eye.y))
	pilot.reset_physics_interpolation()
	for frame in range(4): await process_frame
	var camera: Camera3D = game.camera
	var current_height := Motion.height(camera.global_position, pilot.surface_height, pilot.surface_motion.visual_time())
	check(camera.global_position.y < current_height - 0.04 and game.surfacing.view_above
		and game.surfacing.drain_time > drained and game.surfacing.flash_remaining == 0.0,
		"An eye-height crest keeps blur, runoff and the existing camera pose")
	await capture("surface-crest.png")
	pilot.global_transform = pose
	pilot.reset_physics_interpolation()
	pilot.freeze = false

func capture(file: String) -> void:
	if DisplayServer.get_name() == "headless": return
	for frame in range(3): await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(Storage.root_override.path_join(file))
