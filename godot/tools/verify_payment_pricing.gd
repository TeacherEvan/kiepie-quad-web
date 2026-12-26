extends SceneTree
## Gate: Paystack supporter-unlock pricing contract (offline, source-level).
## Prices live ONLY in api/_lib/pricing.js; the game and pay pages must never
## hardcode an amount, and both payment paths must share one assertion.

var _fail := 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		_fail += 1


func _initialize() -> void:
	_run()


func _repo(relative: String) -> String:
	return ProjectSettings.globalize_path("res://").path_join("..").path_join(relative)


func _read(relative: String) -> String:
	var f := FileAccess.open(_repo(relative), FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _has_word(text: String, word: String) -> bool:
	var re := RegEx.new()
	re.compile("\\b" + word + "\\b")
	return re.search(text) != null


func _run() -> void:
	var pricing := _read("api/_lib/pricing.js")
	_check(pricing.length() > 200, "pricing.js readable from repo root")
	_check(_has_word(pricing, "2000"), "Lea Unicorn = R20.00 (2000 ZAR cents present)")
	_check(_has_word(pricing, "100"), "Lea Unicorn = $1.00 (100 USD cents present)")
	_check(_has_word(pricing, "100000"), "Big Ben = R1000.00 (100000 ZAR cents present)")
	_check(_has_word(pricing, "5000"), "Big Ben = $50.00 (5000 USD cents present)")
	_check(pricing.contains("'LeaUnicorn'"), "product lea maps to vehicle LeaUnicorn")
	_check(pricing.contains("'AstonMartin'"), "product bigben maps to vehicle AstonMartin")
	_check(pricing.contains("kp-(lea|bigben|evan)-(ZAR|USD)"), "reference grammar kp-<product>-<currency>-<uuid>")
	_check(pricing.contains("'EvanSkeleton'"), "product evan maps to vehicle EvanSkeleton")
	_check(pricing.contains("USD: 1000"), "Evan Skeleton is priced at $10 (USD 1000 minor units)")
	_check(pricing.contains("All proceeds go to developing Kiepie"), "support note: all proceeds fund development")
	_check(pricing.contains("tx.status === 'success'"), "payment assert requires success status")
	_check(pricing.contains("tx.amount === defs.prices[currency]"), "payment assert requires exact amount")
	_check(pricing.contains("tx.currency === currency"), "payment assert requires currency match")

	var main := _read("godot/src/ui/MainMenu.gd")
	_check(main.length() > 100, "MainMenu.gd readable")
	_check(main.contains("{\"LeaUnicorn\": \"lea\", \"AstonMartin\": \"bigben\", \"EvanSkeleton\": \"evan\"}"), "menu product map matches pricing map")
	_check(not _has_word(main, "2000"), "menu carries no hardcoded R20 amount")
	_check(not _has_word(main, "100000"), "menu carries no hardcoded R1000 amount")
	_check(main.contains("/api/paystack/config"), "menu loads paywall config from server")
	_check(main.contains("PAY_WAIT_BUDGET_S") and not main.contains("_pay_polls > 200"),
			"paywall handshake budget is wall-clock (not the 200-tick / ~50 s cap)")

	var callback := _read("pay/callback.html")
	_check(callback.contains("kp-(lea|bigben|evan)-(ZAR|USD)"), "callback validates minted reference grammar")
	_check(callback.contains("All proceeds go to developing Kiepie"), "callback thanks player with proceeds note")
	_check(callback.contains("history.replaceState"), "callback scrubs reference from address bar")

	var start := _read("pay/start.html")
	_check(start.contains("/api/paystack/initialize"), "start page initializes checkout via server")
	_check(start.contains("checkout.paystack.com"), "start page only redirects to Paystack hosted checkout")
	_check(not _has_word(start, "2000") and not _has_word(start, "100000"), "start page carries no hardcoded amounts")

	var gates := _read("godot/tools/run_gates.sh")
	_check(gates.contains("run_gate payment_pricing"), "gate registered in run_gates.sh")

	# Runtime MainMenu.gd must not contain U+2764 heart glyph (tofu box in fallback font)
	_check(main.find("\u2764") == -1, "MainMenu.gd contains zero unsupported U+2764 heart glyphs")

	# Live headless MainMenu paylock FSM + grandfather + Settings.reset_defaults() retention
	await process_frame
	var guard := load("res://tools/_gate_settings_guard.gd") as GDScript
	var cfg_snap: Dictionary = guard.call("backup", root)
	var settings := root.get_node("Settings")
	settings.call("reset_defaults")
	settings.call("set_value", "gameplay", "vehicle", "auto")

	var mm_ps := load("res://scenes/MainMenu.tscn") as PackedScene
	_check(mm_ps != null, "MainMenu.tscn loads for live paylock test")
	if mm_ps != null:
		var mm := mm_ps.instantiate() as Control
		root.add_child(mm)
		await process_frame
		var pay_status := mm.get_node_or_null("WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/PayStatus") as Label
		var btn_sup := mm.get_node_or_null("WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnSupport") as Button
		var btn_don := mm.get_node_or_null("WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnDonate") as Button
		var vs := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/VehicleRow/VehicleSelect") as OptionButton
		_check(pay_status != null and not pay_status.visible, "PayStatus starts hidden before config")
		_check(btn_sup != null and not btn_sup.visible, "BtnSupport starts hidden before config")
		_check(btn_don != null and not btn_don.visible, "BtnDonate starts hidden before config")

		# Grandfather race guard: picking LeaUnicorn after _ready() but before config arrives
		# must NOT grant a free grandfather unlock once config arrives.
		if vs != null:
			vs.select(5)
			vs.item_selected.emit(5)
			await process_frame

		var cfg_json := JSON.stringify({
			"ok": true,
			"cfg": {
				"ok": true,
				"enabled": true,
				"products": {
					"lea": {"label": "LEA UNICORN"},
					"bigben": {"label": "BIG-BEN F1"}
				},
				"donations": {"paypal": "", "wise": ""}
			},
			"pending": null,
			"pending_status": "none"
		})
		mm.call("_pay_handle_result", cfg_json)
		await process_frame
		var dbg: Dictionary = mm.call("_pay_debug_state")
		_check(str(dbg.get("fsm", "")) == "done" and not bool(dbg.get("cfg_empty", true)),
				"MainMenu PayState transitions to done and populates _pay_cfg")
		_check(not (dbg.get("unlocked", {}) as Dictionary).has("lea"),
				"Grandfather snapshot blocks post-boot pre-config LeaUnicorn bypass")
		_check(str(settings.call("preferred_vehicle")) == "" and str(settings.call("get_value", "gameplay", "vehicle", "")) == "auto",
				"Locked pre-config selection snaps back to auto when paywall config arrives")
		_check(btn_sup != null and btn_sup.visible and pay_status != null and pay_status.visible,
				"BtnSupport and PayStatus become visible when paywall is enabled")
		_check(btn_don != null and not btn_don.visible,
				"BtnDonate stays hidden when donation URLs are empty")
		_check(vs != null and vs.get_item_text(5).ends_with("[LOCKED]"),
				"Locked LeaUnicorn shows [LOCKED] badge in VehicleSelect")

		# Selecting locked ride reverts selection
		if vs != null:
			vs.select(5)
			vs.item_selected.emit(5)
			await process_frame
			_check(vs.selected == 0 and str(settings.call("preferred_vehicle")) == "",
					"Selecting locked LeaUnicorn reverts selection to auto")

		# Valid pending receipt unlocks ride, persists purchases/refs, removes [LOCKED], and auto-selects
		var unlock_json := JSON.stringify({
			"ok": true,
			"cfg": {
				"ok": true,
				"enabled": true,
				"products": {"lea": {"label": "LEA UNICORN"}, "bigben": {"label": "BIG-BEN F1"}},
				"donations": {}
			},
			"pending": {"product": "lea", "reference": "kp-lea-ZAR-00000000000000000000000000000001"},
			"pending_status": "valid"
		})
		mm.call("_pay_handle_result", unlock_json)
		await process_frame
		var refs_after: Variant = settings.call("get_value", "purchases", "refs", {})
		_check(refs_after is Dictionary and (refs_after as Dictionary).has("lea"),
				"Valid pending receipt persists purchases/refs in Settings")
		_check(vs != null and vs.get_item_text(5) == "LEA UNICORN" and vs.selected == 5,
				"Unlocking LeaUnicorn clears [LOCKED] badge and auto-selects it")

		# Settings.reset_defaults() must preserve purchases/refs
		settings.call("reset_defaults")
		var refs_kept: Variant = settings.call("get_value", "purchases", "refs", {})
		_check(refs_kept is Dictionary and (refs_kept as Dictionary).has("lea"),
				"Settings.reset_defaults() preserves paid purchases/refs")
		mm.queue_free()
		await process_frame

	guard.call("restore", root, cfg_snap)
	print("PAYMENT PRICING: %d failure(s)" % _fail)
	quit(1 if _fail > 0 else 0)
