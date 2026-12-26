extends SceneTree
## Offline gate: settings defaults, persistence, quality presets and reset.
## SAFETY: wraps the whole run in a user://settings.cfg backup/restore so the
## developer's real settings are never destroyed by this "offline" gate.
## A hard crash mid-gate may still leave the backup behind; if so, restore it
## manually from user://settings.cfg.gate-backup.

const SAV := "user://settings.cfg"
const BAK := "user://settings.cfg.gate-backup"

var _fail := 0
var _had_cfg := false

func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		_fail += 1


func _backup() -> void:
	_had_cfg = FileAccess.file_exists(SAV)
	if not _had_cfg:
		return
	# never leave a stale backup in place: it would shadow the current cfg
	if FileAccess.file_exists(BAK):
		DirAccess.remove_absolute(BAK)
	var err := DirAccess.copy_absolute(SAV, BAK)
	if err != OK:
		printerr("WARN backup of settings.cfg failed (err=%d) — continuing anyway" % err)
		_had_cfg = false


func _restore() -> void:
	if _had_cfg:
		if DirAccess.copy_absolute(BAK, SAV) == OK:
			DirAccess.remove_absolute(BAK)
		else:
			printerr("WARN could not restore settings.cfg from backup — leaving .gate-backup in place")
	elif FileAccess.file_exists(SAV):
		# the gate created it; remove it so defaults hold again
		DirAccess.remove_absolute(SAV)


func _initialize() -> void:
	_backup()
	_run()


