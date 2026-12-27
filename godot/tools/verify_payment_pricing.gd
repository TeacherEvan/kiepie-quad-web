extends SceneTree
## Gate: Paystack supporter-unlock pricing contract (offline, source-level)
## + live headless MainMenu entitlements (fresh / legacy / purchase / durability).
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
	_check(not main.contains("func _grandfather"), "no boot-time grandfather grant (free-unlock race closed)")
	_check(main.contains("legacy_rides_entitled"), "menu consumes the one-time legacy_rides migration marker")
	_check(main.contains("kiepie_purchases_v1"), "menu mirrors entitlements to the durable localStorage key")

	var settings_src := _read("godot/src/core/Settings.gd")
	_check(settings_src.contains("VERSION := 3"), "Settings schema version is 3")
	_check(settings_src.contains("legacy_rides"), "Settings v2 -> v3 migration records legacy_rides")

	var restore_src := _read("api/paystack/restore.js")
	_check(restore_src.contains("assertPayMatches"), "restore endpoint reuses the shared payment assertion")
	_check(restore_src.contains("/transaction/verify/"), "restore endpoint verifies the receipt with Paystack")

	var callback := _read("pay/callback.html")
	_check(callback.contains("kp-(lea|bigben|evan)-(ZAR|USD)"), "callback validates minted reference grammar")
	_check(callback.contains("All proceeds go to developing Kiepie"), "callback thanks player with proceeds note")
	_check(callback.contains("history.replaceState"), "callback scrubs reference from address bar")

	var start := _read("pay/start.html")
	_check(start.contains("/api/paystack/initialize"), "start page initializes checkout via server")
	_check(start.contains("checkout.paystack.com"), "start page only redirects to Paystack hosted checkout")
	_check(not _has_word(start, "2000") and not _has_word(start, "100000"), "start page carries no hardcoded amounts")
	_check(start.contains("/pay/restore.html"), "start page links to the restore flow")

	var restore_html := _read("pay/restore.html")
	_check(restore_html.contains("/api/paystack/restore"), "restore page posts the receipt to the restore endpoint")
	_check(restore_html.contains("kiepie_purchases_v1"), "restore page writes the durable entitlement mirror")
	_check(restore_html.contains("kp-(lea|bigben|evan)-(ZAR|USD)"), "restore page validates the minted reference grammar")

	var gates := _read("godot/tools/run_gates.sh")
	_check(gates.contains("run_gate payment_pricing"), "gate registered in run_gates.sh")

	# Runtime MainMenu.gd must not contain U+2764 heart glyph (tofu box in fallback font)
	_check(main.find("\u2764") == -1, "MainMenu.gd contains zero unsupported U+2764 heart glyphs")

	# Live headless MainMenu paylock FSM + entitlement migration + Settings retention
	await process_frame
	var guard := load("res://tools/_gate_settings_guard.gd") as GDScript
	var cfg_snap: Dictionary = guard.call("backup", root)
	var settings := root.get_node("Settings")
	settings.call("reset_defaults")
	settings.call("set_value", "purchases", "refs", {})
	settings.call("set_value", "purchases", "legacy_rides", false)
	settings.call("set_value", "gameplay", "vehicle", "auto")

	var cfg_all := JSON.stringify({
		"ok": true,
		"cfg": {
			"ok": true,
			"enabled": true,
			"products": {
				"lea": {"label": "LEA UNICORN"},
				"bigben": {"label": "BIG-BEN F1"},
				"evan": {"label": "EVAN THE SKELETON"}
			},
			"donations": {"kofi": "", "wise": ""}
		},
		"pending": null,
		"pending_status": "none"
	})

	var mm_ps := load("res://scenes/MainMenu.tscn") as PackedScene
	_check(mm_ps != null, "MainMenu.tscn loads for live paylock test")
	if mm_ps != null:
		# 1. Fresh profile: every supporter ride is locked (consistent paywall)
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

		# Pre-config selection of a supporter ride must not unlock anything.
		if vs != null:
			vs.select(5)
			vs.item_selected.emit(5)
			await process_frame

		mm.call("_pay_handle_result", cfg_all)
		await process_frame
		var dbg: Dictionary = mm.call("_pay_debug_state")
		_check(str(dbg.get("fsm", "")) == "done" and not bool(dbg.get("cfg_empty", true)),
				"MainMenu PayState transitions to done and populates _pay_cfg")
		_check((dbg.get("unlocked", {}) as Dictionary).is_empty(),
				"Fresh profile: no supporter ride unlocks without payment")
		_check(str(settings.call("preferred_vehicle")) == "" and str(settings.call("get_value", "gameplay", "vehicle", "")) == "auto",
				"Locked pre-config selection snaps back to auto when paywall config arrives")
		_check(btn_sup != null and btn_sup.visible and pay_status != null and pay_status.visible,
				"BtnSupport and PayStatus become visible when paywall is enabled")
		_check(btn_don != null and not btn_don.visible,
				"BtnDonate stays hidden when donation URLs are empty")
		_check(vs != null and vs.get_item_text(3).ends_with("[LOCKED]")
				and vs.get_item_text(4).ends_with("[LOCKED]")
				and vs.get_item_text(5).ends_with("[LOCKED]"),
				"Fresh profile: BIG-BEN, EVAN and LEA all show [LOCKED] badge")

		# Selecting a locked ride reverts selection.
		if vs != null:
			vs.select(4)
			vs.item_selected.emit(4)
			await process_frame
			_check(vs.selected == 0 and str(settings.call("preferred_vehicle")) == "",
					"Selecting locked EvanSkeleton reverts selection to auto")

		# Valid pending receipt unlocks Evan, persists purchases/refs, removes [LOCKED].
		var unlock_json := JSON.stringify({
			"ok": true,
			"cfg": {
				"ok": true,
				"enabled": true,
				"products": {
					"lea": {"label": "LEA UNICORN"},
					"bigben": {"label": "BIG-BEN F1"},
					"evan": {"label": "EVAN THE SKELETON"}
				},
				"donations": {}
			},
			"pending": {"product": "evan", "reference": "kp-evan-ZAR-00000000000000000000000000000001"},
			"pending_status": "valid"
		})
		mm.call("_pay_handle_result", unlock_json)
		await process_frame
		var refs_after: Variant = settings.call("get_value", "purchases", "refs", {})
		_check(refs_after is Dictionary and (refs_after as Dictionary).has("evan"),
				"Valid pending receipt persists purchases/refs in Settings")
		_check(vs != null and vs.get_item_text(4) == "EVAN THE SKELETON" and vs.selected == 4,
				"Unlocking EvanSkeleton clears [LOCKED] badge and auto-selects it")

		# Settings.reset_defaults() must preserve purchases/refs.
		settings.call("reset_defaults")
		var refs_kept: Variant = settings.call("get_value", "purchases", "refs", {})
		_check(refs_kept is Dictionary and (refs_kept as Dictionary).has("evan"),
				"Settings.reset_defaults() preserves paid purchases/refs")
		mm.queue_free()
		await process_frame

		# 2. Saved locked ride alone no longer mints a free boot-time grandfather.
		settings.call("reset_defaults")
		settings.call("set_value", "purchases", "refs", {})
		settings.call("set_value", "purchases", "legacy_rides", false)
		settings.call("set_value", "gameplay", "vehicle", "EvanSkeleton")
		var mm_x := mm_ps.instantiate() as Control
		root.add_child(mm_x)
		await process_frame
		mm_x.call("_pay_handle_result", cfg_all)
		await process_frame
		var dbg_x: Dictionary = mm_x.call("_pay_debug_state")
		_check((dbg_x.get("unlocked", {}) as Dictionary).is_empty(),
				"Boot-time grandfather exploit closed: saved locked ride grants no free unlock")
		_check(str(settings.call("get_value", "gameplay", "vehicle", "")) == "auto",
				"Locked saved ride reverts to auto once paywall config loads")
		mm_x.queue_free()
		await process_frame

		# 3. Legacy profile (pre-v3 migration): Lea + Big-Ben grandfathered and
		#    EvanSkeleton — previously the only locked ride — now unlocks too.
		settings.call("reset_defaults")
		settings.call("set_value", "purchases", "refs", {"lea": "grandfathered", "bigben": "grandfathered"})
		settings.call("set_value", "purchases", "legacy_rides", true)
		settings.call("set_value", "gameplay", "vehicle", "auto")
		var mm_l := mm_ps.instantiate() as Control
		root.add_child(mm_l)
		await process_frame
		mm_l.call("_pay_handle_result", cfg_all)
		await process_frame
		var dbg_l: Dictionary = mm_l.call("_pay_debug_state")
		var unl: Dictionary = dbg_l.get("unlocked", {}) as Dictionary
		_check(unl.has("lea") and unl.has("bigben") and unl.has("evan"),
				"Legacy profile unlocks all three supporter rides including EvanSkeleton")
		var refs_l: Variant = settings.call("get_value", "purchases", "refs", {})
		_check(refs_l is Dictionary and str((refs_l as Dictionary).get("evan", "")) == "grandfathered",
				"Legacy Evan entitlement persists as purchases/refs[evan]=grandfathered")
		var vs_l := mm_l.get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/VehicleRow/VehicleSelect") as OptionButton
		_check(vs_l != null and vs_l.get_item_text(4) == "EVAN THE SKELETON",
				"Legacy EvanSkeleton clears [LOCKED] badge in VehicleSelect")
		mm_l.queue_free()
		await process_frame

		# 4. P1-4: Ko-fi donation URL reveals BtnDonate (replaces retired paypal key).
		settings.call("reset_defaults")
		settings.call("set_value", "purchases", "refs", {})
		settings.call("set_value", "purchases", "legacy_rides", false)
		settings.call("set_value", "gameplay", "vehicle", "auto")
		var mm_k := mm_ps.instantiate() as Control
		root.add_child(mm_k)
		await process_frame
		var cfg_kofi := JSON.stringify({
			"ok": true,
			"cfg": {
				"ok": true,
				"enabled": true,
				"products": {"lea": {"label": "LEA UNICORN"}},
				"donations": {"kofi": "https://ko-fi.com/example", "wise": ""}
			},
			"pending": null,
			"pending_status": "none"
		})
		mm_k.call("_pay_handle_result", cfg_kofi)
		await process_frame
		var btn_don_k := mm_k.get_node_or_null("WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnDonate") as Button
		_check(btn_don_k != null and btn_don_k.visible,
				"P1-4: Ko-fi URL alone reveals BtnDonate")
		mm_k.queue_free()
		await process_frame

		# 5. P1-1: Invalid ref and fresh-v3 grandfathered claim must NOT unlock rides.
		settings.call("reset_defaults")
		settings.call("set_value", "purchases", "refs", {"lea": "not-a-real-ref", "bigben": "grandfathered"})
		settings.call("set_value", "purchases", "legacy_rides", false)
		settings.call("set_value", "gameplay", "vehicle", "auto")
		var mm_f := mm_ps.instantiate() as Control
		root.add_child(mm_f)
		await process_frame
		mm_f.call("_pay_handle_result", cfg_all)
		await process_frame
		var dbg_f: Dictionary = mm_f.call("_pay_debug_state")
		var unl_f: Dictionary = dbg_f.get("unlocked", {}) as Dictionary
		_check(not unl_f.has("lea"),
				"P1-1: forged/invalid ref does not unlock LeaUnicorn")
		_check(not unl_f.has("bigben"),
				"P1-1: fresh v3 grandfathered claim does not unlock BigBen")
		mm_f.queue_free()
		await process_frame

		# 6. P1-1: Server-confirmed revocation removes entitlement, restores [LOCKED], snaps vehicle to auto.
		settings.call("reset_defaults")
		settings.call("set_value", "purchases", "refs", {"evan": "kp-evan-ZAR-00000000000000000000000000000009"})
		settings.call("set_value", "purchases", "legacy_rides", false)
		settings.call("set_value", "gameplay", "vehicle", "EvanSkeleton")
		var mm_r := mm_ps.instantiate() as Control
		root.add_child(mm_r)
		await process_frame
		var cfg_revoked := JSON.stringify({
			"ok": true,
			"cfg": {
				"ok": true,
				"enabled": true,
				"products": {
					"lea": {"label": "LEA UNICORN"},
					"bigben": {"label": "BIG-BEN F1"},
					"evan": {"label": "EVAN THE SKELETON"}
				},
				"donations": {"kofi": "", "wise": ""}
			},
			"pending": null,
			"pending_status": "none",
			"revoked": ["evan"]
		})
		mm_r.call("_pay_handle_result", cfg_revoked)
		await process_frame
		var dbg_r: Dictionary = mm_r.call("_pay_debug_state")
		var refs_r: Variant = settings.call("get_value", "purchases", "refs", {})
		var vs_r := mm_r.get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/VehicleRow/VehicleSelect") as OptionButton
		_check(not (dbg_r.get("unlocked", {}) as Dictionary).has("evan"),
				"P1-1: revoked array removes evan from _unlocked")
		_check(refs_r is Dictionary and not (refs_r as Dictionary).has("evan"),
				"P1-1: revoked array removes evan from Settings purchases/refs")
		_check(vs_r != null and vs_r.get_item_text(4).ends_with("[LOCKED]"),
				"P1-1: revoked evan restores [LOCKED] badge")
		_check(str(settings.call("get_value", "gameplay", "vehicle", "")) == "auto",
				"P1-1: revoked selected EvanSkeleton snaps back to auto")
		settings.call("reload")
		var refs_r_disk: Variant = settings.call("get_value", "purchases", "refs", {})
		_check(refs_r_disk is Dictionary and not (refs_r_disk as Dictionary).has("evan"),
				"P1-1: revoked evan stays removed after Settings.reload()")
		mm_r.queue_free()
		await process_frame

		# 7. Finding 1: Dictionary aliasing must never skip saving revocations or later unlocks.
		settings.call("reset_defaults")
		settings.call("set_value", "purchases", "refs", {})
		settings.call("set_value", "purchases", "legacy_rides", false)
		settings.call("set_value", "gameplay", "vehicle", "auto")
		var mm_a := mm_ps.instantiate() as Control
		root.add_child(mm_a)
		await process_frame
		mm_a.call("_pay_merge_ref", "evan", "kp-evan-ZAR-00000000000000000000000000000008")
		mm_a.call("_pay_save_state")
		mm_a.call("_pay_handle_result", cfg_revoked)
		await process_frame
		settings.call("reload")
		var refs_alias_disk: Variant = settings.call("get_value", "purchases", "refs", {})
		_check(refs_alias_disk is Dictionary and not (refs_alias_disk as Dictionary).has("evan"),
				"Finding 1: mirror-loaded revoked ref stays removed after Settings.reload()")
		mm_a.queue_free()
		await process_frame

		# Subsequent unlock on the same instance after a mirror-seeded save must also persist.
		settings.call("reset_defaults")
		settings.call("set_value", "purchases", "refs", {})
		settings.call("set_value", "purchases", "legacy_rides", false)
		settings.call("set_value", "gameplay", "vehicle", "auto")
		var mm_a2 := mm_ps.instantiate() as Control
		root.add_child(mm_a2)
		await process_frame
		var unlock_evan := JSON.stringify({
			"ok": true,
			"cfg": {
				"ok": true,
				"enabled": true,
				"products": {
					"lea": {"label": "LEA UNICORN"},
					"bigben": {"label": "BIG-BEN F1"},
					"evan": {"label": "EVAN THE SKELETON"}
				},
				"donations": {}
			},
			"pending": {"product": "evan", "reference": "kp-evan-ZAR-00000000000000000000000000000007"},
			"pending_status": "valid"
		})
		var unlock_lea := JSON.stringify({
			"ok": true,
			"cfg": {
				"ok": true,
				"enabled": true,
				"products": {
					"lea": {"label": "LEA UNICORN"},
					"bigben": {"label": "BIG-BEN F1"},
					"evan": {"label": "EVAN THE SKELETON"}
				},
				"donations": {}
			},
			"pending": {"product": "lea", "reference": "kp-lea-ZAR-00000000000000000000000000000007"},
			"pending_status": "valid"
		})
		mm_a2.call("_pay_handle_result", unlock_evan)
		await process_frame
		mm_a2.call("_pay_handle_result", unlock_lea)
		await process_frame
		settings.call("reload")
		var refs_two_disk: Variant = settings.call("get_value", "purchases", "refs", {})
		_check(refs_two_disk is Dictionary and (refs_two_disk as Dictionary).has("evan") and (refs_two_disk as Dictionary).has("lea"),
				"Finding 1: second unlock after first persists both evan and lea after Settings.reload()")
		mm_a2.queue_free()
		await process_frame

	guard.call("restore", root, cfg_snap)
	print("PAYMENT PRICING: %d failure(s)" % _fail)
	quit(1 if _fail > 0 else 0)
