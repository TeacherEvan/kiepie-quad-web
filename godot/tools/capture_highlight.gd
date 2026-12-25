extends SceneTree
## Highlight capture tool — drives the REAL game (Arena.tscn / TestRide.tscn)
## with scripted inputs and lets Godot Movie Maker write the frames.
## Not a gate: a capture tool for the gameplay highlight reels.
##
## Run one shot per launch (the whole run is recorded):
##   KIEPIE_MOCK_BACKEND=1 xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot-4.3 --path godot --windowed --resolution 1920x1080 \
##     --write-movie /tmp/shot.avi --fixed-fps 30 \
##     --script tools/capture_highlight.gd -- --shot=arena_mg_run
##
## Every shot prints MARK lines using Engine.get_process_frames(); the editor
## cuts exact frame ranges from those markers.
##   MARK shot_start=<frame>   first gameplay frame of the shot
##   MARK shot_end=<frame>     one past the last gameplay frame
## Preview (fast) runs use 1280x720; final takes use 1920x1080.

const HIDE_TESTRIDE := ["HUD/Help", "HUD/RestartBtn", "HUD/ViewBtn", "HUD/MenuBtn", "TouchHUD"]
const HIDE_ARENA := ["HUD/ScoreToggle", "HUD/MenuBtn", "HUD/KillFeed", "HUD/Scoreboard", "HUD/Banner", "TouchHUD"]
const SPAWN_Y := 0.0

var _scene: Node3D
var _bike: VehicleBody3D
var _cam: Node3D
var _combat: Node
var _cannons: Node


func _initialize() -> void:
	var shot := _arg("shot", "")
	if shot == "":
		print("SHOTS ", ", ".join(_shot_names()))
		quit(0)
		return
	_run(shot)


func _arg(key: String, fallback: String) -> String:
	var prefix := "--%s=" % key
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func _shot_names() -> Array:
	return ["arena_mg_run", "arena_rocket", "arena_lightning", "arena_lightning_e",
		"arena_rampage", "arena_rapid_shed", "arena_mg_store", "arena_rampD",
		"arena_ramphop", "testride_rampbig", "arena_gapjump", "arena_dodge2",
		"arena_drift2", "arena_overdrive"]


func _mark(label: String) -> void:
	print("MARK %s=%d" % [label, Engine.get_process_frames()])


func _wait(frames: int) -> void:
	for i in range(frames):
		await process_frame


func _press(action: String) -> void:
	Input.action_press(action)


func _release(action: String) -> void:
	Input.action_release(action)


func _release_all() -> void:
	for a in ["move_forward", "move_back", "steer_left", "steer_right", "brake",
			"turbo", "fire", "dodge_left", "dodge_right"]:
		Input.action_release(a)


func _apply_deterministic_settings() -> void:
	## Force the Kiepie QUAD profile + full effects for the reel. Writes only
	## the in-memory Settings dict (never _save()), so user://settings.cfg is
	## untouched.
	var settings: Node = root.get_node_or_null("Settings")
	if settings == null:
		return
	var data_v: Variant = settings.get("data")
	if not (data_v is Dictionary):
		return
	var d := data_v as Dictionary
	if not (d.get("gameplay") is Dictionary):
		d["gameplay"] = {}
	var gp := d["gameplay"] as Dictionary
	gp["vehicle"] = "KiepieBike"
	gp["reduced_motion"] = false
	gp["screen_shake"] = 1.0
	if not (d.get("controls") is Dictionary):
		d["controls"] = {}
	(d["controls"] as Dictionary)["touch_force"] = false
	if not (d.get("video") is Dictionary):
		d["video"] = {}
	var vid := d["video"] as Dictionary
	vid["quality"] = "high"
	vid["resolution_scale"] = 1.0
	vid["particles"] = 1.0
	vid["shadows"] = true
	vid["glow"] = true
	vid["max_fps"] = 0


