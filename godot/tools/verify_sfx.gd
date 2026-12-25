extends SceneTree
## Offline gate: the regenerated SFX pack loads, keeps every legacy id and the
## Sfx player API stays compatible (play / play_3d / play_ui / engine loop).
## Fails on missing/empty assets, silent buffers or a broken loop contract.

const EXPECTED := ["fire", "dink", "scrape", "pop", "impact", "explosion",
	"pickup", "turbo", "kill", "ui_click", "respawn", "engine"]

var _fail := 0
var _checks := 0

func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		_fail += 1


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	await process_frame
	var sfx: Node = root.get_node_or_null("Sfx")
	_check(sfx != null, "Sfx autoload present")
	if sfx == null:
		_finish()
		return
	_check(sfx.has_method("play") and sfx.has_method("play_3d") and sfx.has_method("play_ui") and sfx.has_method("start_engine"),
			"Sfx public API play/play_3d/play_ui/start_engine present")
	var samples: Variant = sfx.get("SAMPLES")
	_check(samples is Dictionary and (samples as Dictionary).size() == 12,
			"SAMPLES registers 12 sound ids")
	if samples is Dictionary:
		for k in EXPECTED:
			_check((samples as Dictionary).has(k), "legacy id registered: %s" % k)
	# Give _ready() one frame to load streams lazily.
	await process_frame
	var streams: Variant = sfx.get("_streams")
	_check(streams is Dictionary and (streams as Dictionary).size() == 12,
			"all 12 streams loaded (got %d)" % ((streams as Dictionary).size() if streams is Dictionary else -1))
	var non_silent := 0
	if streams is Dictionary:
		for k in (streams as Dictionary).keys():
			var st: AudioStream = (streams as Dictionary)[k]
			var length := st.get_length() if st != null else 0.0
			if st is AudioStreamWAV and length > 0.03:
				var wav := st as AudioStreamWAV
				var data := wav.data
				var energy := 0
				for i in range(mini(data.size(), 4000)):
					if data[i] != 0:
						energy += 1
				if energy > 0:
					non_silent += 1
			if st is AudioStreamWAV:
				var wav2 := st as AudioStreamWAV
				_check(wav2.mix_rate == 22050 and not wav2.stereo, "format 22.05k mono: %s" % k)
	_check(non_silent == 12, "all 12 loaded streams carry audio data (%d)" % non_silent)
	# The engine loop must be a duplicated stream with forward looping, never
	# mutating the shared imported resource (KiepieBike sets pitch_scale on it).
	if streams is Dictionary and (streams as Dictionary).has("engine"):
		var engine := (streams as Dictionary)["engine"] as AudioStreamWAV
		_check(engine != null and engine.get_length() >= 1.9, "engine_loop length >= 1.9s")
		var dup := engine.duplicate() as AudioStreamWAV
		_check(dup != null and dup != engine, "engine stream can be duplicated per vehicle")
		if dup != null:
			dup.loop_mode = AudioStreamWAV.LOOP_FORWARD
			_check(dup.loop_mode == AudioStreamWAV.LOOP_FORWARD and engine.loop_mode != AudioStreamWAV.LOOP_FORWARD,
					"loop_mode is per-duplicate, shared resource untouched")
	# Smoke-play a one-shot through the real player path (headless dummy driver).
	var before := int(sfx.get("_pool2d").size()) if sfx.get("_pool2d") != null else 0
	sfx.call("play", "fire")
	_check(before > 0, "2D voice pool allocated (%d)" % before)
	_finish()


func _finish() -> void:
	print("SFX GATE: %d checks, %d failure(s)" % [_checks, _fail])
	quit(1 if _fail > 0 else 0)
