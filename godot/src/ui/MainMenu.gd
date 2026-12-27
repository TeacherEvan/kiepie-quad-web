extends Control
## Front door of the Kiepie Quad arena (built by tools/build_menus.gd).
## Node names referenced below are the scene contract; see the report for the tree.

const SCENE_TEST_RIDE := "res://scenes/TestRide.tscn"
const SCENE_DEATH_RACE := "res://scenes/DeathRace.tscn"
const SCENE_LOBBY := "res://scenes/LobbyMenu.tscn"
const SCENE_SETTINGS := "res://scenes/SettingsMenu.tscn"
const SCENE_ARENA := "res://scenes/Arena.tscn"

const UI := preload("res://src/ui/UiTheme.gd")
const MOBILE_INPUT := preload("res://src/ui/MobileTextInput.gd")
const COL_OK := UI.OK
const COL_WARN := UI.WARN
const COL_INFO := UI.INFO
const VEHICLE_IDS := VehicleRegistry.ALL_IDS

## Supporter unlocks (product id ↔ vehicle id). Prices NEVER live client-side:
## every display amount arrives from /api/paystack/config at runtime.
const PRODUCT_BY_VEHICLE := {"LeaUnicorn": "lea", "AstonMartin": "bigben", "EvanSkeleton": "evan"}
const PAY_START_PATH := "/pay/start.html"
## Wall-clock budget for the config / receipt handshake. Tick-counting gave
## 200 x 0.25 s = 50 s while IN_FLIGHT — a slow link could exhaust it and leave
## the paywall fail-open for the session.
const PAY_WAIT_BUDGET_S := 300.0
const EXTRA_GAMES_URL := "https://shape-keeper.vercel.app"
const VEHICLE_LABELS := ["AUTO (DEAL)", "KIEPIE QUAD", "NARDUS", "BIG-BEN F1", "EVAN THE SKELETON", "LEA UNICORN"]

## Parent windows live in WindowLayer (built by tools/build_menus.gd): PLAY holds
## the match entry points, MENU holds options / extra games / install / support.
const PATH_WINDOWS := "WindowLayer/WindowScroll/WindowPad/WindowStack"
const PATH_PLAY_VBOX := PATH_WINDOWS + "/PlayWindow/VBox"
const PATH_MENU_VBOX := PATH_WINDOWS + "/MenuWindow/VBox"

enum PayState { IDLE, IN_FLIGHT, DONE }

## Selected Dashboard game mode: "battle_royale" (default) | "death_race"
static var selected_game_mode := "battle_royale"

@onready var _safe: MarginContainer = $SafeMargin
@onready var _scroll: ScrollContainer = get_node_or_null("SafeMargin/Scroll")
@onready var _status: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/Status")
@onready var _btn_retry: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/BtnRetry")
@onready var _btn_menu: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/HeaderRow/BtnMenu")
@onready var _btn_play_online: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/PlayRow/BtnPlayOnline")
@onready var _play_row: BoxContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/PlayRow")
@onready var _code: LineEdit = get_node_or_null(PATH_PLAY_VBOX + "/JoinRow/CodeField")
@onready var _btn_mode_br: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/ModeRow/BtnModeBattleRoyale")
@onready var _btn_mode_dr: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/ModeRow/BtnModeDeathRace")
@onready var _vehicle_select: OptionButton = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/VehicleRow/VehicleSelect")
@onready var _btn_practice: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/PlayRow/BtnPractice")
@onready var _btn_solo_arena: Button = get_node_or_null(PATH_PLAY_VBOX + "/BtnSoloArena")
@onready var _btn_install: Button = get_node_or_null(PATH_MENU_VBOX + "/BtnInstall")
@onready var _btn_create: Button = get_node_or_null(PATH_PLAY_VBOX + "/BtnCreate")
@onready var _btn_join_auto: Button = get_node_or_null(PATH_PLAY_VBOX + "/BtnJoinAuto")
@onready var _btn_join_code: Button = get_node_or_null(PATH_PLAY_VBOX + "/JoinRow/BtnJoinCode")
@onready var _btn_settings: Button = get_node_or_null(PATH_MENU_VBOX + "/BtnSettings")
@onready var _btn_extra_games: Button = get_node_or_null(PATH_MENU_VBOX + "/BtnExtraGames")
@onready var _pay_status: Label = get_node_or_null(PATH_MENU_VBOX + "/PayStatus")
@onready var _btn_support: Button = get_node_or_null(PATH_MENU_VBOX + "/BtnSupport")
@onready var _btn_donate: Button = get_node_or_null(PATH_MENU_VBOX + "/BtnDonate")
@onready var _support_header: Label = get_node_or_null(PATH_MENU_VBOX + "/SupportHeader")
@onready var _window_layer: Control = get_node_or_null("WindowLayer")
@onready var _window_scroll: ScrollContainer = get_node_or_null("WindowLayer/WindowScroll")
@onready var _window_pad: MarginContainer = get_node_or_null("WindowLayer/WindowScroll/WindowPad")
@onready var _play_window: PanelContainer = get_node_or_null(PATH_WINDOWS + "/PlayWindow")
@onready var _menu_window: PanelContainer = get_node_or_null(PATH_WINDOWS + "/MenuWindow")
@onready var _btn_play_close: Button = get_node_or_null(PATH_PLAY_VBOX + "/TopRow/BtnPlayClose")
@onready var _btn_menu_close: Button = get_node_or_null(PATH_MENU_VBOX + "/TopRow/BtnMenuClose")
@onready var _play_mode_hint: Label = get_node_or_null(PATH_PLAY_VBOX + "/PlayModeHint")
@onready var _fire_backdrop: ColorRect = get_node_or_null("FireBackdrop")
@onready var _fire_veil: ColorRect = get_node_or_null("FireVeil")
@onready var _scroll_box: BoxContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox")
@onready var _bottom_pad: Control = get_node_or_null("SafeMargin/Scroll/ScrollBox/BottomPad")
@onready var _btn_preview_toggle: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/BtnPreviewToggle")
@onready var _showcase_card: PanelContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard")
@onready var _btn_preview_close: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/TopRow/BtnPreviewClose")
@onready var _showcase_body: BoxContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody")
@onready var _stage_col: VBoxContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol")
@onready var _info_col: VBoxContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol")
@onready var _stage_frame: PanelContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame")
@onready var _preview_stage: Control = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame/PreviewViewportContainer")
@onready var _btn_prev: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/BtnPreviewPrev")
@onready var _btn_next: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/BtnPreviewNext")
@onready var _veh_name: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/TitleBox/VehicleName")
@onready var _veh_role: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/HeaderRow/TitleBox/VehicleRole")
@onready var _status_badge: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame/StageOverlay/StatusBadge")
@onready var _drag_hint: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/StageCol/StageFrame/StageOverlay/DragHint")
@onready var _rate_bar: ProgressBar = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/StatsRow/RateStat/RateBar")
@onready var _impact_bar: ProgressBar = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/StatsRow/ImpactStat/ImpactBar")
@onready var _accuracy_bar: ProgressBar = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/StatsRow/AccuracyStat/AccuracyBar")
@onready var _slot_primary: PanelContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotPrimary")
@onready var _slot_primary_title: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotPrimary/VBox/Title")
@onready var _slot_primary_desc: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotPrimary/VBox/Desc")
@onready var _slot_heavy: PanelContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotHeavy")
@onready var _slot_heavy_title: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotHeavy/VBox/Title")
@onready var _slot_heavy_desc: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotHeavy/VBox/Desc")
@onready var _slot_special: PanelContainer = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotSpecial")
@onready var _slot_special_title: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotSpecial/VBox/Title")
@onready var _slot_special_desc: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/SlotSpecial/VBox/Desc")
@onready var _ability_passive: Label = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/AbilitiesBox/AbilityPassive")
@onready var _btn_preview_action: Button = get_node_or_null("SafeMargin/Scroll/ScrollBox/ShowcaseCard/VBox/ShowcaseBody/InfoCol/BtnPreviewAction")

