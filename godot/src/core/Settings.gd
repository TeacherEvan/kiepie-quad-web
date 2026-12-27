extends Node
## Persistent client settings for Kiepie Quad.
## Autoload name: Settings. Backed by user://settings.cfg with a versioned
## schema so future keys can be added without wiping a player's choices.

signal changed(section: String, key: String, value: Variant)

const PATH := "user://settings.cfg"
const VERSION := 3
## Mobile WebGL2 frame cap. Locked below the 60 Hz physics step so a VRR
## 90/120 Hz phone display cannot push the render loop into half-step drift.
const MOBILE_MAX_FPS := 50

const DEFAULTS := {
	"meta": {"version": VERSION},
	"video": {
		"quality": "auto",          # auto / low / medium / high
		"resolution_scale": 1.0,
		"shadows": true,
		"particles": 1.0,           # multiplier consumed by VfxFactory
		"glow": true,
		"fullscreen": true,
		"fov": 62.0,
		"show_fps": false,
		"max_fps": 0,               # 0 = unlimited, 30/50/60 = capped
	},
	"audio": {
		"master": 0.9,
		"sfx": 0.9,
		"engine": 0.7,
		"ui": 0.6,
		"muted": false,
	},
	"controls": {
		"dodge_size": 1.0,          # scales the right drive pad (fire/dodge zones)
		"steer_sensitivity": 1.0,
		"touch_force": false,
		"flip_controls": false,     # swap left/right pad roles (gas/steer <-> fire/dodge)
	},
	"gameplay": {
		"display_name": "RIDER",
		"color": "#ff7a1a",
		"vehicle": "auto",
		"screen_shake": 1.0,
		"reduced_motion": false,
		"kill_feed": true,
	},
	"network": {
		"auto_join": true,
	},
}

const QUALITY_PRESETS := {
	"auto": {"resolution_scale": 1.0, "shadows": true, "particles": 1.0, "glow": true},
	"low": {"resolution_scale": 0.72, "shadows": false, "particles": 0.45, "glow": false},
	"medium": {"resolution_scale": 0.85, "shadows": true, "particles": 0.75, "glow": true},
	"high": {"resolution_scale": 1.0, "shadows": true, "particles": 1.0, "glow": true},
}

var data: Dictionary = {}
var _cfg := ConfigFile.new()
## Result of the last settings.cfg write. Entitlement persistence checks this
## so a rejected write (full disk / Web quota) is not mistaken for a save.
var last_save_ok := true
var _web_back_installed := false
var _back_poll_accum := 0.0
var _scale_pending := false
var _scale_boot_retries := 0
## Cached once at boot: the display/feature probes below are comparatively
## expensive and KiepieBike queries effective_max_fps() every physics tick.
var _mobile_web_cached := false


func _ready() -> void:
	_mobile_web_cached = _compute_mobile_web()
	_ensure_audio_buses()
	_load()
	apply_all()
	var tree := get_tree()
	if tree != null:
		# Let sub-screens handle mobile hardware/browser Back without closing the app.
		tree.set_quit_on_go_back(false)
		# The Glow & Shadows toggles wire dynamically to every scene that enters the tree.
		tree.node_added.connect(_on_node_added)
		tree.root.size_changed.connect(_sync_mobile_scale)
	_install_web_back_bridge()
	call_deferred("_apply_video_to_tree")
	call_deferred("_sync_mobile_scale")


func _compute_mobile_web() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	return OS.has_feature("web") and (
		DisplayServer.is_touchscreen_available()
		or OS.has_feature("web_android")
		or OS.has_feature("web_ios")
		or OS.has_feature("mobile")
	)


func _is_mobile_web() -> bool:
	return _mobile_web_cached


func _is_mobile_auto() -> bool:
	if not _is_mobile_web():
		return false
	return str(get_value("video", "quality", "auto")) == "auto"


func effective_resolution_scale() -> float:
	# Never allocate a sub-1.0 offscreen 3D FBO on mobile WebGL2: Godot 4.3
	# gl_compatibility drops 3D geometry (sky-only) on Mali/Adreno/WebKit when
	# scaling_3d_scale != 1.0 across viewport/fullscreen resizes or 60fps swaps.
	if _is_mobile_web():
		return 1.0
	var raw := float(get_value("video", "resolution_scale", 1.0))
	return clampf(raw, 0.5, 1.0) if is_finite(raw) else 1.0


