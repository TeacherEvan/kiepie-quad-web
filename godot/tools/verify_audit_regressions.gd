extends SceneTree
## Offline regression gate for the surgical audit. Locks the four defects that
## the original 15 gates did not catch: forged authoritative state, broken
## three-stop VFX gradient, misplaced exhaust flames, malformed shot payloads,
## and the respawn_at deadline contract.
## No live backend is touched (TaloBackend is staged in memory, _channel = null).

var _fail := 0

func _check(cond: bool, label: String) -> void:
	if cond:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		_fail += 1

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	await process_frame
	var guard := load("res://tools/_gate_settings_guard.gd") as GDScript
	var cfg_snap: Dictionary = guard.call("backup", root)
	await _state_spoof()
	await _net_security_and_roster()
	await _join_allowlist_and_channel_guards()
	_gradient_stops()
	_exhaust_axis()
	_malformed_shot()
	_respawn_deadline()
	_stale_leave_lobby_protection()
	await _phase1_audit_regressions()
	await _phase2_audit_regressions()
	guard.call("restore", root, cfg_snap)
	print("AUDIT REGRESSIONS: %d failure(s)" % _fail)
	quit(1 if _fail > 0 else 0)


## P0-1 (join allowlist) + P1-3 (channel-active guard on join/bike_state).
func _join_allowlist_and_channel_guards() -> void:
	# 1. Matching-alias "join" must not inject laps/kills/score/readiness —
	#    join rows are an explicit allowlist; forged values default to 0/false.
	var b: Node = (load("res://src/net/TaloBackend.gd") as GDScript).new()
	root.add_child(b)
	b.set("is_ready", true)
	b.set("user_id", "2")
	b.set("_lobby", {"id": "1", "host_id": "2", "status": "playing", "settings": {}})
	b.set("_roster", {"2": {"user_id": "2", "score": 0, "is_ready": false}})
	b.set("_channel_id", 1)
	b.set("_channel", null)
	var forged := JSON.stringify({"v": "3", "k": "join", "p": {
			"user_id": "2", "display_name": "RIDER", "color": "#00ff00",
			"laps": 99, "kills": 99, "score": 99, "is_ready": true}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": forged})
	var row1: Dictionary = b.get("_roster")["2"] as Dictionary
	_check(int(row1.get("laps", -1)) == 0 and int(row1.get("kills", -1)) == 0
			and int(row1.get("score", -1)) == 0 and not bool(row1.get("is_ready", true)),
			"P0-1: forged join from matching alias cannot inject laps/kills/score/readiness")
	# 2. Re-joining an existing peer omitting laps/kills preserves trusted state.
	var r2: Dictionary = b.get("_roster")["2"] as Dictionary
	r2["laps"] = 2
	r2["kills"] = 3
	r2["score"] = 2
	var join2 := JSON.stringify({"v": "3", "k": "join", "p": {"user_id": "2", "display_name": "RIDER"}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": join2})
	var row2: Dictionary = b.get("_roster")["2"] as Dictionary
	_check(int(row2.get("laps", -1)) == 2 and int(row2.get("kills", -1)) == 3
			and int(row2.get("score", -1)) == 2,
			"P0-1: join omitting laps/kills preserves trusted roster state (laps=2 kills=3 score=2)")
	# 3. After leave_lobby_channel (_channel_id == -1), live join/bike_state
	#    frames are dropped: roster stays empty, zero signals emitted.
	var sig := [0]
	b.connect("broadcast_received", func(_e: String, _p: Variant) -> void: sig[0] += 1)
	b.leave_lobby_channel()
	var join3 := JSON.stringify({"v": "3", "k": "join", "p": {"user_id": "2", "display_name": "RIDER"}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": join3})
	_check(b.get("_roster").is_empty() and sig[0] == 0,
			"P1-3: join dropped after leave_lobby_channel (roster empty, 0 signals)")
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": JSON.stringify({"v": "3", "k": "bike_state", "p": {}})})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": JSON.stringify({"v": "3", "k": "shot", "p": {"id": "2"}})})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": JSON.stringify({"v": "3", "k": "hurt", "p": {"victim": "2", "amount": 30}})})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": JSON.stringify({"v": "3", "k": "kill", "p": {"victim": "2", "killer": "1"}})})
	_check(b.get("_roster").is_empty() and sig[0] == 0,
			"P1-3: bike_state/shot/hurt/kill dropped after leave_lobby_channel (roster empty, 0 signals)")
	b.free()

func _state_spoof() -> void:
	var b: Node = (load("res://src/net/TaloBackend.gd") as GDScript).new()
	root.add_child(b)
	b.set("is_ready", true)
	b.set("user_id", "1")
	b.set("_lobby", {"id": "1", "host_id": "1", "status": "playing", "settings": {}})
	b.set("_roster", {"1": {"user_id": "1", "score": 0},
			"2": {"user_id": "2", "score": 0}})
	b.set("_channel_id", 1)
	b.set("_channel", null)
	var forged := JSON.stringify({"v": "3", "k": "state", "p": {
		"lobby": {"status": "finished", "winner_id": "2"},
		"roster": {"2": {"user_id": "2", "score": 999}}}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 999}, "message": forged})
	var lobby: Dictionary = b.get("_lobby")
	var roster: Dictionary = b.get("_roster")
	_check(str(lobby.get("status", "")) == "playing" and
			int((roster["2"] as Dictionary).get("score", 0)) == 0,
			"guest cannot forge authoritative state")
	# P1-1: host ignores its own stale state echo; guest applies monotonic host state
	var host_echo := JSON.stringify({"v": "3", "k": "state", "p": {
		"seq": 1,
		"lobby": {"status": "playing", "settings": {}},
		"roster": {"2": {"user_id": "2", "score": 99}}}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 1}, "message": host_echo})
	var roster_host: Dictionary = b.get("_roster")
	_check(int((roster_host["2"] as Dictionary).get("score", 0)) == 0,
			"P1-1: host ignores its own echoed state frame")

	b.set("user_id", "2")
	var auth := JSON.stringify({"v": "3", "k": "state", "p": {
		"seq": 2,
		"lobby": {"status": "playing", "settings": {}},
		"roster": {"2": {"user_id": "2", "score": 7}}}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 1}, "message": auth})
	var roster2: Dictionary = b.get("_roster")
	_check(int((roster2["2"] as Dictionary).get("score", 0)) == 7,
			"authentic host state is applied on guest (positive control)")
	var stale_seq := JSON.stringify({"v": "3", "k": "state", "p": {
		"seq": 1,
		"lobby": {"status": "playing", "settings": {}},
		"roster": {"2": {"user_id": "2", "score": 1}}}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 1}, "message": stale_seq})
	var roster2_after: Dictionary = b.get("_roster")
	_check(int((roster2_after["2"] as Dictionary).get("score", 0)) == 7,
			"P1-1: guest drops out-of-order host state (seq 1 <= 2)")
	b.set("user_id", "1")
	# forged join: payload names a user_id that is not the sender's alias
	var forged_join := JSON.stringify({"v": "3", "k": "join", "p": {
		"user_id": "999", "display_name": "forger", "color": "#ff0000", "score": 9999}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 7}, "message": forged_join})
	var roster3: Dictionary = b.get("_roster")
	_check(not roster3.has("999"), "forged join from another alias is rejected")
	b.free()

