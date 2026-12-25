extends SceneTree
## Multi-rider battle trailer capture — staged OFFLINE showcase in the real
## Arena.tscn: five distinct vehicles from the real roster, real weapon
## projectiles, real destruction. Uses the mock backend only; nothing here is
## a live match and no production network/protocol code is exercised.
##
## Run (one shot per launch; Movie Maker records the whole run):
##   KIEPIE_MOCK_BACKEND=1 xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot-4.3 --path godot --windowed --resolution 1280x720 \
##     --write-movie /tmp/battle.avi --fixed-fps 30 \
##     --script tools/capture_battle_trailer.gd -- --shot=battle_showdown
##
## MARK shot_start / shot_end are Engine process frame numbers so the editor
## can cut exact ranges. The four remote riders are roster-backed NetworkedBike
## proxies driven by synthetic monotonic state broadcasts; the local KiepieBike
## is the real player vehicle firing through the normal input path.

const SHOT_NAMES := ["battle_showdown"]
const FPS := 30

# Roster-backed riders (preference overrides VehicleRegistry's FNV deal).
const REMOTES := [
	{"id": "mate-bigben", "name": "BIG-BEN", "color": "#4fd1ff", "vehicle": "AstonMartin"},
	{"id": "mate-nardus", "name": "NARDUS", "color": "#ffb84d", "vehicle": "PogoNardus"},
	{"id": "mate-evan", "name": "EVAN", "color": "#ff3d5e", "vehicle": "EvanSkeleton"},
	{"id": "mate-lea", "name": "LEA", "color": "#f06ab5", "vehicle": "LeaUnicorn"},
]

# Choreography (frames @ 30 fps)
const P1_END := 84      # lineup reveal
const P2_END := 258     # battle orbit
const TOTAL_FRAMES := 366

const RING_RADIUS := 5.4
const ARC_ANGLES_DEG := [150.0, 120.0, 60.0, 30.0]

const HIDE_ARENA := ["HUD/ScoreToggle", "HUD/MenuBtn", "HUD/KillFeed", "HUD/Scoreboard", "HUD/Banner", "TouchHUD"]

var _scene: Node3D
var _bike: VehicleBody3D
var _combat: Node
var _cannons: Node
var _net: Node
var _rig: Node3D
var _camera: Camera3D
var _supabase: Node
var _match: Node
var _tick := {}
var _remote: Dictionary = {}
var _shot_serial := 0
var _fired_local_rocket := false
var _cur_frame := -1


func _initialize() -> void:
	var shot := _arg("shot", "")
	if shot == "":
		print("SHOTS ", ", ".join(SHOT_NAMES))
		quit(0)
		return
	if not SHOT_NAMES.has(shot):
		printerr("unknown shot: ", shot)
		quit(2)
		return
	_run()


func _arg(key: String, fallback: String) -> String:
	var prefix := "--%s=" % key
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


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


func _yaw_to(from: Vector3, target: Vector3) -> float:
	return atan2(target.x - from.x, target.z - from.z)


func _apply_deterministic_settings() -> void:
	## In-memory only — never _save() (the user's settings.cfg stays untouched).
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
	if not (d.get("video") is Dictionary):
		d["video"] = {}
	var vid := d["video"] as Dictionary
	vid["quality"] = "high"
	vid["resolution_scale"] = 1.0
	vid["particles"] = 1.0
	vid["shadows"] = true
	vid["glow"] = true
	vid["max_fps"] = 0


func _setup_match() -> void:
	_supabase = root.get_node("Supabase")
	_match = root.get_node("Match")
	_match.call("clear_lobby")
	var players := {}
	players["mock-host"] = {
		"user_id": "mock-host", "display_name": "KIEPIE",
		"color": "#ff7a1a", "vehicle": "KiepieBike",
		"score": 0, "is_ready": true, "is_host": true,
	}
	for r in REMOTES:
		players[r["id"]] = {
			"user_id": r["id"], "display_name": r["name"],
			"color": r["color"], "vehicle": r["vehicle"],
			"score": 0, "is_ready": true, "is_host": false,
		}
	_match.set("players", players)
	_match.set("my_user_id", "mock-host")
	var lobby := {
		"id": "mock-lobby-showcase", "code": "SHOW01", "name": "Showcase",
		"host_id": "mock-host", "status": "playing", "winner_id": null,
		"started_at": "",
		"settings": {
			"game_mode": "battle_royale", "lap_target": 3, "kill_target": 10,
			"max_players": 8, "respawn_delay": 2.5, "match_seconds": 0,
			"damage": 30, "pickups": true, "friendly_fire": false,
		},
	}
	_match.call("apply_lobby", lobby)