func effective_shadows() -> bool:
	var on := bool(get_value("video", "shadows", true))
	return false if _is_mobile_auto() else on


func effective_glow() -> bool:
	# Disable HDR RGBA16F glow FBO on mobile WebGL2 regardless of preset to
	# prevent gl_compatibility mobile FBO invalidation leaving only sky + HUD.
	if _is_mobile_web():
		return false
	return bool(get_value("video", "glow", true))


func _install_web_back_bridge() -> void:
	if _web_back_installed or DisplayServer.get_name() == "headless":
		return
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	_web_back_installed = true
	JavaScriptBridge.eval("""
(() => {
  if (window.__kiepieBackInstalled) return;
  window.__kiepieBackInstalled = true;
  window.__kiepieBackArmed = false;
  window.__kiepieBackPending = false;
  window.__kiepieArmBack = () => {
    if (!window.__kiepieBackArmed && window.history && window.history.pushState) {
      try {
        window.history.pushState({ kiepieSubscreen: true }, '');
        window.__kiepieBackArmed = true;
      } catch (_) {}
    }
  };
  window.__kiepieDisarmBack = () => {
    window.__kiepieBackArmed = false;
  };
  window.addEventListener('popstate', () => {
    if (window.__kiepieVk && typeof window.__kiepieVk.isOpen === 'function' && window.__kiepieVk.isOpen()) {
      if (typeof window.__kiepieVk.close === 'function') window.__kiepieVk.close();
      window.__kiepieBackArmed = false;
      window.__kiepieArmBack();
      return;
    }
    if (window.__kiepieBackArmed) {
      window.__kiepieBackArmed = false;
      window.__kiepieBackPending = true;
    }
  });
})();
""", true)


func sync_back_handler() -> void:
	## Arms the browser history guard whenever a sub-screen (Lobby/Settings/TestRide/Arena)
	## is active so mobile edge-swipe / hardware Back returns to MainMenu instead of leaving the page.
	if not _web_back_installed or not Engine.has_singleton("JavaScriptBridge"):
		return
	var tree := get_tree()
	var has_handler := tree != null and not tree.get_nodes_in_group("back_handler").is_empty()
	if has_handler:
		JavaScriptBridge.eval("window.__kiepieArmBack && window.__kiepieArmBack();", true)
	else:
		JavaScriptBridge.eval("window.__kiepieDisarmBack && window.__kiepieDisarmBack();", true)


func _process(delta: float) -> void:
	if not _web_back_installed or not Engine.has_singleton("JavaScriptBridge"):
		return
	# Poll the browser back-button bridge at 4 Hz, not every frame — each JS
	# bridge crossing is synchronous and competes with the render loop on Web.
	_back_poll_accum += delta
	if _back_poll_accum < 0.25:
		return
	_back_poll_accum = 0.0
	var pending := bool(JavaScriptBridge.eval("!!window.__kiepieBackPending", true))
	if pending:
		JavaScriptBridge.eval("window.__kiepieBackPending = false;", true)
		_trigger_back_handler()


func _notification(what: int) -> void:
	if what == Node.NOTIFICATION_WM_GO_BACK_REQUEST:
		_trigger_back_handler()


func _trigger_back_handler() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var handlers := tree.get_nodes_in_group("back_handler")
	for i in range(handlers.size() - 1, -1, -1):
		var h := handlers[i]
		if is_instance_valid(h) and h.has_method("_on_back_requested"):
			h.call("_on_back_requested")
			return


func _sync_mobile_scale() -> void:
	# Coalesce drag-resize storms into one sync per 100 ms window. On Web this
	# path makes a synchronous JS-bridge call (devicePixelRatio), so it must not
	# run per resize event.
	if _scale_pending:
		return
	var tree := get_tree()
	if tree == null:
		return
	_scale_pending = true
	var timer := tree.create_timer(0.1)
	timer.timeout.connect(func() -> void:
		_scale_pending = false
		if is_instance_valid(self) and is_inside_tree():
			_sync_mobile_scale_now())