func _net_security_and_roster() -> void:
	var b: Node = (load("res://src/net/TaloBackend.gd") as GDScript).new()
	root.add_child(b)
	b.set("is_ready", true)
	b.set("user_id", "1")
	b.set("_lobby", {"id": "1", "host_id": "1", "status": "playing", "settings": {}})
	b.set("_roster", {
		"1": {"user_id": "1", "score": 0, "is_ready": false},
		"2": {"user_id": "2", "score": 0, "is_ready": false},
		"3": {"user_id": "3", "score": 0, "is_ready": false},
	})
	b.set("_channel_id", 1)
	b.set("_channel", null)

	var relayed: Array = []
	b.connect("broadcast_received", func(ev: String, pay: Variant) -> void:
		relayed.append([ev, pay]))
	var pg_events: Array = []
	b.connect("postgres_change", func(d: Dictionary) -> void:
		pg_events.append(d))

	# F-01: guest cannot forge lobby_update; host lobby_update is relayed
	var forged_lu := JSON.stringify({"v": "3", "k": "lobby_update", "p": {
		"lobby": {"status": "finished", "winner_id": "2", "host_id": "2"}}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": forged_lu})
	_check(relayed.is_empty(), "F-01: guest forged lobby_update is dropped")
	var host_lu := JSON.stringify({"v": "3", "k": "lobby_update", "p": {
		"lobby": {"status": "playing", "host_id": "1"}}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 1}, "message": host_lu})
	_check(relayed.size() == 1 and str(relayed[0][0]) == "lobby_update",
			"F-01: authentic host lobby_update is relayed (positive control)")
	relayed.clear()

	# F-03: non-victim cannot spoof kill; victim's own kill is relayed
	var spoof_kill := JSON.stringify({"v": "3", "k": "kill", "p": {
		"killer": "1", "victim": "2", "token": "forged-tok"}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 3}, "message": spoof_kill})
	_check(relayed.is_empty(), "F-03: third-party spoofed kill broadcast is dropped")
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": spoof_kill})
	_check(relayed.size() == 1 and str(relayed[0][0]) == "kill",
			"F-03: victim-authored kill broadcast is relayed (positive control)")
	relayed.clear()

	# F-05: ready_request with missing playerAlias or mismatched alias is dropped
	var ready_msg := JSON.stringify({"v": "3", "k": "ready_request", "p": {
		"user_id": "2", "ready": true}})
	await b.call("_on_socket_message", "v1.channels.message", {"message": ready_msg})
	var r_after_empty: Dictionary = b.get("_roster")
	_check(not bool((r_after_empty["2"] as Dictionary).get("is_ready", false)),
			"F-05: ready_request with missing playerAlias is rejected")
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 3}, "message": ready_msg})
	var r_after_mismatch: Dictionary = b.get("_roster")
	_check(not bool((r_after_mismatch["2"] as Dictionary).get("is_ready", false)),
			"F-05: ready_request from mismatched alias is rejected")
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 2}, "message": ready_msg})
	var r_after_auth: Dictionary = b.get("_roster")
	_check(bool((r_after_auth["2"] as Dictionary).get("is_ready", false)),
			"F-05: authentic ready_request toggles is_ready (positive control)")

	# F-04: peer leave emits SYNC without departed uid and MatchState erases it
	var m: Node = root.get_node("Match")
	var prev_lobby: Dictionary = (m.get("lobby") as Dictionary).duplicate(true)
	var prev_players: Dictionary = (m.get("players") as Dictionary).duplicate(true)
	m.set("lobby", {"id": "1", "host_id": "1", "status": "waiting", "settings": {}})
	m.set("players", {
		"1": {"user_id": "1", "score": 0},
		"2": {"user_id": "2", "score": 0},
		"3": {"user_id": "3", "score": 0},
	})
	pg_events.clear()
	var leave_msg := JSON.stringify({"v": "3", "k": "leave", "p": {"user_id": "3"}})
	await b.call("_on_socket_message", "v1.channels.message",
			{"playerAlias": {"id": 3}, "message": leave_msg})
	for ev in pg_events:
		m.call("_on_pg_change", ev)
	var m_players: Dictionary = m.get("players")
	_check(not m_players.has("3") and m_players.has("1") and m_players.has("2"),
			"F-04: departed peer is removed from Match.players via roster SYNC")
	m.call("_on_pg_change", {"table": "lobby_players", "type": "DELETE", "record": {"user_id": "2"}})
	var m_players2: Dictionary = m.get("players")
	_check(not m_players2.has("2") and m_players2.has("1"),
			"F-04: MatchState._on_pg_change handles DELETE for lobby_players")
	m.call("set_lobby", {
		"lobby": {"id": "2", "host_id": "9", "status": "waiting", "settings": {}},
		"player": {"user_id": "9", "score": 0},
	})
	var m_players3: Dictionary = m.get("players")
	_check(not m_players3.has("1") and m_players3.has("9"),
			"F-04: MatchState.set_lobby clears prior players when switching lobby IDs")
	# P1-2: Lobby.leave() bumps _session_gen even when current_lobby_id == ""
	var lobby_node: Node = root.get_node_or_null("Lobby")
	if lobby_node != null:
		lobby_node.set("current_lobby_id", "")
		var gen_before := int(lobby_node.get("_session_gen"))
		lobby_node.call("leave")
		var gen_after := int(lobby_node.get("_session_gen"))
		_check(gen_after > gen_before, "P1-2: Lobby.leave() increments _session_gen even when current_lobby_id is empty")
		var ghost_ok: bool = await lobby_node.call("_enter_if_current", gen_before, {"lobby": {"id": "ghost-1"}})
		_check(not ghost_ok and str(lobby_node.get("current_lobby_id")) == "",
				"P1-2: stale in-flight join/create is rejected without entering ghost lobby")
	# P2-1: host join omitting "vehicle" preserves existing "AstonMartin" preference
	b.set("_roster", {"2": {"user_id": "2", "vehicle": "AstonMartin", "score": 0}})
	await b.call("_on_socket_message", "v1.channels.message", {
		"playerAlias": {"id": 2},
		"message": JSON.stringify({"v": "3", "k": "join", "p": {"user_id": "2", "display_name": "RIDER"}}),
	})
	var row_veh: Dictionary = b.get("_roster")["2"] as Dictionary
	_check(str(row_veh.get("vehicle", "")) == "AstonMartin",
			"P2-1: join omitting vehicle preserves existing AstonMartin preference")
	m.set("lobby", prev_lobby)
	m.set("players", prev_players)
	b.free()