var _busy := false
var _card_style: StyleBoxFlat = null
var _showcase_card_style: StyleBoxFlat = null
var _pill_cache: Dictionary = {}
var _pay_cfg: Dictionary = {}
var _pay_refs: Dictionary = {}
var _unlocked: Dictionary = {}
var _pay_poll_td := 0.0
var _pay_wait_s := 0.0
var _pay_polls := 0
var _pay_result_seen := ""
var _pay_state: int = PayState.IDLE
var _initial_saved_vehicle: String = "auto"
var _pwa_poll_td := 0.0
var _pwa_polls := 0
var _preview_open := false
var _play_open := false
var _menu_open := false
var _preview_vehicle: StringName = VehicleRegistry.VEHICLE_BIKE
var _preview_is_auto := false
var _fire_time := 2.4
var _fire_accent := UI.ACCENT
var _goal_fire_accent := UI.ACCENT
var _stat_cur := {"rate": 80.0, "impact": 64.0, "accuracy": 68.0}
var _stat_goal := {"rate": 80.0, "impact": 64.0, "accuracy": 68.0}


func _ready() -> void:
	Settings.call_deferred("sync_back_handler")
	if _scroll != null:
		UI.style_scroll(_scroll)
	if _window_scroll != null:
		UI.style_scroll(_window_scroll)
	_apply_safe_area(_safe)
	get_viewport().size_changed.connect(_on_viewport_resized)
	if _btn_mode_br != null:
		_btn_mode_br.pressed.connect(func() -> void:
			Sfx.play_ui("ui_click")
			select_game_mode("battle_royale"))
	if _btn_mode_dr != null:
		_btn_mode_dr.pressed.connect(func() -> void:
			Sfx.play_ui("ui_click")
			select_game_mode("death_race"))
	if _vehicle_select != null:
		_initial_saved_vehicle = str(Settings.get_value("gameplay", "vehicle", "auto"))
		var v_idx := VEHICLE_IDS.find(_initial_saved_vehicle)
		_vehicle_select.selected = v_idx if v_idx >= 0 else 0
		_vehicle_select.item_selected.connect(func(i: int) -> void:
			Sfx.play_ui("ui_click")
			var vid: String = VEHICLE_IDS[clampi(i, 0, VEHICLE_IDS.size() - 1)]
			if not _pay_allow_vehicle(vid):
				var keep_v := str(Settings.get_value("gameplay", "vehicle", "auto"))
				if not _pay_allow_vehicle(keep_v):
					keep_v = "auto"
				var keep_idx := VEHICLE_IDS.find(keep_v)
				_vehicle_select.selected = keep_idx if keep_idx >= 0 else 0
				_set_status(_pay_locked_message(vid), COL_INFO)
				if _preview_open:
					_show_vehicle_preview(StringName(vid), false)
				_pay_open_checkout(str(PRODUCT_BY_VEHICLE.get(vid, "")))
				return
			Settings.set_value("gameplay", "vehicle", vid)
			if _preview_open:
				_sync_vehicle_preview_from_selection(vid))
	if _btn_menu != null:
		_btn_menu.pressed.connect(func() -> void:
			Sfx.play_ui("ui_click")
			open_menu_window())
	if _btn_play_online != null:
		_btn_play_online.pressed.connect(func() -> void:
			Sfx.play_ui("ui_click")
			open_play_window())
	if _btn_menu_close != null:
		_btn_menu_close.pressed.connect(func() -> void:
			Sfx.play_ui("ui_click")
			close_menu_window())
	if _btn_play_close != null:
		_btn_play_close.pressed.connect(func() -> void:
			Sfx.play_ui("ui_click")
			close_play_window())
	if _btn_preview_toggle != null:
		_btn_preview_toggle.pressed.connect(toggle_vehicle_preview)
	if _btn_preview_close != null:
		_btn_preview_close.pressed.connect(close_vehicle_preview)
	if _showcase_card != null:
		_showcase_card.visible = false
	if _btn_prev != null:
		_btn_prev.pressed.connect(func() -> void: _cycle_preview(-1))
	if _btn_next != null:
		_btn_next.pressed.connect(func() -> void: _cycle_preview(1))
	if _btn_preview_action != null:
		_btn_preview_action.pressed.connect(_on_preview_unlock)
	for fire_rect in [_fire_backdrop, _fire_veil]:
		if fire_rect != null and fire_rect.material is ShaderMaterial:
			fire_rect.material = (fire_rect.material as ShaderMaterial).duplicate()
	_btn_practice.pressed.connect(_on_practice)
	if _btn_solo_arena != null:
		_btn_solo_arena.pressed.connect(_on_solo_arena)
	if _btn_install != null:
		_btn_install.visible = false
		_btn_install.pressed.connect(_on_install_app)
	_btn_create.pressed.connect(_on_create)
	_btn_join_auto.pressed.connect(_on_join_auto)
	_btn_join_code.pressed.connect(_on_join_code)
	_btn_settings.pressed.connect(_on_settings)
	if _btn_extra_games != null:
		_btn_extra_games.pressed.connect(_on_extra_games)
	if _pay_status != null:
		_pay_status.visible = false
	if _btn_support != null:
		_btn_support.visible = false
		_btn_support.pressed.connect(func() -> void:
			Sfx.play_ui("ui_click")
			_pay_open_checkout())
	if _btn_donate != null:
		_btn_donate.visible = false
		_btn_donate.pressed.connect(func() -> void:
			Sfx.play_ui("ui_click")
			_pay_open_checkout())
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		_pay_install_js()
	_pay_load_state()
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		_pay_poll_tick()
		_pwa_sync_button()
	if _btn_retry != null:
		_btn_retry.pressed.connect(_on_retry)
	_code.text_submitted.connect(_on_join_code)
	_sync_mode_ui()
	_sync_window_state()
	_sync_fire_uniforms(0.0)
	MOBILE_INPUT.attach(_code, {
		"title": "ROOM CODE",
		"placeholder": "ROOM CODE",
		"submit_label": "JOIN",
		"enter_key_hint": "go",
		"uppercase": true,
		"commit_on_close": false,
	})
	Supabase.auth_status.connect(_on_auth_status)
	Lobby.error_message.connect(_on_error)
	Match.error_message.connect(_on_error)

	if Supabase.is_ready:
		var label := "offline mock" if Supabase.use_mock else "online"
		_set_status("Ready · %s · %s" % [label, Settings.display_name()], COL_OK)
	elif not Supabase.is_connecting():
		var err_msg := str(Supabase.last_auth_error).strip_edges()
		_set_status(("Offline · %s · Offline tracks ready" % err_msg) if err_msg != "" else "Offline · Offline tracks ready", COL_WARN)
		if _btn_retry != null:
			_btn_retry.visible = true
	else:
		_set_status("Connecting to backend…", COL_INFO)