func _sync_mobile_scale_now() -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree() or get_tree() == null:
		return
	var win := get_tree().root
	if win == null:
		return
	var px := Vector2(DisplayServer.window_get_size())
	if px.x <= 0.0 or px.y <= 0.0:
		return
	# On Web boot, the canvas can momentarily report HTML's default 300x150
	# before Godot's resize pass; defer rather than latching a 4.5x scale factor.
	if OS.has_feature("web") and (px.x <= 320.0 or px.y <= 200.0) and _scale_boot_retries < 8:
		_scale_boot_retries += 1
		_sync_mobile_scale()
		return
	_scale_boot_retries = 0
	var dpr := 1.0
	var native_scale := DisplayServer.screen_get_scale()
	if is_finite(native_scale) and native_scale > 0.0:
		dpr = clampf(native_scale, 0.5, 6.0)
	elif OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var raw: Variant = JavaScriptBridge.eval("window.devicePixelRatio || 1", true)
		if (raw is float or raw is int) and is_finite(float(raw)) and float(raw) > 0.0:
			dpr = clampf(float(raw), 0.5, 6.0)
	var css := px / dpr
	if css.x >= 1000.0 and css.y >= 540.0:
		win.content_scale_factor = 1.0
		_apply_resolution_scale()
		return
	var stretch := minf(px.x / 1280.0, px.y / 720.0)
	if is_finite(stretch) and stretch > 0.0:
		win.content_scale_factor = clampf(dpr / stretch, 1.0, 4.5)
	_apply_resolution_scale()


func _on_node_added(node: Node) -> void:
	if node is WorldEnvironment:
		_apply_glow(node as WorldEnvironment)
	elif node is DirectionalLight3D:
		(node as DirectionalLight3D).shadow_enabled = effective_shadows()
	elif node.is_in_group("back_handler"):
		call_deferred("sync_back_handler")


func _apply_video_to_tree() -> void:
	_apply_glow_to_tree()
	_apply_shadows_to_tree()
	_apply_resolution_scale()


func _apply_shadows_to_tree() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var on := effective_shadows()
	for node in tree.root.find_children("*", "DirectionalLight3D", true, false):
		(node as DirectionalLight3D).shadow_enabled = on


## Public seam for the mobile frame cap so gates can assert it under headless
## (where `_is_mobile_web()` is deliberately false).
func apply_mobile_fps_cap() -> void:
	Engine.max_fps = MOBILE_MAX_FPS


func mobile_max_fps() -> int:
	return MOBILE_MAX_FPS


func effective_max_fps() -> int:
	## Returns the effective max FPS: user setting if set, else mobile cap on mobile web, else 0 (unlimited).
	var user_fps := int(get_value("video", "max_fps", 0))
	if user_fps > 0:
		return user_fps
	if _is_mobile_web():
		return MOBILE_MAX_FPS
	return 0


func _apply_resolution_scale() -> void:
	var fps := effective_max_fps()
	# 0 is Godot's uncapped sentinel: skipping the write left the previous cap
	# in place when a player chose "Unlimited" again.
	Engine.max_fps = maxi(0, fps)
	var vp := get_viewport()
	if vp != null:
		var scale := effective_resolution_scale()
		vp.scaling_3d_scale = scale
		if scale < 1.0 or OS.has_feature("web"):
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.use_hdr_2d = false


func _apply_glow_to_tree() -> void:
	var tree := get_tree()
	if tree == null:
		return
	for node in tree.root.find_children("*", "WorldEnvironment", true, false):
		_apply_glow(node as WorldEnvironment)


func _apply_glow(world_env: WorldEnvironment) -> void:
	## Screen-space glow (bloom) for emissive VFX. gl_compatibility-safe:
	## additive blend on the HDR buffer, modest intensity, threshold above
	## the sky so only hot cores bloom.
	var env := world_env.environment
	if env == null:
		return
	var enabled := effective_glow()
	env.glow_enabled = enabled
	env.glow_intensity = 0.62
	env.glow_strength = 1.12
	env.glow_bloom = 0.14
	env.glow_hdr_threshold = 0.82
	env.glow_hdr_scale = 1.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE


func _ensure_audio_buses() -> void:
	## Godot ships only "Master"; create the buses the audio sliders control.
	var wanted := ["Master", "SFX", "Engine", "UI"]
	for i in range(1, wanted.size()):
		if AudioServer.get_bus_index(wanted[i]) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, wanted[i])
			AudioServer.set_bus_send(idx, "Master")