func _gradient_stops() -> void:
	var vf: GDScript = load("res://src/game/VfxFactory.gd")
	var tex: GradientTexture1D = vf.call("_ramp", [
			Color(1, 1, 1, 1), Color(1, 0.5, 0.1, 0.7), Color(1, 0.2, 0, 0)])
	_check(tex.gradient.get_point_count() == 3,
			"three-stop VFX ramp keeps all three gradient points")
	_check(is_equal_approx(tex.gradient.get_offset(2), 1.0),
			"VFX ramp ends at offset 1.0 (transparent fade preserved)")

func _exhaust_axis() -> void:
	var bike := (load("res://scenes/KiepieBike.tscn") as PackedScene).instantiate()
	root.add_child(bike)
	bike.call("_build_flames")
	var fx := bike.get_node_or_null("ExhaustFlames") as GPUParticles3D
	var tip := bike.get_node_or_null("Model/Bike_Root/Silencer_Tip") as Node3D
	if fx != null and tip != null:
		var dir: Vector3 = (fx.process_material as ParticleProcessMaterial).direction
		_check(fx.position.z < 0.0 and dir.z < 0.0,
				"turbo flames sit at the rear and point backwards")
	else:
		_check(false, "exhaust flame / silencer nodes exist")
	bike.free()