func _exit_tree() -> void:
	if Supabase != null and Supabase.auth_status.is_connected(_on_auth_status):
		Supabase.auth_status.disconnect(_on_auth_status)
	if Lobby != null and Lobby.error_message.is_connected(_on_error):
		Lobby.error_message.disconnect(_on_error)
	if Match != null and Match.error_message.is_connected(_on_error):
		Match.error_message.disconnect(_on_error)
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.disconnect(_on_viewport_resized)


# ------------------------------------------------------------------ ui ---

func _set_status(text: String, color: Color) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", color)


func _set_busy(busy: bool, message: String) -> void:
	_busy = busy
	_btn_join_auto.disabled = busy
	_btn_join_code.disabled = busy
	_btn_create.disabled = busy
	if message != "":
		_set_status(message, COL_INFO)


func _on_viewport_resized() -> void:
	_apply_safe_area(_safe)


func _apply_safe_area(margin: MarginContainer) -> void:
	var vp := UI.apply_safe_area(self, margin, 14.0, 4.0, 4.0)
	_apply_responsive_layout(vp, margin)


func _apply_responsive_layout(vp: Vector2, margin: MarginContainer = null) -> void:
	var short := vp.y <= 480.0
	var very_short := vp.y <= 420.0
	var narrow := vp.x <= 480.0
	var compact := narrow or short
	var desktop_split := vp.x >= 900.0 and vp.y >= 520.0
	var landscape_inspector := _preview_open and not desktop_split and vp.x >= 600.0 and vp.y < 520.0

	var target_max := 0.0
	if _preview_open and desktop_split:
		target_max = 1220.0
	elif landscape_inspector:
		target_max = 820.0
	elif vp.x > 600.0:
		target_max = 560.0
	if margin != null and target_max > 0.0 and vp.x > target_max + 48.0:
		var extra_lr := int((vp.x - target_max) * 0.5)
		var cur_l := int(margin.get("theme_override_constants/margin_left"))
		var cur_r := int(margin.get("theme_override_constants/margin_right"))
		margin.set("theme_override_constants/margin_left", maxi(cur_l, extra_lr))
		margin.set("theme_override_constants/margin_right", maxi(cur_r, extra_lr))

	var two_col := _preview_open and desktop_split
	if _scroll_box != null:
		_scroll_box.vertical = not two_col
		_scroll_box.add_theme_constant_override("separation", 18 if two_col else (10 if short else 14))
	if _bottom_pad != null:
		_bottom_pad.visible = not two_col
	if _play_row != null:
		_play_row.vertical = vp.x <= 480.0
		_play_row.add_theme_constant_override("separation", 8 if compact else 10)
	if _window_pad != null:
		var wm_lr := 10 if compact else 18
		if vp.x > 640.0:
			wm_lr = maxi(wm_lr, int((vp.x - 600.0) * 0.5))
		_window_pad.set("theme_override_constants/margin_left", wm_lr)
		_window_pad.set("theme_override_constants/margin_right", wm_lr)
		_window_pad.set("theme_override_constants/margin_top", 6 if very_short else (10 if short else 14))
		_window_pad.set("theme_override_constants/margin_bottom", 6 if very_short else (10 if short else 14))
	if _play_mode_hint != null:
		_play_mode_hint.visible = not short

	if _showcase_card != null:
		_showcase_card.visible = _preview_open
		_showcase_card.size_flags_stretch_ratio = 1.12 if two_col else 1.0
		if _showcase_card_style == null:
			var sps := _showcase_card.get_theme_stylebox("panel")
			if sps is StyleBoxFlat:
				_showcase_card_style = (sps as StyleBoxFlat).duplicate() as StyleBoxFlat
				_showcase_card.add_theme_stylebox_override("panel", _showcase_card_style)
		if _showcase_card_style != null:
			_showcase_card_style.content_margin_left = 12.0 if compact else 18.0
			_showcase_card_style.content_margin_right = 12.0 if compact else 18.0
			_showcase_card_style.content_margin_top = 10.0 if very_short else (12.0 if short else 16.0)
			_showcase_card_style.content_margin_bottom = 10.0 if very_short else (12.0 if short else 16.0)
	if _showcase_body != null:
		_showcase_body.vertical = not landscape_inspector
		_showcase_body.add_theme_constant_override("separation", 12 if landscape_inspector else 8)
	if _stage_col != null:
		_stage_col.size_flags_stretch_ratio = 1.05 if landscape_inspector else 1.0
	if _info_col != null:
		_info_col.size_flags_stretch_ratio = 1.0
	if _stage_frame != null:
		_stage_frame.custom_minimum_size.y = 205.0 if landscape_inspector else (244.0 if two_col else (196.0 if vp.y >= 780.0 else 160.0))
	if _btn_preview_close != null:
		_btn_preview_close.text = "CLOSE 3D" if desktop_split else "< BACK"
		_btn_preview_close.custom_minimum_size = Vector2(104.0, 44.0)

	var card := get_node_or_null("SafeMargin/Scroll/ScrollBox/Card") as PanelContainer
	if card != null:
		card.visible = (not _preview_open) or desktop_split
		card.size_flags_stretch_ratio = 1.0
		if _card_style == null:
			var ps := card.get_theme_stylebox("panel")
			if ps is StyleBoxFlat:
				_card_style = (ps as StyleBoxFlat).duplicate() as StyleBoxFlat
				card.add_theme_stylebox_override("panel", _card_style)
		if _card_style != null:
			_card_style.content_margin_left = 14.0 if compact else 24.0
			_card_style.content_margin_right = 14.0 if compact else 24.0
			_card_style.content_margin_top = 8.0 if very_short else (12.0 if short else 18.0)
			_card_style.content_margin_bottom = 8.0 if very_short else (12.0 if short else 18.0)
	var vbox := get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox") as VBoxContainer
	if vbox != null:
		vbox.add_theme_constant_override("separation", 6 if very_short else (7 if compact else (9 if vp.y <= 760.0 else 11)))
	var subtitle := get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/Subtitle") as Control
	if subtitle != null:
		subtitle.visible = not short
	var footer := get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/Footer") as Control
	if footer != null:
		footer.visible = true
	var title := get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/HeaderRow/Title") as Label
	if title != null and title.label_settings != null:
		title.label_settings.font_size = 22 if very_short else (26 if short else (30 if narrow else 38))
	if _status != null:
		_status.custom_minimum_size.y = 24.0 if very_short else (28.0 if short else 34.0)
	var btn_h := 44.0 if compact else (46.0 if vp.y <= 760.0 else 50.0)
	for btn in [_btn_mode_br, _btn_mode_dr, _vehicle_select, _btn_preview_toggle, _btn_retry, _btn_support, _btn_donate, _btn_install, _btn_preview_action, _btn_practice, _btn_play_online, _btn_menu, _btn_menu_close, _btn_play_close, _btn_solo_arena, _btn_create, _btn_join_auto, _btn_join_code, _btn_settings, _btn_extra_games]:
		if btn != null:
			btn.custom_minimum_size.y = btn_h
	for nav_btn in [_btn_prev, _btn_next]:
		if nav_btn != null:
			nav_btn.custom_minimum_size = Vector2(44.0, 44.0)
	if _btn_join_code != null:
		_btn_join_code.custom_minimum_size.x = 84.0 if compact else 120.0
	if _code != null:
		_code.custom_minimum_size.y = 44.0 if compact else 48.0
	_sync_mode_ui(compact)