func _load() -> void:
	data = {}
	for section in DEFAULTS.keys():
		data[section] = (DEFAULTS[section] as Dictionary).duplicate(true)
	var needs_save := false
	# Godot 4.3's ConfigFile.load() MERGES into existing content (it has no
	# keep_values flag yet), so a reused _cfg would carry stale keys/sections
	# from the previous file — start from a clean instance every load.
	_cfg = ConfigFile.new()
	if _cfg.load(PATH) == OK:
		for section in _cfg.get_sections():
			if not data.has(section):
				data[section] = {}
			for key in _cfg.get_section_keys(section):
				data[section][key] = _cfg.get_value(section, key)
		# Read the schema version from the SAVED config, never from merged `data`:
		# `data` starts from DEFAULTS which already carry VERSION, so a legacy
		# file without meta/version would look current and skip every migration.
		var loaded_version := int(_cfg.get_value("meta", "version", 1))
		# Migrate v1 configs to enable fullscreen-on-launch by default (once).
		if loaded_version < 2:
			(data["video"] as Dictionary)["fullscreen"] = true
			needs_save = true
		# v2 -> v3: every pre-v3 profile keeps every legacy supporter ride.
		# Before the paywall existed all rides were free; the old boot-time
		# grandfather only revived the single saved ride (and could be farmed by
		# selecting a locked ride during a config outage). This one-time marker
		# grants all legacy product rides deterministically, and new installs
		# (no settings.cfg yet) start at v3 with no legacy claim.
		if loaded_version < 3:
			if not (data.get("purchases") is Dictionary):
				data["purchases"] = {}
			(data["purchases"] as Dictionary)["legacy_rides"] = true
			needs_save = true
		if loaded_version < VERSION:
			needs_save = true
	else:
		if FileAccess.file_exists(PATH):
			push_warning("Settings: unreadable settings.cfg at %s — using defaults" % PATH)
		# On first Web visit with no saved config, honour OS prefers-reduced-motion.
		if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
			var raw_rm: Variant = JavaScriptBridge.eval(
					"!!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches)", true)
			if raw_rm is bool and bool(raw_rm):
				(data["gameplay"] as Dictionary)["reduced_motion"] = true
		needs_save = true
	data["meta"]["version"] = VERSION
	if needs_save:
		_save()


func reload() -> void:
	_cfg = ConfigFile.new()
	_load()
	apply_all()


func _save() -> void:
	for section in data.keys():
		for key in (data[section] as Dictionary).keys():
			_cfg.set_value(section, key, data[section][key])
	var err := _cfg.save(PATH)
	last_save_ok = (err == OK)
	if err != OK:
		# Silent settings loss on full disk / Web quota rejection used to be invisible.
		push_warning("Settings: could not write %s (err=%d) — changes are session-only" % [PATH, err])


func get_value(section: String, key: String, fallback: Variant = null) -> Variant:
	if not data.has(section):
		return fallback
	return (data[section] as Dictionary).get(key, fallback)


func set_value(section: String, key: String, value: Variant) -> void:
	if not data.has(section):
		data[section] = {}
	var stored: Variant = value
	if value is Dictionary:
		stored = (value as Dictionary).duplicate(true)
	elif value is Array:
		stored = (value as Array).duplicate(true)
	var old: Variant = (data[section] as Dictionary).get(key, null)
	if old == stored:
		return
	data[section][key] = stored
	_save()
	_apply(section, key, stored)
	changed.emit(section, key, stored)


func apply_quality(preset: String) -> void:
	if not QUALITY_PRESETS.has(preset):
		return
	if not data.has("video"):
		data["video"] = {}
	var vid := data["video"] as Dictionary
	var q: Dictionary = QUALITY_PRESETS[preset]
	var mutated: Array = []
	if vid.get("quality", null) != preset:
		vid["quality"] = preset
		mutated.append(["quality", preset])
	for key in q.keys():
		if vid.get(key, null) != q[key]:
			vid[key] = q[key]
			mutated.append([key, q[key]])
	if mutated.is_empty():
		return
	# Single disk write + single scene-tree video pass instead of 5 sequential writes.
	_save()
	_apply_video_to_tree()
	for pair in mutated:
		changed.emit("video", str(pair[0]), pair[1])