func _malformed_shot() -> void:
	var net := Node3D.new()
	net.set_script(load("res://src/game/ArenaNet.gd"))
	root.add_child(net)
	var before := net.get_child_count()
	net.call("_spawn_remote_shot", {"id": "enemy", "o": [1], "d": [1, 0, 0], "token": "t"})
	_check(net.get_child_count() == before, "short shot arrays are rejected without a projectile")
	net.free()

func _respawn_deadline() -> void:
	var m: Node = root.get_node("Match")
	var future := Time.get_datetime_dict_from_unix_time(
			int(Time.get_unix_time_from_system()) + 10)
	var iso := "%04d-%02d-%02d %02d:%02d:%02dZ" % [future["year"], future["month"],
			future["day"], future["hour"], future["minute"], future["second"]]
	m.set("players", {"ghost": {"user_id": "ghost", "respawn_at": iso}})
	_check(bool(m.call("is_respawning", "ghost")),
			"respawn_at is read as a future deadline")
	var past := Time.get_datetime_dict_from_unix_time(
			int(Time.get_unix_time_from_system()) - 10)
	var past_iso := "%04d-%02d-%02d %02d:%02d:%02dZ" % [past["year"], past["month"],
			past["day"], past["hour"], past["minute"], past["second"]]
	m.set("players", {"ghost": {"user_id": "ghost", "respawn_at": past_iso}})
	_check(not bool(m.call("is_respawning", "ghost")),
			"respawn_at in the past is not respawning")
	m.set("players", {"ghost": {"user_id": "ghost", "respawn_at": ""}})
	_check(not bool(m.call("is_respawning", "ghost")),
			"empty respawn_at is not respawning")

