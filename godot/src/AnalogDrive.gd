extends Control
## RIGHT pad: PlayStation style D-pad drawn by the touch overlay (see TouchControls.gd).
## UP holds FIRE, DOWN cycles the weapon, LEFT/RIGHT trigger the dodge cartwheel.
## Gas now lives on the left driving pad. Pure view: all input arbitration lives
## in TouchControls.gd.

var value := 0.0             ## -1 .. 1, horizontal dodge deflection (display only)
var fire_value := 0.0        ## 0 .. 1, upward deflection (display only)
var fire_active := false     ## true while the UP threshold is held
var swap_value := 0.0        ## 0 .. 1, downward weapon-switch deflection (display only)
var swap_active := false     ## true while the DOWN weapon-switch threshold is held
var dodge_left_active := false
var dodge_right_active := false

var _display_value := 0.0
var _display_fire := 0.0
var _display_swap := 0.0
var _drawn_fire := false
var _drawn_swap := false
var _drawn_left := false
var _drawn_right := false

const DEADZONE := 0.15
const TRACK := Color(0.08, 0.10, 0.14, 0.86)
const TRACK_INNER := Color(0.14, 0.18, 0.25, 0.90)
const TRACK_EDGE := Color(0.55, 0.65, 0.78, 0.62)
const TRACK_SPECULAR := Color(1.0, 1.0, 1.0, 0.12)
const FIRE_GLOW := Color(1.0, 0.45, 0.12, 0.42)
const FIRE_GUIDE := Color(1.0, 0.66, 0.26, 0.80)
const FIRE_LIT := Color(1.0, 0.82, 0.30, 1.0)
const DODGE_GLOW := Color(0.26, 0.80, 1.0, 0.34)
const DODGE_GUIDE := Color(0.52, 0.86, 1.0, 0.78)
const DODGE_LIT := Color(0.62, 0.92, 1.0, 1.0)
const SWAP_GLOW := Color(0.75, 0.32, 1.0, 0.40)
const SWAP_GUIDE := Color(0.84, 0.58, 1.0, 0.82)
const SWAP_LIT := Color(0.95, 0.76, 1.0, 1.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # TouchCapture hit-tests this rect
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(44, 44)


func _process(delta: float) -> void:
	var prev_x := _display_value
	var prev_f := _display_fire
	var prev_s := _display_swap
	var prev_fire := _drawn_fire
	var prev_swap := _drawn_swap
	var prev_left := _drawn_left
	var prev_right := _drawn_right
	if Settings.reduced_motion():
		_display_value = value
		_display_fire = fire_value
		_display_swap = swap_value
	else:
		var alpha := 1.0 - exp(-22.0 * minf(maxf(delta, 0.0), 0.1))
		_display_value = lerpf(_display_value, value, alpha)
		_display_fire = lerpf(_display_fire, fire_value, alpha)
		_display_swap = lerpf(_display_swap, swap_value, alpha)
	_drawn_fire = fire_active
	_drawn_swap = swap_active
	_drawn_left = dodge_left_active
	_drawn_right = dodge_right_active
	if not is_equal_approx(prev_x, _display_value) \
			or not is_equal_approx(prev_f, _display_fire) \
			or not is_equal_approx(prev_s, _display_swap) \
			or prev_fire != _drawn_fire or prev_swap != _drawn_swap \
			or prev_left != _drawn_left or prev_right != _drawn_right:
		queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 2.0 or h <= 2.0:
		return
	var cx := w * 0.5
	var cy := h * 0.5
	var arm_span := minf(w, h)
	var t := arm_span * 0.34
	var arm := arm_span * 0.29
	var hub := t * 0.5
	var r := maxf(t * 0.22, 2.0)

	# Cross body: edge then recessed track (two rounded bars).
	_rounded(cx, cy, t + 2.0, t + 2.0 * arm + 2.0, r, TRACK_EDGE)
	_rounded(cx, cy, t + 2.0 * arm + 2.0, t + 2.0, r, TRACK_EDGE)
	_rounded(cx, cy, t, t + 2.0 * arm, r, TRACK)
	_rounded(cx, cy, t + 2.0 * arm, t, r, TRACK)

	# Deflection glows behind the four buttons.
	if _display_fire > 0.02 or fire_active:
		var f_col := FIRE_GLOW
		f_col.a *= 0.85 if fire_active else clampf(_display_fire * 0.7, 0.0, 0.7)
		draw_circle(Vector2(cx, cy - hub - arm * 0.5), t * 0.52, f_col)
	if _display_swap > 0.02 or swap_active:
		var s_col := SWAP_GLOW
		s_col.a *= 0.85 if swap_active else clampf(_display_swap * 0.7, 0.0, 0.7)
		draw_circle(Vector2(cx, cy + hub + arm * 0.5), t * 0.52, s_col)
	if _display_value < -0.02 or dodge_left_active:
		var l_col := DODGE_GLOW
		l_col.a *= 0.85 if dodge_left_active else clampf(-_display_value * 0.7, 0.0, 0.7)
		draw_circle(Vector2(cx - hub - arm * 0.5, cy), t * 0.52, l_col)
	if _display_value > 0.02 or dodge_right_active:
		var rc := DODGE_GLOW
		rc.a *= 0.85 if dodge_right_active else clampf(_display_value * 0.7, 0.0, 0.7)
		draw_circle(Vector2(cx + hub + arm * 0.5, cy), t * 0.52, rc)

	# Four discrete direction buttons with tiny descriptions on each.
	var btn := t * 0.94
	var up_col := FIRE_LIT if fire_active else FIRE_GUIDE
	var down_col := SWAP_LIT if swap_active else SWAP_GUIDE
	var left_col := DODGE_LIT if dodge_left_active else DODGE_GUIDE
	var right_col := DODGE_LIT if dodge_right_active else DODGE_GUIDE
	var centres := [
		Vector2(cx, cy - hub - arm * 0.5),
		Vector2(cx, cy + hub + arm * 0.5),
		Vector2(cx - hub - arm * 0.5, cy),
		Vector2(cx + hub + arm * 0.5, cy),
	]
	var cols := [up_col, down_col, left_col, right_col]
	var active := [fire_active, swap_active, dodge_left_active, dodge_right_active]
	var labels := ["FIRE", "SWAP", "DODGE L", "DODGE R"]
	for i in range(4):
		# Opaque fill: the guide colours are semi-transparent, and the four
		# overlapping _rounded() primitives would otherwise show clover seams.
		var fill: Color = cols[i] if active[i] else TRACK_INNER.lerp(cols[i], 0.55)
		fill.a = 1.0
		_rounded(centres[i].x, centres[i].y, btn, btn, maxf(btn * 0.22, 2.0), fill)
		if ThemeDB.fallback_font != null and h >= 72.0:
			var font := ThemeDB.fallback_font
			# Fit the tiny description inside the arm button on a 148 px phone
			# pad as well as on desktop.
			var fsize := clampi(int(btn / 5.5), 8, 11)
			var strw := font.get_string_size(labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
			while strw > btn - 4.0 and fsize > 7:
				fsize -= 1
				strw = font.get_string_size(labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
			# Dark ink on the bright arm colours: the guide/lit colours are all
			# high-luminance, so drawing the label in the same colour hid it.
			draw_string(font, Vector2(centres[i].x - strw * 0.5, centres[i].y + fsize * 0.35),
					labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize,
					Color(0.06, 0.07, 0.10, 0.92))

	# Centre hub + specular top edge.
	_rounded(cx, cy, t * 0.72, t * 0.72, maxf(t * 0.18, 2.0), TRACK_INNER)
	draw_line(Vector2(cx - t * 0.5, cy - hub - arm + 1.0),
			Vector2(cx + t * 0.5, cy - hub - arm + 1.0), TRACK_SPECULAR, 1.5)


func _rounded(cx: float, cy: float, w: float, h: float, r: float, col: Color) -> void:
	draw_rect(Rect2(cx - w * 0.5 + r, cy - h * 0.5, w - 2.0 * r, h), col)
	draw_rect(Rect2(cx - w * 0.5, cy - h * 0.5 + r, w, h - 2.0 * r), col)
	draw_circle(Vector2(cx - w * 0.5 + r, cy - h * 0.5 + r), r, col)
	draw_circle(Vector2(cx + w * 0.5 - r, cy - h * 0.5 + r), r, col)
	draw_circle(Vector2(cx - w * 0.5 + r, cy + h * 0.5 - r), r, col)
	draw_circle(Vector2(cx + w * 0.5 - r, cy + h * 0.5 - r), r, col)