func reset_defaults() -> void:
	var kept_purchases: Variant = null
	if data.has("purchases") and data["purchases"] is Dictionary:
		kept_purchases = (data["purchases"] as Dictionary).duplicate(true)
	data = {}
	for section in DEFAULTS.keys():
		data[section] = (DEFAULTS[section] as Dictionary).duplicate(true)
	if kept_purchases != null and not (kept_purchases as Dictionary).is_empty():
		data["purchases"] = kept_purchases
	_cfg = ConfigFile.new()
	_save()
	apply_all()
	changed.emit("*", "*", null)


func apply_all() -> void:
	_apply("audio", "master", get_value("audio", "master"))
	_apply("audio", "sfx", get_value("audio", "sfx"))
	_apply("audio", "engine", get_value("audio", "engine"))
	_apply("audio", "ui", get_value("audio", "ui"))
	_apply("audio", "muted", get_value("audio", "muted"))
	_apply("video", "fullscreen", get_value("video", "fullscreen"))
	_apply("video", "resolution_scale", get_value("video", "resolution_scale"))
	_apply("video", "shadows", get_value("video", "shadows"))
	_apply("video", "glow", get_value("video", "glow"))
	_apply("video", "show_fps", get_value("video", "show_fps"))
	_apply("video", "max_fps", get_value("video", "max_fps"))


func _apply(section: String, key: String, value: Variant) -> void:
	match section:
		"audio":
			var bus_name: String = {
				"master": "Master", "sfx": "SFX", "engine": "Engine", "ui": "UI",
			}.get(key, "")
			if bus_name != "":
				var bus_index := AudioServer.get_bus_index(bus_name)
				if bus_index != -1:
					var linear := maxf(0.0001, float(value))
					AudioServer.set_bus_volume_db(bus_index, linear_to_db(linear))
			elif key == "muted":
				var master_idx := AudioServer.get_bus_index("Master")
				if master_idx != -1:
					AudioServer.set_bus_mute(master_idx, bool(value))
		"video":
			if key == "fullscreen":
				if DisplayServer.get_name() == "headless" or OS.get_environment("KIEPIE_MOCK_BACKEND") == "1":
					return
				var want_fs := bool(value)
				if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
					JavaScriptBridge.eval("window.__kiepieSetFullscreen && window.__kiepieSetFullscreen(%s);" % ("true" if want_fs else "false"), true)
				elif DisplayServer.get_name() != "web":
					var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if want_fs else DisplayServer.WINDOW_MODE_WINDOWED
					DisplayServer.window_set_mode(mode)
			elif key == "quality":
				_apply_video_to_tree()
			elif key == "resolution_scale":
				_apply_resolution_scale()
			elif key == "shadows":
				_apply_shadows_to_tree()
			elif key == "glow":
				_apply_glow_to_tree()
			elif key == "max_fps":
				_apply_resolution_scale()
			# show_fps is consumed by MatchHud's optional FPS overlay
		_:
			pass


func display_name() -> String:
	var n := str(get_value("gameplay", "display_name", "RIDER")).strip_edges()
	return n.substr(0, 16) if n.length() > 16 else (n if n != "" else "RIDER")


func player_color() -> String:
	return str(get_value("gameplay", "color", "#ff7a1a"))


func preferred_vehicle() -> String:
	return VehicleRegistry.sanitize_preference(str(get_value("gameplay", "vehicle", "auto")))


## One-time legacy entitlement marker written by the v2 -> v3 migration.
## Pre-paywall profiles owned every ride; MainMenu turns this into
## `grandfathered` refs for every supporter product on load.
func legacy_rides_entitled() -> bool:
	return bool(get_value("purchases", "legacy_rides", false))


func quality_multiplier() -> float:
	var mult := float(get_value("video", "particles", 1.0))
	return minf(mult, 0.55) if _is_mobile_auto() else mult


func reduced_motion() -> bool:
	return bool(get_value("gameplay", "reduced_motion", false))


func shake_multiplier() -> float:
	return 0.0 if reduced_motion() else float(get_value("gameplay", "screen_shake", 1.0))