func _stale_leave_lobby_protection() -> void:
	var tb := (load("res://src/net/TaloBackend.gd") as GDScript).new() as Node
	root.add_child(tb)
	tb.set("_channel_id", 999)
	tb.set("_lobby", {"id": "999", "host_id": "1"})
	tb.call("_leave_lobby", {"p_expected_lobby_id": 123})
	_check(int(tb.get("_channel_id")) == 999 and str((tb.get("_lobby") as Dictionary).get("id", "")) == "999",
			"P1-2: stale _leave_lobby(expected=123) does not wipe active lobby 999")
	tb.free()

	# P1-3: MatchState.set_lobby clears stale players when lobby id changes
	var m := root.get_node_or_null("Match")
	if m != null:
		var prev_lobby: Dictionary = (m.get("lobby") as Dictionary).duplicate(true)
		var prev_players: Dictionary = (m.get("players") as Dictionary).duplicate(true)
		m.set("lobby", {"id": "old-lobby"})
		m.set("players", {"stale-peer": {"user_id": "stale-peer"}})
		m.call("set_lobby", {"lobby": {"id": "new-lobby", "status": "waiting"}})
		_check(not (m.get("players") as Dictionary).has("stale-peer"),
				"P1-3: MatchState.set_lobby clears stale players on lobby id swap")
		m.set("lobby", prev_lobby)
		m.set("players", prev_players)