func select_game_mode(mode: String) -> void:
	selected_game_mode = "death_race" if mode == "death_race" else "battle_royale"
	_sync_mode_ui()


func _apply_mode_pill_style(btn: Button, active: bool, accent: Color, narrow: bool = get_viewport_rect().size.x <= 480.0) -> void:
	if btn == null:
		return
	var cache_key := "%s_%s_%s" % [btn.name, str(active), str(narrow)]
	if not _pill_cache.has(cache_key):
		UI.style_button(btn, accent if active else Color(0.32, 0.38, 0.48), 13 if narrow else 16, btn.custom_minimum_size.y)
		var styles := {}
		for st in ["normal", "hover", "focus"]:
			var sb := btn.get_theme_stylebox(st)
			if sb is StyleBoxFlat:
				var dup := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
				if active:
					dup.bg_color = Color(accent.r * 0.24, accent.g * 0.20, accent.b * 0.10, 0.96)
					dup.border_color = Color(accent.r, accent.g, accent.b, 0.98)
					dup.set_border_width_all(2)
				else:
					dup.bg_color = Color(0.055, 0.065, 0.085, 0.76)
					dup.border_color = Color(0.35, 0.40, 0.50, 0.35)
					dup.set_border_width_all(1)
				styles[st] = dup
		_pill_cache[cache_key] = styles
	var cached: Dictionary = _pill_cache[cache_key]
	for st in cached.keys():
		btn.add_theme_stylebox_override(st, cached[st])
	btn.add_theme_font_size_override("font_size", 13 if narrow else 16)
	btn.add_theme_color_override("font_color", UI.GOLD if active else UI.MUTED)


func _sync_mode_ui(narrow: bool = get_viewport_rect().size.x <= 480.0) -> void:
	var is_race := selected_game_mode == "death_race"
	if _btn_mode_br != null:
		_apply_mode_pill_style(_btn_mode_br, not is_race, UI.ACCENT, narrow)
		_btn_mode_br.text = "BATTLE ROYALE" if is_race else "• BATTLE ROYALE •"
	if _btn_mode_dr != null:
		_apply_mode_pill_style(_btn_mode_dr, is_race, UI.GOLD, narrow)
		_btn_mode_dr.text = "• DEATH RACE •" if is_race else "DEATH RACE"
	var subtitle := get_node_or_null("SafeMargin/Scroll/ScrollBox/Card/VBox/Subtitle") as Label
	if subtitle != null:
		subtitle.text = "DEATH RACE  ·  3 LAPS · LOOPS, PITS & FULL ARSENAL" if is_race else "BATTLE ROYALE  ·  ARENA COMBAT · ROCKETS & METEORS"
	if _btn_practice != null:
		_btn_practice.text = "PRACTICE (DEATH RACE TRACK)" if is_race else "PRACTICE (FREE RIDE)"
	if _btn_solo_arena != null:
		_btn_solo_arena.visible = not is_race
	if _play_mode_hint != null:
		_play_mode_hint.text = "DEATH RACE  ·  3 LAPS · LOOPS, PITS & FULL ARSENAL" if is_race else "BATTLE ROYALE  ·  ARENA COMBAT · ROCKETS & METEORS"


# --------------------------------------------------------------- actions ---

func _on_practice() -> void:
	Sfx.play_ui("ui_click")
	if selected_game_mode == "death_race":
		get_tree().change_scene_to_file(SCENE_DEATH_RACE)
	else:
		get_tree().change_scene_to_file(SCENE_TEST_RIDE)


func _on_solo_arena() -> void:
	Sfx.play_ui("ui_click")
	var net_script = load("res://src/game/ArenaNet.gd")
	if net_script != null:
		net_script.solo_offline = true
	get_tree().change_scene_to_file(SCENE_ARENA)


func _pwa_sync_button() -> void:
	if _btn_install == null or not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	var raw := str(JavaScriptBridge.eval("(window.__kiepiePwa && window.__kiepiePwa.state) ? window.__kiepiePwa.state() : ''", true)).strip_edges()
	if raw == "" or raw == "<null>" or not raw.begins_with("{"):
		return
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var d := parsed as Dictionary
	var installed := bool(d.get("installed", false))
	var offline_ready := bool(d.get("offline_ready", false))
	_btn_install.visible = not installed
	if not installed:
		_btn_install.text = "INSTALL APP (OFFLINE READY)" if offline_ready else "INSTALL FOR OFFLINE PLAY"


func _on_install_app() -> void:
	Sfx.play_ui("ui_click")
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	JavaScriptBridge.eval("window.__kiepiePwa && window.__kiepiePwa.promptInstall && window.__kiepiePwa.promptInstall();", true)
	var raw := str(JavaScriptBridge.eval("(window.__kiepiePwa && window.__kiepiePwa.state) ? window.__kiepiePwa.state() : ''", true)).strip_edges()
	var parsed: Variant = JSON.parse_string(raw) if raw.begins_with("{") else null
	var d: Dictionary = parsed if parsed is Dictionary else {}
	var last_action := str(d.get("last_action", ""))
	if last_action == "prompted":
		_set_status("Install prompt opened - play offline anytime!", COL_OK)
	elif last_action == "ios":
		_set_status("iPhone/iPad: tap Share -> Add to Home Screen for offline play", COL_INFO)
	else:
		_set_status("Use browser menu -> Install App / Add to Home Screen · Offline cache ready", COL_INFO)
	_pwa_sync_button()


func _prepare_lobby(mode: String, code: String) -> bool:
	## Single source of truth for the three LobbyMenu statics. All entry paths
	## (create, auto-join, join-by-code) must carry the selected game mode.
	var lobby_script = load("res://src/ui/LobbyMenu.gd")
	if lobby_script == null:
		_set_status("UI unavailable — lobby could not load", COL_WARN)
		return false
	lobby_script.pending_mode = mode
	lobby_script.pending_code = code
	lobby_script.pending_game_mode = selected_game_mode
	return true


func _on_create() -> void:
	Sfx.play_ui("ui_click")
	if _busy:
		return
	if not Supabase.is_ready:
		if _btn_retry != null:
			_btn_retry.visible = false
		_set_status("Reconnecting to backend…", COL_INFO)
		Supabase.reconnect()
		return
	# Static vars on the LobbyMenu script survive the scene change (no new autoload).
	if not _prepare_lobby("create", ""):
		return
	get_tree().change_scene_to_file(SCENE_LOBBY)


