extends SceneTree
# Builds the three front-end scenes (MainMenu / LobbyMenu / SettingsMenu).
# Scenes are generated, never hand-edited:
#   godot-4.3 --headless --path godot -s tools/build_menus.gd

const OUT_MAIN := "res://scenes/MainMenu.tscn"
const OUT_LOBBY := "res://scenes/LobbyMenu.tscn"
const OUT_SETTINGS := "res://scenes/SettingsMenu.tscn"

const UI := preload("res://src/ui/UiTheme.gd")
const ACCENT := UI.ACCENT
const TEXT := UI.TEXT
const MUTED := UI.MUTED
const GOLD := UI.GOLD
const INFO := UI.INFO

var _failed := false


# --------------------------------------------------------- style helpers ---
# Delegated to UiTheme so menus and arena share one token system.

func _chip(bg := Color(0.075, 0.085, 0.105, 0.80),
		border := Color(1.0, 1.0, 1.0, 0.08)) -> StyleBoxFlat:
	return UI.chip(bg, border, 12)


func _style_button(btn: Button, accent: Color) -> void:
	# Landscape phone friendly: every touch target stays at least 52 px tall.
	UI.style_button(btn, accent, 16, 52.0)


# ------------------------------------------------------------ node helpers ---

func _full(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0.0
	c.offset_top = 0.0
	c.offset_right = 0.0
	c.offset_bottom = 0.0


func _bg(color: Color) -> ColorRect:
	var r := ColorRect.new()
	r.name = "Background"
	r.color = color
	_full(r)
	return r


func _margin() -> MarginContainer:
	var m := MarginContainer.new()
	m.name = "SafeMargin"
	_full(m)
	m.set("theme_override_constants/margin_left", 40)
	m.set("theme_override_constants/margin_top", 28)
	m.set("theme_override_constants/margin_right", 40)
	m.set("theme_override_constants/margin_bottom", 28)
	return m


func _vbox(name: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.name = name
	v.add_theme_constant_override("separation", 12)
	return v


func _hbox(name: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.name = name
	h.add_theme_constant_override("separation", 10)
	return h


func _label(name: String, text: String, size := 16, color := TEXT) -> Label:
	var l := Label.new()
	l.name = name
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(name: String, text: String, accent := ACCENT) -> Button:
	var b := Button.new()
	b.name = name
	b.text = text
	# Hybrid target: navigation buttons must be keyboard-reachable. Touch-only
	# gameplay buttons keep FOCUS_NONE (see verify_touch.gd).
	b.focus_mode = Control.FOCUS_ALL
	_style_button(b, accent)
	return b


func _option(name: String, labels: Array) -> OptionButton:
	var o := OptionButton.new()
	o.name = name
	for label in labels:
		o.add_item(str(label))
	UI.style_button(o, UI.INFO, 15, 48.0)
	o.custom_minimum_size = Vector2(0.0, 48.0)
	return o


func _slider(name: String, min_v: float, max_v: float, step: float, value: float) -> HSlider:
	var s := HSlider.new()
	s.name = name
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	UI.style_slider(s, 48.0)
	s.custom_minimum_size = Vector2(96.0, 48.0)
	return s


func _check(name: String, text: String, pressed: bool) -> CheckBox:
	var c := CheckBox.new()
	c.name = name
	c.text = text
	c.set_pressed_no_signal(pressed)
	UI.style_button(c, UI.OK, 15, 48.0)
	c.custom_minimum_size = Vector2(0.0, 48.0)
	return c


func _line(name: String, text: String, placeholder: String) -> LineEdit:
	var le := LineEdit.new()
	le.name = name
	le.text = text
	le.placeholder_text = placeholder
	UI.style_line(le, 48.0)
	le.custom_minimum_size = Vector2(0.0, 48.0)
	return le


func _value_label(name: String, text: String) -> Label:
	var l := _label(name, text, 15, GOLD)
	l.custom_minimum_size = Vector2(54.0, 32.0)
	UI.apply_tabular_numeric(l, 54.0)
	return l


func _color_picker(name: String, hex: String) -> ColorPickerButton:
	var cp := ColorPickerButton.new()
	cp.name = name
	cp.color = Color.from_string(hex, Color(1.0, 0.48, 0.10))
	UI.style_button(cp, UI.GOLD, 15, 48.0)
	cp.custom_minimum_size = Vector2(0.0, 48.0)
	return cp


func _setting_row(name: String, label_text: String, control: Control) -> HBoxContainer:
	var row := _hbox(name)
	var lbl := _label("RowLabel", label_text, 14, TEXT)
	lbl.custom_minimum_size = Vector2(96.0, 32.0)
	row.add_child(lbl)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _slider_row(name: String, label_text: String, slider: HSlider, value_label: Label) -> HBoxContainer:
	var row := _hbox(name)
	var lbl := _label("RowLabel", label_text, 14, TEXT)
	lbl.custom_minimum_size = Vector2(96.0, 32.0)
	row.add_child(lbl)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	row.add_child(value_label)
	return row


func _section_header(name: String, text: String) -> Label:
	var l := _label(name, text, 15, GOLD)
	l.custom_minimum_size = Vector2(0.0, 34.0)
	return l


# ----------------------------------------------------------------- saving ---

func _own_all(node: Node, owner: Node) -> void:
	for c in node.get_children():
		c.owner = owner
		_own_all(c, owner)


func _save(root: Node, out: String) -> void:
	_own_all(root, root)
	var scene := PackedScene.new()
	var ok := scene.pack(root) == OK
	if not ok:
		printerr("pack failed: ", out)
	_failed = _failed or not ok
	if ok:
		ok = ResourceSaver.save(scene, out) == OK
		if not ok:
			printerr("save failed: ", out)
		_failed = _failed or not ok
	if ok:
		print("saved ", out)
	# Temporary build nodes are not part of the running tree - release their
	# rendering resources before exiting the headless process.
	root.free()


# ------------------------------------------------------------------- build ---

func _initialize() -> void:
	_build_main()
	_build_lobby()
	_build_settings()
	_verify()
	quit(1 if _failed else 0)


func _fire_layer(name: String, layer_mode: float, intensity: float) -> ColorRect:
	var r := ColorRect.new()
	r.name = name
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full(r)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/ui/dashboard_fire.gdshader")
	mat.set_shader_parameter("u_layer_mode", layer_mode)
	mat.set_shader_parameter("u_intensity", intensity)
	mat.set_shader_parameter("u_motion", 0.35)
	mat.set_shader_parameter("u_time", 2.4)
	mat.set_shader_parameter("u_accent_tint", Color(1.0, 0.52, 0.14, 1.0))
	r.material = mat
	return r


func _stat_col(name: String, label_text: String, bar_name: String, val: float) -> VBoxContainer:
	var col := _vbox(name)
	col.add_theme_constant_override("separation", 3)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl := _label("Label", label_text, 11, MUTED)
	lbl.clip_text = true
	col.add_child(lbl)
	var bar := ProgressBar.new()
	bar.name = bar_name
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = val
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 8.0)
	bar.add_theme_stylebox_override("background", UI.bar_track())
	bar.add_theme_stylebox_override("fill", UI.bar_fill(ACCENT))
	col.add_child(bar)
	return col


func _ability_slot(name: String, title_text: String, desc_text: String, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = name
	p.add_theme_stylebox_override("panel", UI.ability_chip(accent))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := _vbox("VBox")
	box.add_theme_constant_override("separation", 2)
	p.add_child(box)
	var t := _label("Title", title_text, 13, GOLD)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(t)
	var d := _label("Desc", desc_text, 12, TEXT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(d)
	return p


func _window_panel(name: String) -> PanelContainer:
	## One overlay "parent window" surface (PLAY / MENU). Hidden until opened;
	## the dashboard launches it instead of stacking every action in one column.
	var panel := PanelContainer.new()
	panel.name = name
	var style := UI.glass_card()
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 14.0
	panel.add_theme_stylebox_override("panel", style)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.visible = false
	var vbox := _vbox("VBox")
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	return panel


func _window_top_row(vbox: VBoxContainer, title_text: String, close_name: String) -> void:
	var top := _hbox("TopRow")
	top.add_theme_constant_override("separation", 8)
	var wtitle := _label("Title", title_text, 20, GOLD)
	wtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	wtitle.clip_text = true
	top.add_child(wtitle)
	var close := _button(close_name, "CLOSE", Color(0.55, 0.60, 0.70))
	close.clip_text = true
	close.custom_minimum_size = Vector2(104.0, 44.0)
	top.add_child(close)
	vbox.add_child(top)


func _build_window_layer() -> Control:
	## WindowLayer sits above the dashboard (and the fire veil) and holds the
	## PlayWindow and MenuWindow parent windows, stacked + centred with an
	## internal scroll so landscape phones (844x390) can still reach every row.
	var layer := Control.new()
	layer.name = "WindowLayer"
	_full(layer)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.visible = false

	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = Color(0.016, 0.022, 0.038, 0.8)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_full(scrim)
	layer.add_child(scrim)

	var win_scroll := ScrollContainer.new()
	win_scroll.name = "WindowScroll"
	win_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_full(win_scroll)
	layer.add_child(win_scroll)

	var pad := MarginContainer.new()
	pad.name = "WindowPad"
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.set("theme_override_constants/margin_left", 18)
	pad.set("theme_override_constants/margin_top", 14)
	pad.set("theme_override_constants/margin_right", 18)
	pad.set("theme_override_constants/margin_bottom", 14)
	win_scroll.add_child(pad)

	var stack := VBoxContainer.new()
	stack.name = "WindowStack"
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 12)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_child(stack)

	# --- PLAY window: every way to start a run in one parent window.
	var play := _window_panel("PlayWindow")
	var play_vbox := play.get_node("VBox") as VBoxContainer
	_window_top_row(play_vbox, "PLAY", "BtnPlayClose")
	var play_hint := _label("PlayModeHint", "BATTLE ROYALE  ·  ARENA COMBAT · ROCKETS & METEORS", 12, MUTED)
	play_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	play_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	play_vbox.add_child(play_hint)
	var btn_solo := _button("BtnSoloArena", "SOLO ARENA (OFFLINE)", Color(0.28, 0.78, 0.56))
	btn_solo.clip_text = true
	play_vbox.add_child(btn_solo)
	play_vbox.add_child(_button("BtnCreate", "CREATE LOBBY"))
	play_vbox.add_child(_button("BtnJoinAuto", "JOIN AUTO"))
	var join_row := _hbox("JoinRow")
	var code := _line("CodeField", "", "ROOM CODE")
	code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(code)
	var join_btn := _button("BtnJoinCode", "JOIN", Color(0.42, 0.62, 1.0))
	join_btn.custom_minimum_size = Vector2(120.0, 52.0)
	join_row.add_child(join_btn)
	play_vbox.add_child(join_row)
	stack.add_child(play)

	# --- MENU window: options, extra games, install and supporter unlocks.
	var menu := _window_panel("MenuWindow")
	var menu_vbox := menu.get_node("VBox") as VBoxContainer
	_window_top_row(menu_vbox, "MENU", "BtnMenuClose")
	menu_vbox.add_child(_button("BtnSettings", "SETTINGS", Color(0.55, 0.60, 0.70)))
	var btn_extra_games := _button("BtnExtraGames", "EXTRA GAMES", Color(0.28, 0.62, 0.96))
	btn_extra_games.clip_text = true
	btn_extra_games.tooltip_text = "Play ShapeKeeper (opens in a new tab)"
	menu_vbox.add_child(btn_extra_games)
	var btn_install := _button("BtnInstall", "INSTALL FOR OFFLINE PLAY", Color(0.32, 0.72, 1.0))
	btn_install.clip_text = true
	btn_install.visible = false
	menu_vbox.add_child(btn_install)
	var support_header := _section_header("SupportHeader", "SUPPORTER UNLOCKS")
	support_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	support_header.visible = false
	menu_vbox.add_child(support_header)
	var pay_status := _label("PayStatus", "", 12, GOLD)
	pay_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pay_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pay_status.visible = false
	menu_vbox.add_child(pay_status)
	var btn_support := _button("BtnSupport", "SUPPORT · UNLOCK RIDES")
	btn_support.visible = false
	menu_vbox.add_child(btn_support)
	var btn_donate := _button("BtnDonate", "DONATE TO DEVELOPMENT", Color(0.55, 0.60, 0.70))
	btn_donate.visible = false
	menu_vbox.add_child(btn_donate)
	stack.add_child(menu)

	return layer


func _build_main() -> void:
	var root := Control.new()
	root.name = "MainMenu"
	root.set_script(load("res://src/ui/MainMenu.gd"))
	_full(root)
	root.add_child(_bg(Color(0.024, 0.031, 0.052, 1.0)))
	root.add_child(_fire_layer("FireBackdrop", 0.0, 0.88))

	var margin := _margin()
	root.add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(scroll)

	var scroll_box := BoxContainer.new()
	scroll_box.name = "ScrollBox"
	scroll_box.vertical = true
	scroll_box.alignment = BoxContainer.ALIGNMENT_CENTER
	scroll_box.add_theme_constant_override("separation", 16)
	scroll_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(scroll_box)

	var card := PanelContainer.new()
	card.name = "Card"
	var card_style := UI.glass_card()
	card_style.content_margin_left = 24.0
	card_style.content_margin_right = 24.0
	card_style.content_margin_top = 18.0
	card_style.content_margin_bottom = 18.0
	card.add_theme_stylebox_override("panel", card_style)
	card.custom_minimum_size = Vector2(0.0, 0.0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scroll_box.add_child(card)

	var vbox := _vbox("VBox")
	card.add_child(vbox)

	# Slim dashboard: header row with the MENU launcher, mode + ride pickers and
	# the two primary ways to play. Secondary features live in WindowLayer's
	# PlayWindow / MenuWindow parent windows (opened by BtnPlayOnline / BtnMenu).
	var card_header_row := _hbox("HeaderRow")
	card_header_row.add_theme_constant_override("separation", 10)
	var title := _label("Title", "KIEPIE QUAD", 38, GOLD)
	title.label_settings = UI.title_settings(38, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.clip_text = true
	card_header_row.add_child(title)
	var btn_menu := _button("BtnMenu", "MENU", GOLD)
	btn_menu.clip_text = true
	btn_menu.custom_minimum_size = Vector2(104.0, 44.0)
	btn_menu.tooltip_text = "Settings, extra games, install and support"
	card_header_row.add_child(btn_menu)
	vbox.add_child(card_header_row)

	var subtitle := _label("Subtitle", "BATTLE ROYALE  ·  DEATH RACE", 14, MUTED)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(subtitle)

	var status := _label("Status", "Connecting…", 15, INFO)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(0.0, 44.0)
	vbox.add_child(status)

	var btn_retry := _button("BtnRetry", "RETRY CONNECTION", UI.WARN)
	btn_retry.visible = false
	vbox.add_child(btn_retry)

	var sep := HSeparator.new()
	sep.name = "Sep"
	vbox.add_child(sep)

	var mode_row := _hbox("ModeRow")
	var btn_br := _button("BtnModeBattleRoyale", "BATTLE ROYALE", ACCENT)
	btn_br.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_br.clip_text = true
	mode_row.add_child(btn_br)
	var btn_dr := _button("BtnModeDeathRace", "DEATH RACE", Color(0.36, 0.44, 0.56))
	btn_dr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_dr.clip_text = true
	mode_row.add_child(btn_dr)
	vbox.add_child(mode_row)

	var vehicle_row := _hbox("VehicleRow")
	var ride_lbl := _label("RideLabel", "RIDE", 14, MUTED)
	ride_lbl.custom_minimum_size = Vector2(54.0, 32.0)
	vehicle_row.add_child(ride_lbl)
	var veh_opt := _option("VehicleSelect", ["AUTO (DEAL)", "KIEPIE QUAD", "NARDUS", "BIG-BEN F1", "EVAN THE SKELETON", "LEA UNICORN"])
	veh_opt.focus_mode = Control.FOCUS_ALL
	veh_opt.clip_text = true
	veh_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vehicle_row.add_child(veh_opt)
	vbox.add_child(vehicle_row)

	var btn_preview_toggle := _button("BtnPreviewToggle", "3D GARAGE · PREVIEW", GOLD)
	btn_preview_toggle.clip_text = true
	btn_preview_toggle.custom_minimum_size = Vector2(0.0, 44.0)
	vbox.add_child(btn_preview_toggle)

	var play_row := BoxContainer.new()
	play_row.name = "PlayRow"
	play_row.vertical = false
	play_row.add_theme_constant_override("separation", 10)
	var btn_practice := _button("BtnPractice", "PRACTICE (FREE RIDE)")
	btn_practice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_practice.clip_text = true
	play_row.add_child(btn_practice)
	var btn_play_online := _button("BtnPlayOnline", "PLAY ONLINE", Color(0.28, 0.78, 0.56))
	btn_play_online.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_play_online.clip_text = true
	play_row.add_child(btn_play_online)
	vbox.add_child(play_row)

	var footer := _label("Footer", "W/A/S/D drive  ·  Q/E dodge  ·  SPACE handbrake  ·  F fire  ·  TAB/1-3 weapon", 12, MUTED)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(footer)

	var showcase := PanelContainer.new()
	showcase.name = "ShowcaseCard"
	showcase.visible = false
	showcase.add_theme_stylebox_override("panel", UI.glass_card())
	showcase.custom_minimum_size = Vector2(0.0, 0.0)
	showcase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	showcase.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scroll_box.add_child(showcase)

	var svbox := _vbox("VBox")
	svbox.add_theme_constant_override("separation", 8)
	showcase.add_child(svbox)

	var top_row := _hbox("TopRow")
	top_row.add_theme_constant_override("separation", 8)
	var btn_close := _button("BtnPreviewClose", "< BACK", Color(0.55, 0.60, 0.70))
	btn_close.clip_text = true
	btn_close.custom_minimum_size = Vector2(104.0, 44.0)
	top_row.add_child(btn_close)
	var garage_title := _label("GarageTitle", "3D VEHICLE GARAGE", 13, GOLD)
	garage_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	garage_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	garage_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	garage_title.clip_text = true
	top_row.add_child(garage_title)
	svbox.add_child(top_row)

	var showcase_body := BoxContainer.new()
	showcase_body.name = "ShowcaseBody"
	showcase_body.vertical = true
	showcase_body.add_theme_constant_override("separation", 10)
	showcase_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svbox.add_child(showcase_body)

	var stage_col := _vbox("StageCol")
	stage_col.add_theme_constant_override("separation", 6)
	stage_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	showcase_body.add_child(stage_col)

	var header_row := _hbox("HeaderRow")
	header_row.add_theme_constant_override("separation", 8)
	var btn_prev := _button("BtnPreviewPrev", "<", GOLD)
	btn_prev.custom_minimum_size = Vector2(44.0, 44.0)
	header_row.add_child(btn_prev)
	var title_box := _vbox("TitleBox")
	title_box.add_theme_constant_override("separation", 2)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var veh_name := _label("VehicleName", "KIEPIE QUAD", 20, GOLD)
	veh_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	veh_name.clip_text = true
	title_box.add_child(veh_name)
	var veh_role := _label("VehicleRole", "SPORT ATV  ·  BALANCED ASSAULT", 12, MUTED)
	veh_role.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	veh_role.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_box.add_child(veh_role)
	header_row.add_child(title_box)
	var btn_next := _button("BtnPreviewNext", ">", GOLD)
	btn_next.custom_minimum_size = Vector2(44.0, 44.0)
	header_row.add_child(btn_next)
	stage_col.add_child(header_row)

	var stage_frame := PanelContainer.new()
	stage_frame.name = "StageFrame"
	var stage_style := UI.chip(Color(0.028, 0.036, 0.058, 0.56), Color(1.0, 0.72, 0.30, 0.24), 14)
	stage_style.content_margin_left = 0.0
	stage_style.content_margin_right = 0.0
	stage_style.content_margin_top = 0.0
	stage_style.content_margin_bottom = 0.0
	stage_frame.add_theme_stylebox_override("panel", stage_style)
	stage_frame.custom_minimum_size = Vector2(0.0, 196.0)
	stage_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_col.add_child(stage_frame)

	var vp_cont := Control.new()
	vp_cont.name = "PreviewViewportContainer"
	vp_cont.set_script(load("res://src/ui/VehiclePreviewStage.gd"))
	vp_cont.clip_contents = true
	vp_cont.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_cont.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vp_cont.mouse_filter = Control.MOUSE_FILTER_STOP
	stage_frame.add_child(vp_cont)

	var sub_vp := SubViewport.new()
	sub_vp.name = "PreviewViewport"
	sub_vp.size = Vector2i(512, 320)
	sub_vp.own_world_3d = true
	sub_vp.transparent_bg = true
	sub_vp.handle_input_locally = false
	sub_vp.msaa_3d = Viewport.MSAA_DISABLED
	sub_vp.use_hdr_2d = false
	sub_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp_cont.add_child(sub_vp)

	var preview_disp := TextureRect.new()
	preview_disp.name = "PreviewDisplay"
	_full(preview_disp)
	preview_disp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_disp.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview_disp.stretch_mode = TextureRect.STRETCH_SCALE
	vp_cont.add_child(preview_disp)

	var overlay := Control.new()
	overlay.name = "StageOverlay"
	_full(overlay)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_frame.add_child(overlay)

	var badge := _label("StatusBadge", "SELECTED RIDE", 11, UI.OK)
	badge.position = Vector2(10.0, 8.0)
	overlay.add_child(badge)

	var drag_hint := _label("DragHint", "DRAG TO SPIN", 11, MUTED)
	drag_hint.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	drag_hint.offset_left = -130.0
	drag_hint.offset_top = -24.0
	drag_hint.offset_right = -10.0
	drag_hint.offset_bottom = -6.0
	drag_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	overlay.add_child(drag_hint)

	var info_col := _vbox("InfoCol")
	info_col.add_theme_constant_override("separation", 6)
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	showcase_body.add_child(info_col)

	var stats_row := _hbox("StatsRow")
	stats_row.add_theme_constant_override("separation", 10)
	stats_row.add_child(_stat_col("RateStat", "FIRE RATE", "RateBar", 80.0))
	stats_row.add_child(_stat_col("ImpactStat", "IMPACT", "ImpactBar", 64.0))
	stats_row.add_child(_stat_col("AccuracyStat", "ACCURACY", "AccuracyBar", 68.0))
	info_col.add_child(stats_row)

	var ab_box := _vbox("AbilitiesBox")
	ab_box.add_theme_constant_override("separation", 6)
	ab_box.add_child(_ability_slot("SlotPrimary", "[1] MACHINE GUN", "Twin rapid cannons (0.20s fire rate)", ACCENT))
	ab_box.add_child(_ability_slot("SlotHeavy", "[2] ROCKET LAUNCHER", "Lethal direct hit · 90% blast in 4.5m (1.5s CD)", ACCENT))
	ab_box.add_child(_ability_slot("SlotSpecial", "[3] LIGHTNING STRIKE", "Targeted sky bolt · 3.5x AOE in 7.5m (6.0s CD)", ACCENT))
	var passive := _label("AbilityPassive", "TRAIT: Twin jet afterburner + rollover-immune Q/E cartwheel dodge", 12, INFO)
	passive.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ab_box.add_child(passive)
	info_col.add_child(ab_box)

	var btn_preview_action := _button("BtnPreviewAction", "UNLOCK RIDE", GOLD)
	btn_preview_action.clip_text = true
	btn_preview_action.visible = false
	btn_preview_action.custom_minimum_size = Vector2(0.0, 44.0)
	info_col.add_child(btn_preview_action)

	var main_pad := Control.new()
	main_pad.name = "BottomPad"
	main_pad.custom_minimum_size = Vector2(0.0, 52.0)
	scroll_box.add_child(main_pad)

	root.add_child(_fire_layer("FireVeil", 1.0, 0.55))
	root.add_child(_build_window_layer())

	_save(root, OUT_MAIN)


func _build_lobby() -> void:
	var root := Control.new()
	root.name = "LobbyMenu"
	root.set_script(load("res://src/ui/LobbyMenu.gd"))
	_full(root)
	root.add_child(_bg(Color(0.035, 0.045, 0.065, 1.0)))

	var margin := _margin()
	root.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(scroll)
	var vbox := _vbox("VBox")
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	var top := _hbox("TopBar")
	var title := _label("Title", "LOBBY", 28, GOLD)
	title.label_settings = UI.title_settings(28, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var leave := _button("BtnLeave", "LEAVE", Color(1.0, 0.42, 0.32))
	leave.custom_minimum_size = Vector2(120.0, 52.0)
	top.add_child(leave)
	vbox.add_child(top)

	var code_row := _hbox("CodeRow")
	code_row.add_child(_label("CodeLabel", "ROOM CODE", 15, MUTED))
	var code := _line("CodeField", "", "—")
	code.editable = false
	code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_row.add_child(code)
	var copy := _button("BtnCopy", "COPY", Color(0.55, 0.60, 0.70))
	copy.custom_minimum_size = Vector2(100.0, 52.0)
	code_row.add_child(copy)
	vbox.add_child(code_row)

	var status := _label("Status", "Connecting…", 15, INFO)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(0.0, 30.0)
	vbox.add_child(status)

	var players_label := _label("PlayersLabel", "RIDERS  0 / 8", 16, GOLD)
	vbox.add_child(players_label)
	vbox.add_child(_vbox("PlayerList"))

	vbox.add_child(_button("BtnReady", "NOT READY", Color(0.42, 0.62, 1.0)))

	var host_panel := _vbox("HostPanel")
	host_panel.add_child(_button("BtnStart", "START MATCH", Color(0.35, 0.90, 0.55)))
	host_panel.add_child(_section_header("HostTitle", "HOST SETTINGS"))
	host_panel.add_child(_setting_row("GameModeRow", "Game mode", _option("GameMode", ["Battle Royale", "Death Race"])))
	host_panel.add_child(_setting_row("LapTargetRow", "Race laps", _option("LapTarget", ["2", "3", "5"])))
	host_panel.add_child(_setting_row("KillTargetRow", "Eliminations", _option("KillTarget", ["3", "5", "10", "15", "20"])))
	host_panel.add_child(_setting_row("MaxPlayersRow", "Max riders", _option("MaxPlayers", ["2", "3", "4", "5", "6", "7", "8"])))
	host_panel.add_child(_setting_row("RespawnRow", "Respawn", _option("RespawnDelay", ["1s", "2s", "2.5s", "3s", "4s", "5s"])))
	host_panel.add_child(_setting_row("MatchSecondsRow", "Time limit", _option("MatchSeconds", ["Unlimited", "3 min", "5 min", "10 min"])))
	host_panel.add_child(_setting_row("DamageRow", "Damage", _option("Damage", ["20", "30", "40", "50"])))
	host_panel.add_child(_setting_row("PickupsRow", "Pickups", _check("Pickups", "", true)))
	vbox.add_child(host_panel)
	# Web shell paints a fixed hint strip along the bottom; keep buttons clear of it.
	var lobby_pad := Control.new()
	lobby_pad.name = "BottomPad"
	lobby_pad.custom_minimum_size = Vector2(0.0, 60.0)
	vbox.add_child(lobby_pad)

	_save(root, OUT_LOBBY)


func _build_settings() -> void:
	var root := Control.new()
	root.name = "SettingsMenu"
	root.set_script(load("res://src/ui/SettingsMenu.gd"))
	_full(root)
	root.add_child(_bg(Color(0.035, 0.045, 0.065, 1.0)))

	var margin := _margin()
	root.add_child(margin)
	var vbox := _vbox("VBox")
	margin.add_child(vbox)

	var top := _hbox("TopBar")
	var title := _label("Title", "SETTINGS", 28, GOLD)
	title.label_settings = UI.title_settings(28, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var back := _button("BtnBack", "BACK", Color(0.55, 0.60, 0.70))
	back.custom_minimum_size = Vector2(110.0, 52.0)
	top.add_child(back)
	vbox.add_child(top)

	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var rows := _vbox("Rows")
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	scroll.add_child(rows)

	# ----- video
	rows.add_child(_section_header("VideoHeader", "VIDEO"))
	rows.add_child(_setting_row("QualityRow", "Quality", _option("Quality", ["Auto", "Low", "Medium", "High"])))
	rows.add_child(_slider_row("ResolutionScaleRow", "Resolution", _slider("ResolutionScale", 0.5, 1.0, 0.05, 1.0), _value_label("ResolutionScaleValue", "1.00")))
	rows.add_child(_setting_row("ShadowsRow", "Shadows", _check("Shadows", "", true)))
	rows.add_child(_slider_row("ParticlesRow", "Particles", _slider("Particles", 0.0, 1.0, 0.05, 1.0), _value_label("ParticlesValue", "1.00")))
	rows.add_child(_setting_row("GlowRow", "Glow", _check("Glow", "", true)))
	rows.add_child(_setting_row("FullscreenRow", "Fullscreen", _check("Fullscreen", "", true)))
	rows.add_child(_slider_row("FovRow", "Field of view", _slider("Fov", 50.0, 100.0, 1.0, 62.0), _value_label("FovValue", "62°")))
	rows.add_child(_setting_row("ShowFpsRow", "Show FPS", _check("ShowFps", "", false)))
	rows.add_child(_setting_row("MaxFpsRow", "Max FPS", _option("MaxFps", ["Unlimited", "30", "50", "60"])))

	# ----- audio
	rows.add_child(_section_header("AudioHeader", "AUDIO"))
	rows.add_child(_slider_row("MasterRow", "Master", _slider("Master", 0.0, 1.0, 0.05, 0.9), _value_label("MasterValue", "90%")))
	rows.add_child(_slider_row("SfxRow", "Effects", _slider("Sfx", 0.0, 1.0, 0.05, 0.9), _value_label("SfxValue", "90%")))
	rows.add_child(_slider_row("EngineRow", "Engine", _slider("Engine", 0.0, 1.0, 0.05, 0.7), _value_label("EngineValue", "70%")))
	rows.add_child(_slider_row("UiRow", "UI", _slider("Ui", 0.0, 1.0, 0.05, 0.6), _value_label("UiValue", "60%")))
	rows.add_child(_setting_row("MutedRow", "Mute all", _check("Muted", "", false)))

	# ----- controls
	rows.add_child(_section_header("ControlsHeader", "CONTROLS"))
	rows.add_child(_slider_row("SteerSensitivityRow", "Steering", _slider("SteerSensitivity", 0.3, 2.0, 0.05, 1.0), _value_label("SteerSensitivityValue", "1.00")))
	rows.add_child(_slider_row("DodgeSizeRow", "Dodge pad size", _slider("DodgeSize", 0.7, 1.6, 0.05, 1.0), _value_label("DodgeSizeValue", "1.00")))
	rows.add_child(_setting_row("TouchForceRow", "Always show touch pad", _check("TouchForce", "", false)))
	rows.add_child(_setting_row("FlipControlsRow", "Flip controls (swap pads)", _check("FlipControls", "", false)))

	# ----- gameplay
	rows.add_child(_section_header("GameplayHeader", "GAMEPLAY"))
	rows.add_child(_setting_row("DisplayNameRow", "Display name", _line("DisplayName", "RIDER", "RIDER")))
	rows.add_child(_setting_row("ColorRow", "Rider colour", _color_picker("Color", "#ff7a1a")))
	rows.add_child(_slider_row("ScreenShakeRow", "Screen shake", _slider("ScreenShake", 0.0, 2.0, 0.05, 1.0), _value_label("ScreenShakeValue", "1.00")))
	rows.add_child(_setting_row("ReducedMotionRow", "Reduced motion", _check("ReducedMotion", "", false)))

	vbox.add_child(_button("BtnDefaults", "RESTORE DEFAULTS", Color(1.0, 0.42, 0.32)))
	# Web shell paints a fixed hint strip along the bottom; keep buttons clear of it.
	var settings_pad := Control.new()
	settings_pad.name = "BottomPad"
	settings_pad.custom_minimum_size = Vector2(0.0, 60.0)
	vbox.add_child(settings_pad)

	_save(root, OUT_SETTINGS)


# ----------------------------------------------------------------- verify ---

func _verify() -> void:
	# MainMenu passes the lobby entry mode through a static var on this script.
	var lobby_script = load("res://src/ui/LobbyMenu.gd")
	lobby_script.pending_mode = "__probe__"
	if lobby_script.pending_mode != "__probe__":
		printerr("static lobby-mode channel probe FAILED")
		_failed = true
	lobby_script.pending_mode = ""

	var checks := [
		{
			"path": OUT_MAIN,
			"script": "res://src/ui/MainMenu.gd",
			"nodes": ["FireBackdrop", "FireVeil", "SafeMargin", "SafeMargin/Scroll",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/HeaderRow/BtnMenu",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/Subtitle",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/Status",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/BtnRetry",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/ModeRow/BtnModeBattleRoyale",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/ModeRow/BtnModeDeathRace",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/VehicleRow/VehicleSelect",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/BtnPreviewToggle",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/PlayRow/BtnPractice",
					"SafeMargin/Scroll/ScrollBox/Card/VBox/PlayRow/BtnPlayOnline",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/TopRow/BtnPreviewClose",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/BtnPreviewPrev",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/TitleBox/VehicleName",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/TitleBox/VehicleRole",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/BtnPreviewNext",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame/PreviewViewportContainer/PreviewViewport",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame/PreviewViewportContainer/PreviewDisplay",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotPrimary",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotHeavy",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotSpecial",
					"SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/BtnPreviewAction",
					"WindowLayer", "WindowLayer/Scrim", "WindowLayer/WindowScroll",
					"WindowLayer/WindowScroll/WindowPad",
					"WindowLayer/WindowScroll/WindowPad/WindowStack",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow/VBox/TopRow/BtnPlayClose",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow/VBox/PlayModeHint",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow/VBox/BtnSoloArena",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow/VBox/BtnCreate",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow/VBox/BtnJoinAuto",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow/VBox/JoinRow/CodeField",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/PlayWindow/VBox/JoinRow/BtnJoinCode",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/TopRow/BtnMenuClose",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnSettings",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnExtraGames",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnInstall",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/SupportHeader",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/PayStatus",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnSupport",
					"WindowLayer/WindowScroll/WindowPad/WindowStack/MenuWindow/VBox/BtnDonate"],
		},
		{
			"path": OUT_LOBBY,
			"script": "res://src/ui/LobbyMenu.gd",
			"nodes": ["SafeMargin", "SafeMargin/Scroll/VBox/Status", "SafeMargin/Scroll/VBox/CodeRow/CodeField",
					"SafeMargin/Scroll/VBox/CodeRow/BtnCopy", "SafeMargin/Scroll/VBox/PlayersLabel", "SafeMargin/Scroll/VBox/PlayerList",
					"SafeMargin/Scroll/VBox/HostPanel", "SafeMargin/Scroll/VBox/HostPanel/BtnStart",
					"SafeMargin/Scroll/VBox/BtnReady", "SafeMargin/Scroll/VBox/TopBar/BtnLeave",
					"SafeMargin/Scroll/VBox/HostPanel/GameModeRow/GameMode",
					"SafeMargin/Scroll/VBox/HostPanel/LapTargetRow/LapTarget",
					"SafeMargin/Scroll/VBox/HostPanel/KillTargetRow/KillTarget",
					"SafeMargin/Scroll/VBox/HostPanel/MaxPlayersRow/MaxPlayers",
					"SafeMargin/Scroll/VBox/HostPanel/RespawnRow/RespawnDelay",
					"SafeMargin/Scroll/VBox/HostPanel/MatchSecondsRow/MatchSeconds",
					"SafeMargin/Scroll/VBox/HostPanel/DamageRow/Damage",
					"SafeMargin/Scroll/VBox/HostPanel/PickupsRow/Pickups"],
		},
		{
			"path": OUT_SETTINGS,
			"script": "res://src/ui/SettingsMenu.gd",
			"nodes": ["SafeMargin", "SafeMargin/VBox/Scroll/Rows", "SafeMargin/VBox/TopBar/BtnBack",
					"SafeMargin/VBox/BtnDefaults",
					"SafeMargin/VBox/Scroll/Rows/QualityRow/Quality",
					"SafeMargin/VBox/Scroll/Rows/ResolutionScaleRow/ResolutionScale",
					"SafeMargin/VBox/Scroll/Rows/ResolutionScaleRow/ResolutionScaleValue",
					"SafeMargin/VBox/Scroll/Rows/ShadowsRow/Shadows",
					"SafeMargin/VBox/Scroll/Rows/ParticlesRow/Particles",
					"SafeMargin/VBox/Scroll/Rows/ParticlesRow/ParticlesValue",
					"SafeMargin/VBox/Scroll/Rows/GlowRow/Glow",
					"SafeMargin/VBox/Scroll/Rows/FullscreenRow/Fullscreen",
					"SafeMargin/VBox/Scroll/Rows/FovRow/Fov",
					"SafeMargin/VBox/Scroll/Rows/FovRow/FovValue",
					"SafeMargin/VBox/Scroll/Rows/ShowFpsRow/ShowFps",
					"SafeMargin/VBox/Scroll/Rows/MaxFpsRow/MaxFps",
					"SafeMargin/VBox/Scroll/Rows/MasterRow/Master",
					"SafeMargin/VBox/Scroll/Rows/MasterRow/MasterValue",
					"SafeMargin/VBox/Scroll/Rows/SfxRow/Sfx",
					"SafeMargin/VBox/Scroll/Rows/SfxRow/SfxValue",
					"SafeMargin/VBox/Scroll/Rows/EngineRow/Engine",
					"SafeMargin/VBox/Scroll/Rows/EngineRow/EngineValue",
					"SafeMargin/VBox/Scroll/Rows/UiRow/Ui",
					"SafeMargin/VBox/Scroll/Rows/UiRow/UiValue",
					"SafeMargin/VBox/Scroll/Rows/MutedRow/Muted",
					"SafeMargin/VBox/Scroll/Rows/SteerSensitivityRow/SteerSensitivity",
					"SafeMargin/VBox/Scroll/Rows/SteerSensitivityRow/SteerSensitivityValue",
					"SafeMargin/VBox/Scroll/Rows/DodgeSizeRow/DodgeSize",
					"SafeMargin/VBox/Scroll/Rows/DodgeSizeRow/DodgeSizeValue",
					"SafeMargin/VBox/Scroll/Rows/TouchForceRow/TouchForce",
					"SafeMargin/VBox/Scroll/Rows/DisplayNameRow/DisplayName",
					"SafeMargin/VBox/Scroll/Rows/ColorRow/Color",
					"SafeMargin/VBox/Scroll/Rows/ScreenShakeRow/ScreenShake",
					"SafeMargin/VBox/Scroll/Rows/ScreenShakeRow/ScreenShakeValue",
					"SafeMargin/VBox/Scroll/Rows/ReducedMotionRow/ReducedMotion"],
		},
	]

	for check in checks:
		var path := str(check["path"])
		var script_path := str(check["script"])
		if load(script_path) == null:
			printerr("SCRIPT LOAD FAIL ", script_path)
			_failed = true
		var packed := load(path) as PackedScene
		if packed == null:
			printerr("SCENE LOAD FAIL ", path)
			_failed = true
			continue
		# Inspect the packed state instead of instantiating: keeps headless runs
		# free of dummy-renderer RID leaks while still proving every named node
		# was actually saved into the .tscn.
		var state := packed.get_state()
		var saved_paths := {}
		for i in range(state.get_node_count()):
			var rel := str(state.get_node_path(i)).trim_prefix("./")
			if rel != "":
				saved_paths[rel] = true
		for node_path in check["nodes"]:
			if not saved_paths.has(str(node_path)):
				printerr("MISSING NODE ", path, " :: ", node_path)
				_failed = true

	print("menu verify: ", "FAIL" if _failed else "OK")