func _phase1_audit_regressions() -> void:
	# P1-1: leave_lobby_channel(false) preserves _join_gen while leave_lobby_channel() increments it
	var tb := (load("res://src/net/TaloBackend.gd") as GDScript).new() as Node
	root.add_child(tb)
	var jg0 := int(tb.get("_join_gen"))
	tb.leave_lobby_channel(false)
	_check(int(tb.get("_join_gen")) == jg0, "P1-1: leave_lobby_channel(false) preserves _join_gen")
	tb.leave_lobby_channel()
	_check(int(tb.get("_join_gen")) == jg0 + 1, "P1-1: leave_lobby_channel increments _join_gen")
	tb.free()

	# P1-2: VfxFactory 4-arg particle_explosion does not spawn delayed Wilson ring; 3-arg dust_ring scales < 6.0 at 0.35 s
	var vf := load("res://src/game/VfxFactory.gd") as GDScript
	var fx_h := Node3D.new()
	root.add_child(fx_h)
	vf.particle_explosion(fx_h, Vector3.ZERO, Color.ORANGE, 1.0)
	await create_timer(0.15).timeout
	var expl := fx_h.get_node_or_null("Explosion")
	var rings := 0
	if expl != null:
		for c in expl.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).mesh is QuadMesh:
				rings += 1
	_check(rings <= 4, "P1-2: 4-arg VfxFactory.particle_explosion does not trigger delayed mushroom Wilson ring (quads=%d)" % rings)
	vf.dust_ring(fx_h, Vector3.ZERO, 1.0)
	var ring_node: MeshInstance3D = null
	for c in fx_h.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is QuadMesh:
			ring_node = c as MeshInstance3D
	await create_timer(0.35).timeout
	var ring_scale := ring_node.scale.x if is_instance_valid(ring_node) else 0.0
	_check(ring_scale > 0.0 and ring_scale < 6.0, "P1-2: 3-arg VfxFactory.dust_ring uses 5.0 default, not 24 (scale=%.2f)" % ring_scale)
	fx_h.free()

	# P1-4: finished lobby drops _spawn_remote_shot
	var m := root.get_node("Match")
	var prev_l: Dictionary = (m.get("lobby") as Dictionary).duplicate(true)
	m.set("lobby", {"id": "1", "status": "finished"})
	var net := Node3D.new()
	net.set_script(load("res://src/game/ArenaNet.gd"))
	root.add_child(net)
	var before := net.get_child_count()
	net.call("_spawn_remote_shot", {"id": "enemy", "o": [0, 0, 0], "d": [0, 0, 1], "token": "t"})
	_check(net.get_child_count() == before, "P1-4: finished lobby drops _spawn_remote_shot")
	net.free()
	m.set("lobby", prev_l)

	# P2-2: Projectile / BananaProjectile / RocketProjectile mark NAN/0 speed inert
	for ppath in ["res://src/game/Projectile.gd", "res://src/game/BananaProjectile.gd", "res://src/game/RocketProjectile.gd"]:
		var pn := Node3D.new()
		pn.set_script(load(ppath))
		root.add_child(pn)
		pn.call("setup", "u1", null, Vector3.ZERO, Vector3.FORWARD, NAN, 10.0, "t", Color.WHITE)
		_check(bool(pn.get("_inert")), "P2-2: %s marks NAN speed inert" % ppath.get_file())
		pn.free()

	# P2-4: NetworkedBike.apply_state rejects out-of-bounds 1e30
	var nb := (load("res://src/game/NetworkedBike.gd") as GDScript).new() as StaticBody3D
	root.add_child(nb)
	nb.call("apply_state", {"n": 1, "p": [0.0, 0.0, 0.0], "r": [0.0, 0.0, 0.0, 1.0]})
	nb.call("apply_state", {"n": 2, "p": [1e30, 0.0, 0.0]})
	_check((nb.get("_target_pos") as Vector3).length() < 1.0, "P2-4: NetworkedBike.apply_state rejects 1e30 position")
	nb.free()

	# P1-3: MatchHud._name_for("hazard-pit") == "MOLTEN PIT"
	var mh := CanvasLayer.new()
	mh.set_script(load("res://src/ui/MatchHud.gd"))
	root.add_child(mh)
	_check(str(mh.call("_name_for", "hazard-pit")) == "MOLTEN PIT", "P1-3: MatchHud formats hazard-pit as MOLTEN PIT")
	mh.free()

	# P2-1: VfxHeavy._build_death_wreck spawns 0 GPUParticles3D at particles=0.0
	var settings := root.get_node("Settings")
	var cfg: Dictionary = (settings.get("data") as Dictionary).duplicate(true)
	var vid: Dictionary = (cfg.get("video", {}) as Dictionary).duplicate(true)
	vid["particles"] = 0.0
	cfg["video"] = vid
	settings.set("data", cfg)
	var vh := load("res://src/game/VfxHeavy.gd") as GDScript
	var wreck_holder := Node3D.new()
	root.add_child(wreck_holder)
	vh.call("dramatic_death_explosion", wreck_holder, Vector3.ZERO, Basis.IDENTITY, Color.ORANGE, false, "bike")
	var wreck_parts := wreck_holder.find_children("*", "GPUParticles3D", true, false).size()
	_check(wreck_parts == 0, "P2-1: dramatic_death_explosion spawns 0 GPUParticles3D at particles=0.0")
	wreck_holder.free()
	vid["particles"] = 1.0
	cfg["video"] = vid
	settings.set("data", cfg)