func _load_arena() -> void:
	_apply_deterministic_settings()
	_scene = (load("res://scenes/Arena.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(_scene)
	current_scene = _scene
	await _wait(5)
	_bike = _scene.get_node_or_null("KiepieBike") as VehicleBody3D
	_combat = _bike.get_node_or_null("CombatController") if _bike != null else null
	_cannons = _combat.get("cannons") if _combat != null else null
	_net = _scene.get_node_or_null("ArenaNet")
	_rig = _scene.get_node_or_null("CameraRig") as Node3D
	_camera = _rig.get_node_or_null("Camera3D") as Camera3D if _rig != null else null
	if _rig != null:
		_rig.set_process(false)
		_rig.set_physics_process(false)
		_rig.set_process_unhandled_input(false)
	if _camera != null:
		_camera.current = true
	# Hide menu / help chrome so the reel shows only the in-game HUD.
	for p in HIDE_ARENA:
		var n := _scene.get_node_or_null(p)
		if n is CanvasItem:
			(n as CanvasItem).visible = false
		elif n is CanvasLayer:
			(n as CanvasLayer).visible = false
	# Marketing reels add their own captions: keep in-world FX/HUD off cleanly.
	var hud := _scene.get_node_or_null("HUD") as CanvasLayer
	if hud != null:
		hud.visible = false
	if _net != null:
		var rv: Variant = _net.get("_remote")
		if rv is Dictionary:
			_remote = rv
	if _bike != null:
		print("BIKE profile=%s remote_count=%d" % [str(_bike.get("vehicle_profile")), _remote.size()])
	if _combat != null and _combat.has_signal("died"):
		_combat.connect("died", func(killer: String) -> void:
			print("DIED frame=%d killer=%s" % [_cur_frame, killer]))


func _place_local(pos: Vector3, yaw: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	var t := Transform3D(b, Vector3(pos.x, 0.25, pos.z))
	_bike.global_transform = t
	_bike.linear_velocity = Vector3.ZERO
	_bike.angular_velocity = Vector3.ZERO
	var rid := _bike.get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)


func _select(weapon: String) -> void:
	if _cannons != null and _cannons.has_method("select_weapon"):
		_cannons.call("select_weapon", weapon)


func _send_remote_state(r: Dictionary, pos: Vector3, yaw: float, turbo: bool = false) -> void:
	var id: String = r["id"]
	var q := Quaternion(Basis(Vector3.UP, yaw))
	_tick[id] = int(_tick.get(id, 0)) + 1
	var payload := {
		"id": id, "p": [pos.x, pos.y, pos.z],
		"r": [q.x, q.y, q.z, q.w], "t": turbo, "d": false, "n": _tick[id],
	}
	_supabase.emit_signal("broadcast_received", "state", payload)


func _remote_shot(owner_id: String, weapon: String, aim_at: Vector3) -> void:
	var proxy: Node3D = _remote.get(owner_id) as Node3D
	if proxy == null or not is_instance_valid(proxy):
		return
	if bool(proxy.get("is_respawning")):
		return
	var origin: Vector3 = proxy.global_position + Vector3(0.0, 1.0, 0.0)
	var dir: Vector3 = aim_at - origin
	if dir.length() < 0.5:
		return
	if weapon != "meteor":
		dir = dir.normalized()
	_shot_serial += 1
	var payload := {
		"id": owner_id, "o": [origin.x, origin.y, origin.z],
		"d": [dir.x, dir.y, dir.z], "w": weapon, "token": "showcase-%d" % _shot_serial,
	}
	_supabase.emit_signal("broadcast_received", "shot", payload)


func _camera_set(pos: Vector3, look: Vector3, fov: float) -> void:
	_camera.global_position = pos
	_camera.look_at(look, Vector3.UP)
	_camera.fov = fov


func _apply(f: int) -> void:
	# Keep the local bike breathing for the showcase (never let a stray hit end it).
	if _combat != null:
		_combat.set("health", 100.0)
	var lp: Vector3 = _bike.global_position
	var i := 0
	for r in REMOTES:
		var pos: Vector3
		var yaw: float
		if f < P1_END:
			var a0: float = deg_to_rad(ARC_ANGLES_DEG[i])
			pos = Vector3(cos(a0) * RING_RADIUS, 0.0, sin(a0) * RING_RADIUS)
			yaw = _yaw_to(pos, Vector3(0.0, 0.0, 12.0))
		elif f < P2_END:
			var u := float(f - P1_END) / float(P2_END - P1_END)
			var a1: float = deg_to_rad(ARC_ANGLES_DEG[i]) + u * 4.4
			pos = Vector3(cos(a1) * RING_RADIUS, 0.0, sin(a1) * RING_RADIUS)
			yaw = _yaw_to(pos, Vector3(lp.x, 0.0, lp.z))
		else:
			var u2 := float(f - P2_END) / float(TOTAL_FRAMES - P2_END)
			var a2: float = deg_to_rad(ARC_ANGLES_DEG[i]) + 4.4 + u2 * 0.7
			pos = Vector3(cos(a2) * RING_RADIUS, 0.0, sin(a2) * RING_RADIUS)
			yaw = _yaw_to(pos, Vector3(lp.x, 0.0, lp.z))
		_send_remote_state(r, pos, yaw, false)
		i += 1

	# ---- camera choreography ----
	if f < P1_END:
		var u := float(f) / float(P1_END - 1)
		var e := smoothstep(0.0, 1.0, u)
		_camera_set(Vector3(0.0, 2.9 - 0.6 * e, 14.2 - 3.4 * e),
			Vector3(0.0, 1.05, 2.2), 52.0 + 4.0 * e)
	elif f < P2_END:
		var u := float(f - P1_END) / float(P2_END - P1_END)
		var ang := deg_to_rad(-38.0 + 62.0 * u)
		var radius := 10.8
		var height := 2.6 + 1.3 * sin(PI * u)
		_camera_set(Vector3(sin(ang) * radius, height, cos(ang) * radius),
			Vector3(0.0, 1.0, 0.0), 58.0)
	else:
		var u := float(f - P2_END) / float(TOTAL_FRAMES - P2_END)
		_camera_set(Vector3(5.8 - 1.4 * u, 1.55 + 0.5 * u, 7.8 - 1.0 * u),
			Vector3(lp.x * 0.4, 0.95, lp.z * 0.4 + 0.6), 56.0)


func _run() -> void:
	await process_frame
	await process_frame
	_setup_match()
	await _load_arena()
	if _bike == null or _camera == null:
		printerr("capture failed: bike/camera missing")
		quit(1)
		return
	# Lineup: local Kiepie faces the camera; remotes on the arc (state sent each frame).
	_place_local(Vector3(0.0, 0.0, 3.4), 0.0)
	await _wait(2)
	_mark("shot_start")
	print("ROSTER ", _roster_report())

	for f in range(TOTAL_FRAMES):
		_cur_frame = f
		# ---- scripted beats ----
		if f == P1_END:
			# cut: local turns to face the arena centre
			_place_local(Vector3(0.0, 0.0, 3.4), PI)
			_select("primary")
			_press("move_forward")
		if f == P1_END + 22:
			_release("move_forward")
		if f == 96:
			_press("fire")
		if f == 140:
			_release("fire")
		if f == 146:
			_select("rocket")
		if f == 152 and not _fired_local_rocket:
			_fired_local_rocket = true
			_press("fire")
		if f == 156:
			_release("fire")
		if f == 168:
			_select("primary")
			_press("fire")
		if f == 186:
			_release("fire")
		# remote primary volleys: crossfire past the local bike
		for k in range(REMOTES.size()):
			var rr: Dictionary = REMOTES[k]
			if f == 104 + 6 * k:
				_remote_shot(str(rr["id"]), "primary", _bike.global_position + Vector3(1.2 - 0.8 * k, 1.4, -3.0))
			if f == 186 + 5 * k:
				_remote_shot(str(rr["id"]), "primary", _bike.global_position + Vector3(-1.0 + 0.7 * k, 1.6, 4.5))
		if f == 160:
			_remote_shot("mate-bigben", "rocket", Vector3(-9.5, 0.4, 9.5))
		if f == 212:
			_remote_shot("mate-lea", "meteor", Vector3(8.5, 0.0, -8.0))

		_apply(f)
		await process_frame

	_release_all()
	_mark("shot_end")
	print("STATE end pos=(%.1f,%.1f,%.1f)" % [_bike.global_position.x, _bike.global_position.y, _bike.global_position.z])
	await _wait(2)
	quit(0)


func _roster_report() -> String:
	var out: Array = []
	for r in REMOTES:
		var id: String = r["id"]
		var p: Node = _remote.get(id) as Node
		if p == null:
			out.append("%s=MISSING" % id)
			continue
		var v: Variant = p.get("_assigned_vehicle")
		out.append("%s=%s" % [id, str(v)])
	return " ".join(out)
