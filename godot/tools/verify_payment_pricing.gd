extends SceneTree
## Gate: Paystack supporter-unlock pricing contract (offline, source-level).
## Prices live ONLY in api/lib/pricing.cjs; the game and pay pages must never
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
	var pricing := _read("api/lib/pricing.cjs")
	_check(pricing.length() > 200, "pricing.cjs readable from repo root")
	_check(_has_word(pricing, "2000"), "Lea Unicorn = R20.00 (2000 ZAR cents present)")
	_check(_has_word(pricing, "100"), "Lea Unicorn = $1.00 (100 USD cents present)")
	_check(_has_word(pricing, "100000"), "Big Ben = R1000.00 (100000 ZAR cents present)")
	_check(_has_word(pricing, "5000"), "Big Ben = $50.00 (5000 USD cents present)")
	_check(pricing.contains("'LeaUnicorn'"), "product lea maps to vehicle LeaUnicorn")
	_check(pricing.contains("'AstonMartin'"), "product bigben maps to vehicle AstonMartin")
	_check(pricing.contains("kp-(lea|bigben)-(ZAR|USD)"), "reference grammar kp-<product>-<currency>-<uuid>")
	_check(pricing.contains("All proceeds go to developing Kiepie"), "support note: all proceeds fund development")
	_check(pricing.contains("tx.status === 'success'"), "payment assert requires success status")
	_check(pricing.contains("tx.amount === defs.prices[currency]"), "payment assert requires exact amount")
	_check(pricing.contains("tx.currency === currency"), "payment assert requires currency match")

	var main := _read("godot/src/ui/MainMenu.gd")
	_check(main.length() > 100, "MainMenu.gd readable")
	_check(main.contains("{\"LeaUnicorn\": \"lea\", \"AstonMartin\": \"bigben\"}"), "menu product map matches pricing map")
	_check(not _has_word(main, "2000"), "menu carries no hardcoded R20 amount")
	_check(not _has_word(main, "100000"), "menu carries no hardcoded R1000 amount")
	_check(main.contains("/api/paystack/config"), "menu loads paywall config from server")

	var callback := _read("pay/callback.html")
	_check(callback.contains("kp-(lea|bigben)-(ZAR|USD)"), "callback validates minted reference grammar")
	_check(callback.contains("All proceeds go to developing Kiepie"), "callback thanks player with proceeds note")
	_check(callback.contains("history.replaceState"), "callback scrubs reference from address bar")

	var start := _read("pay/start.html")
	_check(start.contains("/api/paystack/initialize"), "start page initializes checkout via server")
	_check(start.contains("checkout.paystack.com"), "start page only redirects to Paystack hosted checkout")
	_check(not _has_word(start, "2000") and not _has_word(start, "100000"), "start page carries no hardcoded amounts")

	var gates := _read("godot/tools/run_gates.sh")
	_check(gates.contains("run_gate payment_pricing"), "gate registered in run_gates.sh")

	print("PAYMENT PRICING: %d failure(s)" % _fail)
	quit(1 if _fail > 0 else 0)