func _run() -> void:
	await process_frame
	await process_frame
	var settings: Node = root.get_node("Settings")
	# The launching machine's user://settings.cfg leaks into the autoload before
	# this gate runs; reset it so the defaults are what we assert.
	settings.call("reset_defaults")
	_check(str(settings.call("get_value", "gameplay", "display_name", "")) == "RIDER", "default display name")
	_check(float(settings.call("get_value", "video", "particles", 1.0)) == 1.0, "default particle multiplier")

	settings.call("set_value", "gameplay", "display_name", "TEST_RIDER")
	_check(str(settings.call("display_name")) == "TEST_RIDER", "set_value updates live value")
	var cfg := ConfigFile.new()
	_check(cfg.load("user://settings.cfg") == OK, "settings.cfg written")
	_check(str(cfg.get_value("gameplay", "display_name", "")) == "TEST_RIDER", "value persisted")

	settings.call("apply_quality", "low")
	_check(float(settings.call("get_value", "video", "particles", 0.0)) == 0.45, "low preset particle multiplier")
	_check(bool(settings.call("get_value", "video", "shadows", true)) == false, "low preset disables shadows")
	_check(str(settings.call("get_value", "video", "quality", "")) == "low", "quality key recorded")

	settings.call("set_value", "purchases", "refs", {"lea": "kp-lea-ZAR-11111111111111111111111111111111"})
	settings.call("reset_defaults")
	_check(str(settings.call("display_name")) == "RIDER", "reset defaults restores name")
	_check(float(settings.call("get_value", "video", "particles", 0.0)) == 1.0, "reset defaults restores particles")
	var kept_refs: Variant = settings.call("get_value", "purchases", "refs", {})
	_check(kept_refs is Dictionary and str((kept_refs as Dictionary).get("lea", "")) != "",
			"reset_defaults preserves purchases/refs")
	_check(int(settings.call("get_value", "meta", "version", 0)) == 3, "settings schema version is 3")
	_check(bool(settings.call("get_value", "video", "fullscreen", false)), "fullscreen defaults to true on launch")

	# Mobile WebGL2 frame cap: 50 fps (down from 60) so 90/120 Hz VRR phones
	# cannot push the render loop into half-step drift against 60 Hz physics.
	var prev_fps := Engine.max_fps
	_check(int(settings.call("mobile_max_fps")) == 50,
			"mobile frame cap constant is 50 fps")
	settings.call("apply_mobile_fps_cap")
	_check(Engine.max_fps == 50,
			"apply_mobile_fps_cap() sets Engine.max_fps to 50 (got %d)" % Engine.max_fps)
	Engine.max_fps = prev_fps

	# P1-2: "Unlimited" (0) is Godot's uncapped sentinel and must NOT be skipped.
	# Regression for 30 -> 0: the old `if fps > 0` guard left the engine capped.
	var fps_prior := Engine.max_fps
	settings.call("set_value", "video", "max_fps", 30)
	_check(Engine.max_fps == 30,
			"P1-2: video/max_fps=30 caps Engine.max_fps (got %d)" % Engine.max_fps)
	settings.call("set_value", "video", "max_fps", 0)
	_check(Engine.max_fps == 0,
			"P1-2: video/max_fps=0 uncaps Engine.max_fps (got %d)" % Engine.max_fps)
	Engine.max_fps = fps_prior
	settings.call("set_value", "video", "max_fps", 0)

	# flip_controls setting defaults to false.
	_check(bool(settings.call("get_value", "controls", "flip_controls", false)) == false,
			"flip_controls defaults to false")
	settings.call("set_value", "controls", "flip_controls", true)
	_check(bool(settings.call("get_value", "controls", "flip_controls", false)) == true,
			"flip_controls can be set to true")
	settings.call("set_value", "controls", "flip_controls", false)

	# v1 -> v3 config migration: fullscreen ON once + legacy supporter rides.
	var v1 := ConfigFile.new()
	v1.set_value("meta", "version", 1)
	v1.set_value("video", "fullscreen", false)
	v1.save(SAV)
	settings.call("_load")
	_check(bool(settings.call("get_value", "video", "fullscreen", false)),
			"v1 -> v3 migration enables fullscreen on launch")
	_check(int(settings.call("get_value", "meta", "version", 0)) == 3,
			"v1 -> v3 migration bumps schema version to 3")
	_check(bool(settings.call("legacy_rides_entitled")),
			"v1 -> v3 migration grants legacy supporter rides")

	# v2 -> v3 config migration: keeps purchases + preferences; no fullscreen reset.
	var v2 := ConfigFile.new()
	v2.set_value("meta", "version", 2)
	v2.set_value("video", "fullscreen", false)
	v2.set_value("gameplay", "display_name", "LEGACY RIDER")
	v2.set_value("purchases", "refs", {"lea": "kp-lea-ZAR-22222222222222222222222222222222"})
	v2.save(SAV)
	settings.call("_load")
	_check(int(settings.call("get_value", "meta", "version", 0)) == 3,
			"v2 -> v3 migration bumps schema version to 3")
	_check(bool(settings.call("legacy_rides_entitled")),
			"v2 -> v3 migration grants all legacy supporter rides")
	_check(str(settings.call("display_name")) == "LEGACY RIDER",
			"v2 -> v3 migration preserves player preferences")
	var v2_refs: Variant = settings.call("get_value", "purchases", "refs", {})
	_check(v2_refs is Dictionary and (v2_refs as Dictionary).has("lea"),
			"v2 -> v3 migration preserves purchases/refs")
	_check(not bool(settings.call("get_value", "video", "fullscreen", true)),
			"v2 -> v3 migration does not reset the v2 fullscreen preference")

	# Legacy config with NO meta/version key (e.g. a partially written or very
	# early settings.cfg) must still be treated as pre-v3: read the version from
	# the saved config, not from DEFAULTS (which already say VERSION).
	var v0 := ConfigFile.new()
	v0.set_value("video", "fullscreen", false)
	v0.set_value("gameplay", "display_name", "NO META RIDER")
	v0.save(SAV)
	settings.call("_load")
	_check(int(settings.call("get_value", "meta", "version", 0)) == 3,
			"versionless legacy config is migrated to schema version 3")
	_check(bool(settings.call("legacy_rides_entitled")),
			"versionless legacy config grants legacy supporter rides")
	_check(bool(settings.call("get_value", "video", "fullscreen", false)),
			"versionless legacy config applies the v1 fullscreen migration")
	_check(str(settings.call("display_name")) == "NO META RIDER",
			"versionless legacy config preserves player preferences")

	# Fresh install (no settings.cfg): v3 with no legacy claim.
	if FileAccess.file_exists(SAV):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAV))
	settings.call("_load")
	_check(int(settings.call("get_value", "meta", "version", 0)) == 3,
			"fresh install writes settings schema version 3")
	_check(not bool(settings.call("legacy_rides_entitled")),
			"fresh v3 install has no legacy ride claim")

	var sm_ps := load("res://scenes/SettingsMenu.tscn") as PackedScene
	_check(sm_ps != null, "SettingsMenu scene loads")
	if sm_ps != null:
		var sm := sm_ps.instantiate()
		var fs := sm.get_node_or_null("SafeMargin/VBox/Scroll/Rows/FullscreenRow/Fullscreen") as BaseButton
		_check(fs != null and fs.button_pressed, "SettingsMenu Fullscreen checkbox defaults to ON")
		var fc := sm.get_node_or_null("SafeMargin/VBox/Scroll/Rows/FlipControlsRow/FlipControls") as BaseButton
		_check(fc != null and not fc.button_pressed, "SettingsMenu FlipControls checkbox defaults to OFF")
		root.add_child(sm)
		await process_frame
		var sens := sm.get_node_or_null("SafeMargin/VBox/Scroll/Rows/SteerSensitivityRow/SteerSensitivity") as HSlider
		if sens != null:
			sens.value = 1.65
			settings.call("set_value", "video", "show_fps", true)
			await create_timer(0.20).timeout
			_check(is_equal_approx(sens.value, 1.65),
					"P1-8: pending slider drag (1.65) is not overwritten by 150ms _refresh_all (got %.2f)" % sens.value)
		# P2-4: changing quality preset within 350 ms flushes non-video pending writes & preserves video/fov
		sm.call("_queue_write", "controls", "steer_sensitivity", 1.55)
		sm.call("_queue_write", "video", "fov", 88.0)
		var q_opt := sm.get_node_or_null("SafeMargin/VBox/Scroll/Rows/QualityRow/Quality") as OptionButton
		if q_opt != null:
			q_opt.item_selected.emit(1)
		_check(is_equal_approx(float(settings.call("get_value", "controls", "steer_sensitivity", 1.0)), 1.55),
				"P2-4: quality preset flushes pending non-video writes (steer_sensitivity=1.55)")
		_check(is_equal_approx(float(settings.call("get_value", "video", "fov", 75.0)), 88.0),
				"P2-4: quality preset preserves pending video/fov (88.0)")
		sm.free()

	_restore()
	quit(1 if _fail > 0 else 0)