func _on_join_auto() -> void:
	Sfx.play_ui("ui_click")
	if _busy:
		return
	if not Supabase.is_ready:
		if _btn_retry != null:
			_btn_retry.visible = false
		_set_status("Reconnecting to backend…", COL_INFO)
		Supabase.reconnect()
		return
	# Joining lands in the lobby room: the host must start the match there.
	if not _prepare_lobby("join_auto", ""):
		return
	get_tree().change_scene_to_file(SCENE_LOBBY)


func _on_join_code(_text: String = "") -> void:
	Sfx.play_ui("ui_click")
	if _busy:
		return
	var code := _code.text.strip_edges()
	if code == "":
		_set_status("Enter a room code first.", COL_WARN)
		return
	if not Supabase.is_ready:
		if _btn_retry != null:
			_btn_retry.visible = false
		_set_status("Reconnecting to backend…", COL_INFO)
		Supabase.reconnect()
		return
	if not _prepare_lobby("join_code", code.to_upper()):
		return
	get_tree().change_scene_to_file(SCENE_LOBBY)


func _on_retry() -> void:
	Sfx.play_ui("ui_click")
	if _btn_retry != null:
		_btn_retry.visible = false
	_set_status("Reconnecting to backend…", COL_INFO)
	Supabase.reconnect()


func _on_settings() -> void:
	Sfx.play_ui("ui_click")
	get_tree().change_scene_to_file(SCENE_SETTINGS)


func _extra_games_url() -> String:
	return EXTRA_GAMES_URL


func _on_extra_games() -> void:
	Sfx.play_ui("ui_click")
	if not EXTRA_GAMES_URL.begins_with("https://"):
		return
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		# Under COOP: same-origin, window.open(..., "noopener") always returns
		# null even on success; clicking a transient anchor opens a new tab
		# cleanly with noopener+noreferrer without hijacking this tab.
		var js := "(function(u){var a=document.createElement('a');a.href=u;a.target='_blank';a.rel='noopener noreferrer';a.hidden=true;document.body.appendChild(a);a.click();a.remove();})(" + JSON.stringify(EXTRA_GAMES_URL) + ");"
		JavaScriptBridge.eval(js, true)
	else:
		OS.shell_open(EXTRA_GAMES_URL)


func _on_auth_status(ok: bool, message: String) -> void:
	if _btn_retry != null:
		_btn_retry.visible = not ok
	if ok:
		var label := "offline mock" if Supabase.use_mock else "online"
		_set_status("Ready · %s · %s" % [label, Settings.display_name()], COL_OK)
	else:
		_set_status("Offline · %s" % message, COL_WARN)


func _on_error(message: String) -> void:
	_set_busy(false, "")
	_set_status(message, COL_WARN)


# --------------------------------------------------------------- paywall ---

func _pay_allow_vehicle(vid: String) -> bool:
	## Fail-open by design: with no live paywall config the game stays fully
	## playable (the gate is for honest supporters, and an outage must never
	## lock a player's saved ride).
	if not PRODUCT_BY_VEHICLE.has(vid):
		return true
	if _pay_cfg.is_empty() or not bool(_pay_cfg.get("enabled", false)):
		return true
	return _unlocked.has(str(PRODUCT_BY_VEHICLE[vid]))


func _pay_locked_message(vid: String) -> String:
	var pid := str(PRODUCT_BY_VEHICLE.get(vid, ""))
	var info: Variant = _pay_cfg.get("products", {}).get(pid, {})
	var label := str((info as Dictionary).get("label", vid))
	return "%s is a supporter unlock - tap SUPPORT · UNLOCK RIDES" % label


func _pay_open_checkout(product_id: String = "") -> void:
	if not OS.has_feature("web"):
		_set_status("Supporter unlocks live in the web build — open kiepie-quad-web.vercel.app", COL_INFO)
		return
	if not Engine.has_singleton("JavaScriptBridge"):
		return
	var target := PAY_START_PATH + ("?p=" + product_id if product_id != "" else "")
	JavaScriptBridge.eval("(function(){ window.location.assign(" + JSON.stringify(target) + "); })();", true)


func _pay_load_state() -> void:
	## Entitlements live in two local stores: Godot's Settings (IDBFS on Web)
	## and a browser localStorage mirror. Merge both so a settings reset / app
	## upgrade never drops a paid ride, and persist the merged map back to both.
	var dirty := false
	var raw: Variant = Settings.get_value("purchases", "refs", {})
	if raw is Dictionary:
		for k in (raw as Dictionary).keys():
			dirty = _pay_merge_ref(str(k), str((raw as Dictionary)[k])) or dirty
	var mirror := _pay_read_js_refs()
	for mk in mirror.keys():
		dirty = _pay_merge_ref(str(mk), str(mirror[mk])) or dirty
	## v2 -> v3 legacy migration: pre-paywall profiles keep every supporter ride.
	if Settings.legacy_rides_entitled():
		for vid in PRODUCT_BY_VEHICLE.keys():
			dirty = _pay_merge_ref(str(PRODUCT_BY_VEHICLE[vid]), "grandfathered") or dirty
	if dirty:
		_pay_save_state()


func _pay_is_valid_ref(pid: String, ref: String) -> bool:
	if not PRODUCT_BY_VEHICLE.values().has(pid):
		return false
	if ref == "grandfathered":
		return Settings.legacy_rides_entitled()
	var re := RegEx.new()
	if re.compile("^kp-" + pid + "-(ZAR|USD)-[0-9a-f]{32}$") != OK:
		return false
	return re.search(ref) != null


func _pay_merge_ref(pid: String, ref: String) -> bool:
	if not _pay_is_valid_ref(pid, ref):
		return false
	_unlocked[pid] = true
	if _pay_refs.has(pid) and str(_pay_refs[pid]) != "":
		return false
	_pay_refs[pid] = ref
	return true


func _pay_save_state() -> bool:
	Settings.set_value("purchases", "refs", _pay_refs.duplicate(true))
	var mirror_ok := _pay_write_js_refs()
	return Settings.last_save_ok or mirror_ok