func _load_scene(kind: String) -> void:
	_apply_deterministic_settings()
	var match_state: Node = root.get_node_or_null("Match")
	if match_state != null and match_state.has_method("clear_lobby"):
		match_state.call("clear_lobby")
	if kind == "arena":
		var net_script: GDScript = load("res://src/game/ArenaNet.gd")
		if net_script != null:
			net_script.set("solo_offline", true)
		_scene = (load("res://scenes/Arena.tscn") as PackedScene).instantiate() as Node3D
	else:
		_scene = (load("res://scenes/TestRide.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(_scene)
	current_scene = _scene
	await _wait(4)
	_bike = _scene.get_node_or_null("KiepieBike") as VehicleBody3D
	_cam = _scene.get_node_or_null("CameraRig") as Node3D
	_combat = _bike.get_node_or_null("CombatController") if _bike != null else null
	_cannons = _combat.get("cannons") if _combat != null else null
	# Hide menu / help chrome so the reel shows only the in-game HUD.
	for p in (HIDE_ARENA if kind == "arena" else HIDE_TESTRIDE):
		var n := _scene.get_node_or_null(p)
		if n is CanvasItem:
			(n as CanvasItem).visible = false
		elif n is CanvasLayer:
			(n as CanvasLayer).visible = false
	if _bike != null:
		print("BIKE vehicle=%s profile=%s" % [str(_bike.get("vehicle_profile")),
				str(_bike.get("vehicle_profile"))])


func _place(pos: Vector3, yaw: float, speed: float = 0.0) -> void:
	## Teleport the bike (position + yaw) and snap the chase camera behind it.
	## `speed` optionally presets forward velocity (a staged run-up, e.g. a
	## ramp approach that has no room for a full acceleration lane).
	var b := Basis(Vector3.UP, yaw)
	var t := Transform3D(b, Vector3(pos.x, SPAWN_Y, pos.z))
	var v := b.z.normalized() * speed
	_bike.global_transform = t
	_bike.linear_velocity = v
	_bike.angular_velocity = Vector3.ZERO
	var rid := _bike.get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	if _cam != null and _cam.has_method("snap_to_target"):
		_cam.call("snap_to_target")


func _yaw_to(from: Vector3, target: Vector3) -> float:
	return atan2(target.x - from.x, target.z - from.z)


func _select(weapon: String) -> void:
	if _cannons != null and _cannons.has_method("select_weapon"):
		_cannons.call("select_weapon", weapon)


func _report(tag: String) -> void:
	if _bike == null:
		return
	var p := _bike.global_position
	print("STATE %s pos=(%.1f,%.1f,%.1f) speed=%.1f frame=%d" % [tag, p.x, p.y, p.z,
			_bike.linear_velocity.length(), Engine.get_process_frames()])


func _run(shot: String) -> void:
	# Let autoloads finish _ready before touching Settings / Match.
	await process_frame
	await process_frame
	match shot:
		"arena_mg_run":
			await _shot_arena_mg_run()
		"arena_rocket":
			await _shot_arena_rocket()
		"arena_lightning":
			await _shot_arena_lightning()
		"arena_lightning_e":
			await _shot_arena_lightning_e()
		"arena_mg_store":
			await _shot_arena_mg_store()
		"arena_rampD":
			await _shot_arena_rampD()
		"arena_ramphop":
			await _shot_arena_ramphop()
		"arena_dodge2":
			await _shot_arena_dodge2()
		"arena_drift2":
			await _shot_arena_drift2()
		"arena_rampage":
			await _shot_arena_rampage()
		"arena_rapid_shed":
			await _shot_arena_rapid_shed()
		"testride_rampbig":
			await _shot_testride_rampbig()
		"arena_gapjump":
			await _shot_arena_gapjump()
		"arena_dodge2":
			await _shot_arena_dodge2()
		"arena_drift2":
			await _shot_arena_drift2()
		"arena_overdrive":
			await _shot_arena_overdrive()
		_:
			printerr("unknown shot: ", shot)
			quit(2)
			return
	_release_all()
	_mark("shot_end")
	await _wait(2)
	quit(0)


# --- COMBAT -----------------------------------------------------------------

func _shot_arena_mg_run() -> void:
	## Machine-gun strafe into FuelDrum cluster D (3.5,-13.5)/(4.7,-14.2), the
	## blast also shatters RampC. Bike starts ~18 m out, firing on the run.
	await _load_scene("arena")
	await _wait(2)
	var target := Vector3(4.1, 0.0, -13.85)
	var start := Vector3(3.4, 0.0, 4.0)
	_place(start, _yaw_to(start, target))
	_select("primary")
	await _wait(10)
	_mark("shot_start")
	_press("move_forward")
	await _wait(12)
	_press("fire")
	await _wait(46)
	_report("mid")
	await _wait(44)
	_release("fire")
	_release("move_forward")
	await _wait(30)


func _shot_arena_rocket() -> void:
	## Rocket Launcher direct hit on FuelDrum cluster A (-19.5,9.5)/(-18.3,9.0)
	## next to CoverA and the Workshop — chain blast + collapses.
	await _load_scene("arena")
	await _wait(2)
	var target := Vector3(-18.9, 0.0, 9.25)
	var start := Vector3(-2.0, 0.0, 2.0)
	_place(start, _yaw_to(start, target))
	_select("rocket")
	await _wait(14)
	_mark("shot_start")
	_press("fire")
	await _wait(3)
	_release("fire")
	await _wait(108)


func _shot_arena_lightning() -> void:
	## Lightning Strike 25 m downrange onto FuelDrum cluster A / CoverA /
	## Workshop — the 2 s telegraph frames the target, then the bolt lands.
	await _load_scene("arena")
	await _wait(2)
	var target := Vector3(-18.9, 0.0, 9.25)
	var start := Vector3(6.1, 0.0, 9.25)
	_place(start, _yaw_to(start, target))
	_select("meteor")
	await _wait(14)
	_mark("shot_start")
	_press("fire")
	await _wait(3)
	_release("fire")
	await _wait(112)


func _shot_arena_lightning_e() -> void:
	## Lightning Strike onto FuelDrum cluster E / CoverE / Warehouse.
	await _load_scene("arena")
	await _wait(2)
	var target := Vector3(28.2, 0.0, 24.8)
	var start := Vector3(26.5, 0.0, -0.5)
	_place(start, _yaw_to(start, target))
	_select("meteor")
	await _wait(14)
	_mark("shot_start")
	_press("fire")
	await _wait(3)
	_release("fire")
	await _wait(112)


func _shot_arena_rampage() -> void:
	## Turbo run straight through the Workshop (13,22) on TestRide's pad:
	## smash at speed, then keep the throttle pinned.
	await _load_scene("testride")
	await _wait(2)
	_place(Vector3(13.0, 0.0, 4.0), 0.0)
	await _wait(10)
	_mark("shot_start")
	_press("move_forward")
	_press("turbo")
	await _wait(70)
	_report("rampage")
	await _wait(30)
	_release("turbo")
	_release("move_forward")
	await _wait(20)


func _shot_arena_rapid_shed() -> void:
	## Rapid pickup (6,-6) then rapid fire into the Shed (16,-16).
	await _load_scene("arena")
	await _wait(2)
	var target := Vector3(16.0, 0.0, -16.0)
	var start := Vector3(-2.5, 0.0, 2.5)
	_place(start, _yaw_to(start, target))
	_select("primary")
	await _wait(10)
	_mark("shot_start")
	_press("move_forward")
	_press("fire")
	await _wait(80)
	_report("rapid")
	await _wait(28)
	_release("fire")
	_release("move_forward")
	await _wait(20)


func _shot_arena_mg_store() -> void:
	## Machine-gun burst on the Store (-16,-16): collapse under sustained fire.
	await _load_scene("arena")
	await _wait(2)
	var target := Vector3(-16.0, 0.0, -16.0)
	var start := Vector3(0.0, 0.0, -2.0)
	_place(start, _yaw_to(start, target))
	_select("primary")
	await _wait(10)
	_mark("shot_start")
	_press("move_forward")
	await _wait(10)
	_press("fire")
	await _wait(64)
	_report("mg_store")
	await _wait(24)
	_release("fire")
	_release("move_forward")
	await _wait(16)


func _shot_arena_rampD() -> void:
	## RampD (0,12) launches -x across the pad straight into the Workshop.
	await _load_scene("arena")
	await _wait(2)
	_place(Vector3(11.0, 0.0, 12.0), -PI / 2.0, 13.0)
	await _wait(6)
	_mark("shot_start")
	_press("move_forward")
	_press("turbo")
	for i in range(110):
		await process_frame
		if _bike.global_position.x < -22.0:
			break
	_report("rampD")
	await _wait(22)
	_release("turbo")
	_release("move_forward")
	await _wait(14)


func _shot_arena_ramphop() -> void:
	## RampHopW (-31,10) kicker over CoverA.
	await _load_scene("arena")
	await _wait(2)
	_place(Vector3(-46.0, 0.0, 10.0), PI / 2.0, 13.0)
	await _wait(6)
	_mark("shot_start")
	_press("move_forward")
	_press("turbo")
	for i in range(110):
		await process_frame
		if _bike.global_position.x > -12.0:
			break
	_report("ramphop")
	await _wait(20)
	_release("turbo")
	_release("move_forward")
	await _wait(14)


# --- COOL MOMENTS -----------------------------------------------------------

func _shot_testride_rampbig() -> void:
	## Turbo launch off RampBig (0, 24.3..27.7) onto the landing ramp at z 38.3.
	await _load_scene("testride")
	await _wait(2)
	_place(Vector3(0.0, 0.0, -10.0), 0.0)
	await _wait(8)
	_mark("shot_start")
	_press("move_forward")
	_press("turbo")
	for i in range(190):
		await process_frame
		if _bike.global_position.z > 36.0:
			break
	_report("rampbig")
	await _wait(24)
	_release("turbo")
	_release("move_forward")
	await _wait(20)


func _shot_arena_gapjump() -> void:
	## Arena RampGapN (-15,34) gap jump toward RampLandN (-15,23).
	await _load_scene("arena")
	await _wait(2)
	_place(Vector3(-15.0, 0.0, 48.0), PI, 12.0)
	await _wait(8)
	_mark("shot_start")
	_press("move_forward")
	_press("turbo")
	for i in range(130):
		await process_frame
		if _bike.global_position.z < 22.0:
			break
	_report("gapjump")
	await _wait(20)
	_release("turbo")
	_release("move_forward")
	await _wait(14)


func _shot_arena_dodge2() -> void:
	## Open-pad cartwheel dodge left, then right, rolling at speed.
	await _load_scene("arena")
	await _wait(2)
	_place(Vector3(-26.0, 0.0, -12.0), 0.0, 11.0)
	await _wait(6)
	_mark("shot_start")
	_press("move_forward")
	_press("turbo")
	await _wait(16)
	_press("dodge_left")
	await _wait(2)
	_release("dodge_left")
	await _wait(26)
	_press("dodge_right")
	await _wait(2)
	_release("dodge_right")
	await _wait(30)
	_release("turbo")
	_release("move_forward")
	await _wait(10)


func _shot_arena_drift2() -> void:
	## Open-pad handbrake slide: accelerate, handbrake + steer, power out.
	await _load_scene("arena")
	await _wait(2)
	_place(Vector3(-26.0, 0.0, -8.0), 0.0, 10.0)
	await _wait(6)
	_mark("shot_start")
	_press("move_forward")
	_press("turbo")
	await _wait(36)
	_release("turbo")
	_press("brake")
	_press("steer_left")
	await _wait(26)
	_release("brake")
	_release("steer_left")
	await _wait(20)
	_release("move_forward")
	await _wait(10)


func _shot_arena_overdrive() -> void:
	## Overdrive pickup (10,30) then full-throttle into the Depot (16,16).
	await _load_scene("arena")
	await _wait(2)
	var target := Vector3(16.0, 0.0, 16.0)
	var start := Vector3(6.0, 0.0, 39.4)
	_place(start, _yaw_to(start, target))
	await _wait(8)
	_mark("shot_start")
	_press("move_forward")
	await _wait(44)
	_report("overdrive")
	await _wait(50)
	_release("move_forward")
	await _wait(16)