func _phase2_audit_regressions() -> void:
	# 1. DestructibleObstacle respawns on top of layer-1 Ground StaticBody3D and resets timer wait_time
	var holder := Node3D.new()
	holder.name = "Phase2ObsHolder"
	root.add_child(holder)
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = 1
	ground.position = Vector3(0.0, -0.5, 0.0)
	var gcol := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(20.0, 1.0, 20.0)
	gcol.shape = gbox
	ground.add_child(gcol)
	holder.add_child(ground)

	var obs := StaticBody3D.new()
	obs.set_script(load("res://src/DestructibleObstacle.gd"))
	obs.set("spawn_debris", false)
	var ocol := CollisionShape3D.new()
	var obox := BoxShape3D.new()
	obox.size = Vector3(1.0, 1.0, 1.0)
	ocol.shape = obox
	ocol.position = Vector3(0.0, 0.5, 0.0)
	obs.add_child(ocol)
	holder.add_child(obs)
	await physics_frame
	await process_frame

	obs.call("smash")
	obs.call("_on_respawn_timeout")
	_check(bool(obs.get("_intact")),
			"DestructibleObstacle respawns cleanly on layer-1 Ground StaticBody3D")

	# Now overlap a bike and confirm deferral sets 2s, then re-smash resets wait_time to 60s
	var blocker := StaticBody3D.new()
	blocker.add_to_group("bike")
	blocker.collision_layer = 1
	var bcol := CollisionShape3D.new()
	var bbox := BoxShape3D.new()
	bbox.size = Vector3(1.5, 1.5, 1.5)
	bcol.shape = bbox
	blocker.add_child(bcol)
	blocker.position = Vector3(0.0, 0.5, 0.0)
	holder.add_child(blocker)
	await physics_frame
	obs.call("smash")
	obs.call("_on_respawn_timeout")
	var rt := obs.get("_respawn_timer") as Timer
	_check(not bool(obs.get("_intact")) and rt != null and is_equal_approx(rt.wait_time, 2.0),
			"DestructibleObstacle defers respawn to 2.0s when a bike overlaps")
	blocker.queue_free()
	await physics_frame
	obs.set("_intact", true)
	obs.call("smash")
	_check(rt != null and is_equal_approx(rt.wait_time, 60.0),
			"DestructibleObstacle resets wait_time to 60.0s on subsequent smash")
	holder.queue_free()
	await process_frame

	# 2. MatchHud Announce full-width span, HitMarker pivot, and narrow Scoreboard top clearance
	var mh := CanvasLayer.new()
	mh.set_script(load("res://src/ui/MatchHud.gd"))
	var sb_panel := Control.new()
	sb_panel.name = "Scoreboard"
	mh.add_child(sb_panel)
	root.add_child(mh)
	await process_frame
	var ann := mh.get("_announce_label") as Label
	var hm := mh.get("_hitmarker") as Label
	_check(ann != null and is_equal_approx(ann.anchor_left, 0.0) and is_equal_approx(ann.anchor_right, 1.0),
			"MatchHud Announce spans full viewport width (centered)")
	_check(hm != null and hm.pivot_offset == Vector2(15.0, 15.0),
			"MatchHud HitMarker scales around centered pivot (15, 15)")
	mh.queue_free()
	await process_frame

	# 3. DeathRace HorizonSkirt clears Ground (no coplanar y=0 z-fighting) & TestRide cones sit at y=0
	var dr_ps := load("res://scenes/DeathRace.tscn") as PackedScene
	if dr_ps != null:
		var dr := dr_ps.instantiate() as Node3D
		var skirt := dr.get_node_or_null("HorizonSkirt") as MeshInstance3D
		_check(skirt != null and skirt.position.y + 0.1 <= -0.10,
				"DeathRace HorizonSkirt top clears Ground y=0.0 (y=%.2f)" % (skirt.position.y + 0.1 if skirt else 0.0))
		dr.free()

	var tr_ps := load("res://scenes/TestRide.tscn") as PackedScene
	if tr_ps != null:
		var tr := tr_ps.instantiate() as Node3D
		var c0 := tr.get_node_or_null("Cone0") as Node3D
		var cs0 := tr.get_node_or_null("ConeSlalom0") as Node3D
		_check(c0 != null and is_equal_approx(c0.position.y, 0.0) and cs0 != null and is_equal_approx(cs0.position.y, 0.0),
				"TestRide ring and slalom cones rest on ground y=0.0")
		tr.free()

	# 4. Offline weapon firing works with zero backend connection (practice_mode=true)
	var sb := root.get_node("Supabase")
	var prev_ready := bool(sb.get("is_ready"))
	var prev_mock := bool(sb.get("use_mock"))
	sb.set("is_ready", false)
	sb.set("use_mock", false)
	var off_holder := Node3D.new()
	off_holder.name = "OfflineFireHolder"
	root.add_child(off_holder)
	var off_bike := Node3D.new()
	off_bike.position = Vector3(0.0, 0.5, 0.0)
	off_holder.add_child(off_bike)
	var off_combat := Node3D.new()
	off_combat.set_script(load("res://src/game/CombatController.gd"))
	off_combat.set("practice_mode", true)
	off_bike.add_child(off_combat)
	var off_cannons := Node3D.new()
	off_cannons.set_script(load("res://src/game/SideCannons.gd"))
	off_combat.add_child(off_cannons)
	off_cannons.call("setup", off_bike, "offline-rider", Callable(), Color.ORANGE, "bike")
	var off_tokens: Array[String] = []
	off_cannons.connect("fired", func(tok: String) -> void: off_tokens.append(tok))
	off_cannons.call("fire")
	await process_frame
	_check(off_tokens.size() == 1 and off_tokens[0].begins_with("offline-shot-"),
			"Practice weapons fire offline without backend connection (%s)" % str(off_tokens))
	off_holder.queue_free()
	await process_frame
	sb.set("is_ready", prev_ready)
	sb.set("use_mock", prev_mock)

	# 5. Offline Solo Arena flag & MainMenu offline/install controls
	var net_gd := load("res://src/game/ArenaNet.gd") as GDScript
	net_gd.set("solo_offline", true)
	var arena_ps := load("res://scenes/Arena.tscn") as PackedScene
	if arena_ps != null:
		var arena := arena_ps.instantiate() as Node3D
		root.add_child(arena)
		await process_frame
		var abike_cc := arena.get_node_or_null("KiepieBike/CombatController")
		_check(not bool(net_gd.get("solo_offline")) and abike_cc != null and bool(abike_cc.get("practice_mode")),
				"ArenaNet.solo_offline enables offline practice_mode in Arena and resets flag")
		arena.queue_free()
		await process_frame

	var mm_ps := load("res://scenes/MainMenu.tscn") as PackedScene
	if mm_ps != null:
		var mm := mm_ps.instantiate() as Control
		root.add_child(mm)
		await process_frame
		var btn_solo := mm.get_node_or_null("WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow/VBox/BtnSoloArena") as Button
		var btn_inst := mm.get_node_or_null("WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnInstall") as Button
		_check(btn_solo != null and btn_solo.focus_mode == Control.FOCUS_ALL and btn_solo.visible,
				"MainMenu exposes BtnSoloArena for offline Battle Royale play")
		_check(btn_inst != null and btn_inst.focus_mode == Control.FOCUS_ALL and not btn_inst.visible,
				"MainMenu BtnInstall exists with FOCUS_ALL and starts hidden outside Web")
		mm.queue_free()
		await process_frame