func _pay_read_js_refs() -> Dictionary:
	var out: Dictionary = {}
	if not (OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge")):
		return out
	var raw := str(JavaScriptBridge.eval("window.__kiepieReadPurchases ? window.__kiepieReadPurchases() : \"{}\"", true))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		for k in (parsed as Dictionary).keys():
			var ref := str((parsed as Dictionary)[k])
			if str(k) != "" and ref != "":
				out[str(k)] = ref
	return out


func _pay_write_js_refs() -> bool:
	if not (OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge")):
		return false
	var wrote: Variant = JavaScriptBridge.eval("window.__kiepieWritePurchases ? window.__kiepieWritePurchases(" + JSON.stringify(_pay_refs) + ") : false", true)
	return wrote is bool and bool(wrote)


func _pay_sync_state() -> void:
	JavaScriptBridge.eval("window.__kiepieSessionRefs = " + JSON.stringify(_pay_refs) + ";", true)


func _pay_install_js() -> void:
	JavaScriptBridge.eval("""
(() => {
  if (window.__kiepiePayInstalled) return;
  window.__kiepiePayInstalled = true;
  window.__kiepiePayResult = "";
  window.__kiepiePayClearPending = () => {
    try { window.localStorage.removeItem("kiepie_pending_payment"); } catch (_) {}
  };
  // Durable entitlement mirror (same origin, independent of Godot's IDBFS
  // settings file). Survives settings resets, version migrations and the
  // service-worker cache swaps performed by app upgrades.
  window.__kiepiePurchasesKey = "kiepie_purchases_v1";
  window.__kiepieReadPurchases = () => {
    try {
      const raw = window.localStorage.getItem(window.__kiepiePurchasesKey);
      const parsed = raw ? JSON.parse(raw) : {};
      return (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? JSON.stringify(parsed) : "{}";
    } catch (_) { return "{}"; }
  };
  window.__kiepieWritePurchases = (refs) => {
    try {
      if (!refs || typeof refs !== "object" || Array.isArray(refs)) return false;
      // Merge — never replace — so a stale tab or an upgrade can't drop a
      // restored/purchased ride that another tab just wrote.
      let existing = {};
      try {
        const raw = window.localStorage.getItem(window.__kiepiePurchasesKey);
        const parsed = raw ? JSON.parse(raw) : {};
        if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) existing = parsed;
      } catch (_) { existing = {}; }
      for (const k of Object.keys(refs)) {
        const v = refs[k];
        if (typeof k === "string" && k.length > 0 && typeof v === "string" && v.length > 0) existing[k] = v;
      }
      window.localStorage.setItem(window.__kiepiePurchasesKey, JSON.stringify(existing));
      return true;
    } catch (_) { return false; }
  };
  window.__kiepieRemovePurchases = (pids) => {
    try {
      if (!Array.isArray(pids) || !pids.length) return false;
      const raw = window.localStorage.getItem(window.__kiepiePurchasesKey);
      const parsed = raw ? JSON.parse(raw) : {};
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return false;
      for (const pid of pids) {
        if (typeof pid === "string" && pid.length > 0) delete parsed[pid];
      }
      window.localStorage.setItem(window.__kiepiePurchasesKey, JSON.stringify(parsed));
      return true;
    } catch (_) { return false; }
  };
  window.__kiepiePayStart = () => {
    window.__kiepiePayResult = "";
    const refs = (window.__kiepieSessionRefs && typeof window.__kiepieSessionRefs === "object")
      ? window.__kiepieSessionRefs
      : {};
    let pending = null;
    try { pending = window.localStorage.getItem("kiepie_pending_payment"); } catch (_) {}
    const pv = pending
      ? fetch("/api/paystack/verify", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ reference: pending })
        }).then(async (r) => {
          if (!r.ok) return { status: "transient", pending: null };
          const chk = await r.json();
          if (chk && chk.ok && chk.valid && chk.product) {
            return { status: "valid", pending: { product: chk.product, reference: pending } };
          }
          if (chk && chk.ok && chk.valid === false) {
            return { status: "invalid", pending: null };
          }
          return { status: "transient", pending: null };
        }).catch(() => ({ status: "transient", pending: null }))
      : Promise.resolve({ status: "none", pending: null });
    const revalEntries = Object.entries(refs).filter(([pid, ref]) =>
      typeof pid === "string" && pid.length > 0 && typeof ref === "string" && ref.length > 0 && ref !== "grandfathered"
    );
    const rv = Promise.all(revalEntries.map(([pid, ref]) =>
      fetch("/api/paystack/verify", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ reference: ref })
      }).then(async (r) => {
        if (!r.ok) return null;
        const chk = await r.json();
        return (chk && chk.ok && chk.valid === false) ? pid : null;
      }).catch(() => null)
    )).then((list) => list.filter((x) => typeof x === "string" && x.length > 0));
    Promise.all([
      fetch("/api/paystack/config").then((r) => {
        if (!r.ok) throw new Error("config_http_" + r.status);
        return r.json();
      }),
      pv,
      rv
    ])
      .then(([cfg, pvRes, revoked]) => {
        window.__kiepiePayResult = JSON.stringify({
          ok: true,
          cfg,
          pending: pvRes.pending,
          pending_status: pvRes.status,
          revoked
        });
      })
      .catch(() => { window.__kiepiePayResult = JSON.stringify({ ok: false }); });
  };
})();
""", true)


func _process(delta: float) -> void:
	_sync_fire_uniforms(delta)
	_sync_stat_bars(delta)
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	if _pwa_polls < 20:
		_pwa_poll_td += delta
		if _pwa_poll_td >= 1.0:
			_pwa_poll_td = 0.0
			_pwa_polls += 1
			_pwa_sync_button()
	if _pay_state == PayState.DONE:
		return
	_pay_wait_s += delta
	var interval := 0.25 if _pay_state == PayState.IN_FLIGHT else 1.5
	_pay_poll_td += delta
	if _pay_poll_td >= interval:
		_pay_poll_td = 0.0
		_pay_poll_tick()


func _pay_poll_tick() -> void:
	## Wall-clock budget (PAY_WAIT_BUDGET_S = 5 min), not a tick count: polling
	## runs at 0.25 s while IN_FLIGHT, so 200 ticks was only ~50 s and a slow
	## handshake could exhaust it — leaving _pay_cfg empty (fail-open) all session.
	if _pay_state == PayState.DONE or _pay_wait_s >= PAY_WAIT_BUDGET_S:
		return
	_pay_polls += 1
	if _pay_state == PayState.IDLE:
		_pay_sync_state()
		_pay_state = PayState.IN_FLIGHT
		JavaScriptBridge.eval("window.__kiepiePayStart && window.__kiepiePayStart();", true)
		return
	var res := str(JavaScriptBridge.eval("window.__kiepiePayResult || \"\"", true))
	if res == "" or res == _pay_result_seen:
		return
	_pay_handle_result(res)


## Public test seam: headless gates call this directly with a JSON string
## (normally fed from window.__kiepiePayResult).
func _pay_handle_result(res: String) -> void:
	_pay_result_seen = res
	var parsed: Variant = JSON.parse_string(res)
	if parsed == null or not (parsed is Dictionary):
		_pay_state = PayState.IDLE
		return
	var d := parsed as Dictionary
	if not bool(d.get("ok", false)):
		_pay_state = PayState.IDLE
		return
	var cfg: Variant = d.get("cfg", {})
	if cfg is Dictionary:
		_pay_cfg = cfg
	_pay_state = PayState.DONE
	var revoked: Variant = d.get("revoked", [])
	if revoked is Array and not (revoked as Array).is_empty():
		var removed: Array[String] = []
		for rpid_v in (revoked as Array):
			var rpid := str(rpid_v)
			if rpid != "":
				_unlocked.erase(rpid)
				_pay_refs.erase(rpid)
				removed.append(rpid)
		if not removed.is_empty():
			Settings.set_value("purchases", "refs", _pay_refs.duplicate(true))
			if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
				JavaScriptBridge.eval("window.__kiepieRemovePurchases && window.__kiepieRemovePurchases(" + JSON.stringify(removed) + ");", true)
	var pend: Variant = d.get("pending", null)
	var unlocked_pid := ""
	if pend is Dictionary:
		var pid := str((pend as Dictionary).get("product", ""))
		var pref := str((pend as Dictionary).get("reference", ""))
		if _pay_is_valid_ref(pid, pref):
			_pay_refs[pid] = pref
			_unlocked[pid] = true
			unlocked_pid = pid
			# Only drop the pending receipt once at least one durable store
			# (Settings or the localStorage mirror) actually holds the
			# entitlement; otherwise keep it so the next boot can re-verify.
			if _pay_save_state() and OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
				JavaScriptBridge.eval("window.__kiepiePayClearPending && window.__kiepiePayClearPending();", true)
	elif str(d.get("pending_status", "")) == "invalid":
		if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
			JavaScriptBridge.eval("window.__kiepiePayClearPending && window.__kiepiePayClearPending();", true)
	var cur_v := str(Settings.get_value("gameplay", "vehicle", "auto"))
	if not _pay_allow_vehicle(cur_v):
		Settings.set_value("gameplay", "vehicle", "auto")
		if _vehicle_select != null:
			_vehicle_select.selected = 0
	if unlocked_pid != "":
		for vid in PRODUCT_BY_VEHICLE.keys():
			if str(PRODUCT_BY_VEHICLE[vid]) == unlocked_pid:
				Settings.set_value("gameplay", "vehicle", vid)
				var idx := VEHICLE_IDS.find(vid)
				if _vehicle_select != null and idx >= 0:
					_vehicle_select.selected = idx
				var label: String = str(VEHICLE_LABELS[idx]) if idx >= 0 and idx < VEHICLE_LABELS.size() else vid
				_set_status("Unlocked %s - thank you!" % label, COL_OK)
				break
	_pay_update_ui()
	if _preview_open:
		_sync_vehicle_preview_from_selection(str(Settings.get_value("gameplay", "vehicle", "auto")))


## Debug seam for headless assertions.
func _pay_debug_state() -> Dictionary:
	var fsm_name := "idle"
	if _pay_state == PayState.IN_FLIGHT:
		fsm_name = "in_flight"
	elif _pay_state == PayState.DONE:
		fsm_name = "done"
	return {
		"state": str(_pay_cfg.get("enabled", false)) if not _pay_cfg.is_empty() else "no_cfg",
		"fsm": fsm_name,
		"polls": _pay_polls,
		"cfg_empty": _pay_cfg.is_empty(),
		"unlocked": _unlocked.duplicate(),
		"refs": _pay_refs.duplicate()
	}


func _pay_update_ui() -> void:
	if _pay_cfg.is_empty():
		return
	var enabled := bool(_pay_cfg.get("enabled", false))
	if _pay_status != null:
		_pay_status.visible = enabled
	if _btn_support != null:
		_btn_support.visible = enabled
	if _support_header != null:
		_support_header.visible = enabled
	var don_mr: Variant = _pay_cfg.get("donations", {})
	var donations: Dictionary = don_mr if don_mr is Dictionary else {}
	var don_ok := enabled and (str(donations.get("kofi", "")) != "" or str(donations.get("wise", "")) != "")
	if _btn_donate != null:
		_btn_donate.visible = don_ok
	if _vehicle_select != null:
		var count := mini(_vehicle_select.item_count, mini(VEHICLE_IDS.size(), VEHICLE_LABELS.size()))
		for i in range(count):
			var vid: String = VEHICLE_IDS[i]
			var base_label: String = VEHICLE_LABELS[i]
			if enabled and PRODUCT_BY_VEHICLE.has(vid) and not _unlocked.has(str(PRODUCT_BY_VEHICLE[vid])):
				_vehicle_select.set_item_text(i, base_label + " [LOCKED]")
			else:
				_vehicle_select.set_item_text(i, base_label)
	if not enabled or _pay_status == null:
		return
	var total := PRODUCT_BY_VEHICLE.size()
	var have := 0
	for pid_v in PRODUCT_BY_VEHICLE.values():
		if _unlocked.has(str(pid_v)):
			have += 1
	if have >= total:
		_pay_status.text = "SUPPORTER RIDES %d/%d · ALL UNLOCKED - thank you" % [have, total]
	else:
		_pay_status.text = "SUPPORTER RIDES %d/%d UNLOCKED" % [have, total]
	_refresh_preview_lock_state()


# --------------------------------------------------------------- showcase ---

func is_vehicle_preview_open() -> bool:
	return _preview_open


func is_play_window_open() -> bool:
	return _play_open


func is_menu_window_open() -> bool:
	return _menu_open


func open_play_window() -> void:
	if _preview_open:
		close_vehicle_preview()
	_menu_open = false
	_play_open = true
	_sync_window_state()
	if _btn_play_close != null:
		_btn_play_close.grab_focus()


func close_play_window() -> void:
	if not _play_open:
		return
	_play_open = false
	_sync_window_state()
	if _btn_play_online != null:
		_btn_play_online.grab_focus()


func open_menu_window() -> void:
	if _preview_open:
		close_vehicle_preview()
	_play_open = false
	_menu_open = true
	_sync_window_state()
	if _btn_menu_close != null:
		_btn_menu_close.grab_focus()


func close_menu_window() -> void:
	if not _menu_open:
		return
	_menu_open = false
	_sync_window_state()
	if _btn_menu != null:
		_btn_menu.grab_focus()


func _sync_window_state() -> void:
	## Single source of truth for the WindowLayer overlay + back-handler arming.
	var any_window := _play_open or _menu_open
	if _window_layer != null:
		_window_layer.visible = any_window
	if _play_window != null:
		_play_window.visible = _play_open
	if _menu_window != null:
		_menu_window.visible = _menu_open
	if any_window and _window_scroll != null:
		_window_scroll.scroll_vertical = 0
	_sync_back_group()
	_apply_safe_area(_safe)


func _sync_back_group() -> void:
	var want := _preview_open or _play_open or _menu_open
	if want and not is_in_group("back_handler"):
		add_to_group("back_handler")
	elif not want and is_in_group("back_handler"):
		remove_from_group("back_handler")
	Settings.call_deferred("sync_back_handler")


func open_vehicle_preview() -> void:
	_play_open = false
	_menu_open = false
	_preview_open = true
	_sync_window_state()
	if _btn_preview_toggle != null:
		_btn_preview_toggle.text = "HIDE 3D GARAGE"
	if _preview_stage != null and _preview_stage.has_method("set_preview_active"):
		_preview_stage.call("set_preview_active", true)
	_sync_vehicle_preview_from_selection(str(Settings.get_value("gameplay", "vehicle", "auto")))
	_apply_safe_area(_safe)
	if _scroll != null:
		_scroll.scroll_vertical = 0


func close_vehicle_preview() -> void:
	_preview_open = false
	_sync_back_group()
	if _btn_preview_toggle != null:
		_btn_preview_toggle.text = "3D GARAGE · PREVIEW"
	if _preview_stage != null and _preview_stage.has_method("set_preview_active"):
		_preview_stage.call("set_preview_active", false)
	_apply_safe_area(_safe)
	if _scroll != null:
		_scroll.scroll_vertical = 0


func toggle_vehicle_preview() -> void:
	Sfx.play_ui("ui_click")
	if _preview_open:
		close_vehicle_preview()
	else:
		open_vehicle_preview()


func _on_back_requested() -> void:
	if _play_open:
		Sfx.play_ui("ui_click")
		close_play_window()
	elif _menu_open:
		Sfx.play_ui("ui_click")
		close_menu_window()
	elif _preview_open:
		Sfx.play_ui("ui_click")
		close_vehicle_preview()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		if _play_open or _menu_open or _preview_open:
			get_viewport().set_input_as_handled()
			_on_back_requested()


func _sync_vehicle_preview_from_selection(vid: String) -> void:
	var clean := VehicleRegistry.sanitize_preference(vid)
	if clean == "":
		var uid := ""
		if typeof(Supabase) != TYPE_NIL and Supabase != null and "user_id" in Supabase:
			uid = str(Supabase.user_id)
		var dealt := VehicleRegistry.for_player(uid if uid != "" else "anonymous")
		_show_vehicle_preview(dealt, true)
	else:
		_show_vehicle_preview(StringName(clean), false)


func _cycle_preview(step: int) -> void:
	Sfx.play_ui("ui_click")
	var order := VehicleRegistry.preview_order()
	if order.is_empty():
		return
	var idx := order.find(_preview_vehicle)
	if idx < 0:
		idx = 0
	var next_veh: StringName = order[posmod(idx + step, order.size())]
	var vid := String(next_veh)
	if _pay_allow_vehicle(vid):
		Settings.set_value("gameplay", "vehicle", vid)
		if _vehicle_select != null:
			var sel_idx := VEHICLE_IDS.find(vid)
			if sel_idx >= 0:
				_vehicle_select.selected = sel_idx
		_show_vehicle_preview(next_veh, false)
	else:
		# Allow inspecting locked supporter rides & reading their abilities without
		# mutating Settings or immediately hijacking the page into checkout.
		_show_vehicle_preview(next_veh, false)


func _on_preview_unlock() -> void:
	Sfx.play_ui("ui_click")
	var vid := String(_preview_vehicle)
	_pay_open_checkout(str(PRODUCT_BY_VEHICLE.get(vid, "")))


func _show_vehicle_preview(vehicle: StringName, is_auto: bool) -> void:
	_preview_vehicle = vehicle
	_preview_is_auto = is_auto
	var info := VehicleRegistry.showcase_info(vehicle)
	var accent := Color(info.get("accent", UI.ACCENT))
	_goal_fire_accent = accent

	if _veh_name != null:
		_veh_name.text = str(info.get("name", "KIEPIE QUAD"))
		_veh_name.add_theme_color_override("font_color", UI.GOLD)
	if _veh_role != null:
		_veh_role.text = str(info.get("role", ""))
	if _slot_primary_title != null:
		_slot_primary_title.text = "[1] " + str(info.get("primary_name", ""))
	if _slot_primary_desc != null:
		_slot_primary_desc.text = str(info.get("primary_desc", ""))
	if _slot_heavy_title != null:
		_slot_heavy_title.text = "[2] " + str(info.get("heavy_name", ""))
	if _slot_heavy_desc != null:
		_slot_heavy_desc.text = str(info.get("heavy_desc", ""))
	if _slot_special_title != null:
		_slot_special_title.text = "[3] " + str(info.get("special_name", ""))
	if _slot_special_desc != null:
		_slot_special_desc.text = str(info.get("special_desc", ""))
	if _ability_passive != null:
		_ability_passive.text = "TRAIT: " + str(info.get("passive", ""))

	for slot_panel in [_slot_primary, _slot_heavy, _slot_special]:
		if slot_panel != null:
			slot_panel.add_theme_stylebox_override("panel", UI.ability_chip(accent))
	for bar in [_rate_bar, _impact_bar, _accuracy_bar]:
		if bar != null:
			bar.add_theme_stylebox_override("fill", UI.bar_fill(accent))

	var stats: Dictionary = info.get("stats", {})
	_stat_goal["rate"] = float(stats.get("rate", 0.75)) * 100.0
	_stat_goal["impact"] = float(stats.get("impact", 0.65)) * 100.0
	_stat_goal["accuracy"] = float(stats.get("accuracy", 0.70)) * 100.0
	if Settings.reduced_motion():
		_stat_cur["rate"] = _stat_goal["rate"]
		_stat_cur["impact"] = _stat_goal["impact"]
		_stat_cur["accuracy"] = _stat_goal["accuracy"]
		_fire_accent = _goal_fire_accent
		_apply_stat_bars()

	_refresh_preview_lock_state()
	if _preview_stage != null and _preview_stage.has_method("show_vehicle"):
		_preview_stage.call("show_vehicle", vehicle, accent)


func _refresh_preview_lock_state() -> void:
	var vid := String(_preview_vehicle)
	var locked := not _pay_allow_vehicle(vid)
	var info := VehicleRegistry.showcase_info(_preview_vehicle)
	if _status_badge != null:
		if locked:
			_status_badge.text = "SUPPORTER UNLOCK"
			_status_badge.add_theme_color_override("font_color", UI.WARN)
		elif _preview_is_auto:
			_status_badge.text = "AUTO DEAL · PREVIEW"
			_status_badge.add_theme_color_override("font_color", UI.INFO)
		else:
			_status_badge.text = "SELECTED RIDE"
			_status_badge.add_theme_color_override("font_color", UI.OK)
	if _btn_preview_action != null:
		_btn_preview_action.visible = locked
		if locked:
			_btn_preview_action.text = "UNLOCK " + str(info.get("name", vid))


func _sync_fire_uniforms(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.1)
	var reduced := Settings.reduced_motion()
	var motion := 0.0 if reduced else 0.35
	if reduced:
		_fire_time = 2.4
		_fire_accent = _goal_fire_accent
	else:
		_fire_time += dt
		_fire_accent = _fire_accent.lerp(_goal_fire_accent, 1.0 - exp(-6.5 * dt))
	if _drag_hint != null:
		_drag_hint.text = "DRAG TO ROTATE" if reduced else "DRAG TO SPIN"
	for fire_rect in [_fire_backdrop, _fire_veil]:
		if fire_rect != null and fire_rect.material is ShaderMaterial:
			var sm := fire_rect.material as ShaderMaterial
			sm.set_shader_parameter("u_time", _fire_time)
			sm.set_shader_parameter("u_motion", motion)
			sm.set_shader_parameter("u_accent_tint", Color(_fire_accent.r, _fire_accent.g, _fire_accent.b, 1.0))


func _sync_stat_bars(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.1)
	var reduced := Settings.reduced_motion()
	var alpha := 1.0 if reduced else (1.0 - exp(-10.0 * dt))
	for k in ["rate", "impact", "accuracy"]:
		_stat_cur[k] = lerpf(float(_stat_cur[k]), float(_stat_goal[k]), alpha)
	_apply_stat_bars()


func _apply_stat_bars() -> void:
	if _rate_bar != null:
		_rate_bar.value = float(_stat_cur["rate"])
	if _impact_bar != null:
		_impact_bar.value = float(_stat_cur["impact"])
	if _accuracy_bar != null:
		_accuracy_bar.value = float(_stat_cur["accuracy"])
