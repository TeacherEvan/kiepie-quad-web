extends SceneTree
## Gate: Dashboard visual overhaul — static transparent fire layers,
## on-demand rotating 3D vehicle turntable preview, abilities/stats sync,
## paylock preview inspection, reduced-motion freeze, and responsive mobile/desktop layout.

var _fail := 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		_fail += 1


func _initialize() -> void:
	await process_frame
	var guard := load("res://tools/_gate_settings_guard.gd") as GDScript
	var cfg_snap: Dictionary = guard.call("backup", root)
	var settings := root.get_node("Settings")
	settings.call("reset_defaults")
	settings.call("set_value", "gameplay", "vehicle", "auto")

	var mm_ps := load("res://scenes/MainMenu.tscn") as PackedScene
	_check(mm_ps != null, "MainMenu.tscn loads")
	if mm_ps == null:
		guard.call("restore", root, cfg_snap)
		quit(1)
		return

	var mm := mm_ps.instantiate() as Control
	root.add_child(mm)
	await process_frame

	# 1. Static transparent fire layers & non-blocking mouse filter
	var fire_bg := mm.get_node_or_null("FireBackdrop") as ColorRect
	var fire_veil := mm.get_node_or_null("FireVeil") as ColorRect
	_check(fire_bg != null and fire_bg.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and fire_bg.material is ShaderMaterial,
			"FireBackdrop exists with ShaderMaterial and MOUSE_FILTER_IGNORE")
	_check(fire_veil != null and fire_veil.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and fire_veil.material is ShaderMaterial,
			"FireVeil exists with ShaderMaterial and MOUSE_FILTER_IGNORE")
	if fire_bg != null and fire_bg.material is ShaderMaterial:
		var sh := (fire_bg.material as ShaderMaterial).shader
		_check(sh != null and sh.resource_path.ends_with("dashboard_fire.gdshader"),
				"FireBackdrop uses dashboard_fire.gdshader")

	# 2. On-demand contract: 3D preview is HIDDEN and disabled on boot
	var scroll_box := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox") as BoxContainer
	var showcase := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard") as Control
	var showcase_body := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody") as BoxContainer
	var card := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/Card") as Control
	var btn_toggle := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/BtnPreviewToggle") as Button
	var btn_close := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/TopRow/BtnPreviewClose") as Button
	var btn_prev := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/BtnPreviewPrev") as Button
	var btn_next := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/BtnPreviewNext") as Button
	var btn_act := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/BtnPreviewAction") as Button
	var stage := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame/PreviewViewportContainer") as Control
	var vp := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame/PreviewViewportContainer/PreviewViewport") as SubViewport
	var disp := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame/PreviewViewportContainer/PreviewDisplay") as TextureRect
	var vs := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/VehicleRow/VehicleSelect") as OptionButton

	_check(showcase != null and not showcase.visible and card != null and card.visible,
			"On boot: ShowcaseCard is hidden and Card is visible")
	_check(not bool(mm.call("is_vehicle_preview_open")),
			"On boot: MainMenu.is_vehicle_preview_open() is false")
	_check(vp != null and vp.own_world_3d and vp.transparent_bg and vp.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"On boot: PreviewViewport is UPDATE_DISABLED with isolated transparent_bg 3D world")
	_check(disp != null and disp.texture != null,
			"PreviewDisplay TextureRect is bound to PreviewViewport texture")
	_check(stage != null and stage.call("get_active_model") == null,
			"On boot: no 3D vehicle model is loaded until preview is selected")

	# Selecting a vehicle while preview is closed updates Settings without opening 3D preview
	vs.select(2)
	vs.item_selected.emit(2)
	await process_frame
	_check(not showcase.visible and str(settings.call("preferred_vehicle")) == "PogoNardus",
			"VehicleSelect updates Settings without auto-opening ShowcaseCard")

	# 3. Mobile 390px horizontal fit & keyboard focus contract
	_check(showcase != null and showcase.get_combined_minimum_size().x <= 366.0,
			"ShowcaseCard fits 390px portrait (min_x=%.1f <= 366)" % (showcase.get_combined_minimum_size().x if showcase else 999.0))
	_check(card != null and card.get_combined_minimum_size().x <= 366.0,
			"Card fits 390px portrait (min_x=%.1f <= 366)" % (card.get_combined_minimum_size().x if card else 999.0))
	for b in [btn_toggle, btn_close, btn_prev, btn_next, btn_act]:
		_check(b != null and b.focus_mode == Control.FOCUS_ALL and b.get_theme_stylebox("focus") != null,
				"Showcase button %s has FOCUS_ALL + focus stylebox" % (b.name if b else "null"))

	# 4. Clicking BtnPreviewToggle opens ShowcaseCard, enables viewport, and loads 3D model
	btn_toggle.pressed.emit()
	await process_frame
	_check(showcase.visible and bool(mm.call("is_vehicle_preview_open"))
			and vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
			"Clicking BtnPreviewToggle opens ShowcaseCard and activates PreviewViewport")

	var veh_name := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/TitleBox/VehicleName") as Label
	var veh_role := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/TitleBox/VehicleRole") as Label
	var slot_p := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotPrimary/VBox/Title") as Label
	var slot_h := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotHeavy/VBox/Title") as Label
	var slot_s := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotSpecial/VBox/Title") as Label

	var cannons_script := load("res://src/game/SideCannons.gd") as GDScript
	var expected_vehicles := [
		{"idx": 1, "id": &"KiepieBike", "prof": "bike", "name": "KIEPIE QUAD"},
		{"idx": 2, "id": &"PogoNardus", "prof": "pogo", "name": "NARDUS"},
		{"idx": 3, "id": &"AstonMartin", "prof": "aston", "name": "BIG-BEN F1"},
		{"idx": 4, "id": &"EvanSkeleton", "prof": "evan", "name": "EVAN THE SKELETON"},
		{"idx": 5, "id": &"LeaUnicorn", "prof": "lea", "name": "LEA UNICORN"},
	]
	var sc_probe := Node3D.new()
	sc_probe.set_script(cannons_script)
	for spec in expected_vehicles:
		vs.select(int(spec["idx"]))
		vs.item_selected.emit(int(spec["idx"]))
		await process_frame
		sc_probe.set("weapon_profile", str(spec["prof"]))
		var active_v: Variant = stage.call("get_active_vehicle") if stage else &""
		var model_n: Variant = stage.call("get_active_model") if stage else null
		_check(active_v == spec["id"] and model_n != null,
				"Selecting %s loads 3D model on turntable" % str(spec["name"]))
		_check(veh_name != null and veh_name.text == str(spec["name"]) and veh_role != null and veh_role.text != "",
				"Showcase updates title & role for %s" % str(spec["name"]))
		var w1 := str(sc_probe.call("weapon_display_name", "primary"))
		var w2 := str(sc_probe.call("weapon_display_name", "rocket"))
		var w3 := str(sc_probe.call("weapon_display_name", "meteor"))
		_check(slot_p != null and slot_p.text.find(w1) >= 0
				and slot_h != null and slot_h.text.find(w2) >= 0
				and slot_s != null and slot_s.text.find(w3) >= 0,
				"Abilities match SideCannons weapon names for %s (%s / %s / %s)" % [str(spec["name"]), w1, w2, w3])
	sc_probe.free()

	# 5. Turntable auto-rotates normally and freezes under reduced motion
	var yaw0 := float(stage.call("get_turntable_yaw"))
	for _i in range(4):
		await process_frame
	var yaw1 := float(stage.call("get_turntable_yaw"))
	_check(absf(yaw1 - yaw0) > 0.005, "Turntable auto-rotates when reduced_motion is false (dy=%.4f)" % absf(yaw1 - yaw0))

	settings.call("set_value", "gameplay", "reduced_motion", true)
	await process_frame
	var yaw_rm0 := float(stage.call("get_turntable_yaw"))
	for _i in range(4):
		await process_frame
	var yaw_rm1 := float(stage.call("get_turntable_yaw"))
	var fire_motion := float((fire_bg.material as ShaderMaterial).get_shader_parameter("u_motion"))
	_check(absf(yaw_rm1 - yaw_rm0) < 0.0001 and is_zero_approx(fire_motion),
			"Reduced motion freezes both turntable (dy=%.6f) and fire shader (u_motion=%.2f)" % [absf(yaw_rm1 - yaw_rm0), fire_motion])
	settings.call("set_value", "gameplay", "reduced_motion", false)

	# 6. Paywall locked ride preview via BtnPreviewNext keeps Settings unchanged
	settings.call("set_value", "gameplay", "vehicle", "KiepieBike")
	vs.select(1)
	vs.item_selected.emit(1)
	await process_frame
	var cfg_json := JSON.stringify({
		"ok": true,
		"cfg": {
			"ok": true,
			"enabled": true,
			"products": {"lea": {"label": "LEA UNICORN"}, "bigben": {"label": "BIG-BEN F1"}},
			"donations": {"paypal": "", "wise": ""}
		},
		"pending": null,
		"pending_status": "none"
	})
	mm.call("_pay_handle_result", cfg_json)
	await process_frame
	btn_next.pressed.emit()
	await process_frame
	btn_next.pressed.emit()
	await process_frame
	_check(stage.call("get_active_vehicle") == &"AstonMartin"
			and btn_act != null and btn_act.visible,
			"BtnPreviewNext previews locked AstonMartin and shows BtnPreviewAction")
	_check(str(settings.call("preferred_vehicle")) == "PogoNardus",
			"Previewing locked ride leaves Settings.preferred_vehicle() on last unlocked ride")

	# 7. Responsive layout checks (desktop split, mobile portrait, mobile landscape inspector)
	var safe_m := mm.get_node_or_null("SafeMargin")
	mm.call("_apply_responsive_layout", Vector2(1280, 720), safe_m)
	await process_frame
	_check(scroll_box != null and not scroll_box.vertical and card.visible and showcase.visible,
			"Desktop 1280x720 with preview open shows side-by-side 2-column layout")

	mm.call("_apply_responsive_layout", Vector2(390, 844), safe_m)
	await process_frame
	_check(not card.visible and showcase.visible and showcase_body != null and showcase_body.vertical,
			"Mobile portrait 390x844 with preview open shows full-screen vertical ShowcaseCard")

	mm.call("_apply_responsive_layout", Vector2(844, 390), safe_m)
	await process_frame
	_check(not card.visible and showcase.visible and showcase_body != null and not showcase_body.vertical,
			"Mobile landscape 844x390 with preview open uses 2-pane horizontal inspector")

	# 8. Closing preview hides ShowcaseCard, restores Card, and disables PreviewViewport
	btn_close.pressed.emit()
	await process_frame
	_check(not showcase.visible and card.visible and vp.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"Clicking BtnPreviewClose closes ShowcaseCard, restores Card, and disables PreviewViewport")

	var btn_extra_games := mm.get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/BtnExtraGames") as Button
	_check(btn_extra_games != null and btn_extra_games.visible and btn_extra_games.text == "EXTRA GAMES",
			"BtnExtraGames exists, is visible, and has EXTRA GAMES label")
	_check(btn_extra_games != null and btn_extra_games.focus_mode == Control.FOCUS_ALL
			and btn_extra_games.get_theme_stylebox("focus") != null,
			"BtnExtraGames has FOCUS_ALL + focus stylebox")
	_check(str(mm.call("_extra_games_url")) == "https://shape-keeper.vercel.app",
			"BtnExtraGames targets canonical ShapeKeeper URL")

	mm.queue_free()
	await process_frame
	guard.call("restore", root, cfg_snap)
	print("DASHBOARD VERIFY: %d failure(s)" % _fail)
	quit(1 if _fail > 0 else 0)
