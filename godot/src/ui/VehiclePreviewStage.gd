extends Control
## Interactive rotating 3D turntable for the MainMenu vehicle showcase.
## Uses an isolated SubViewport (own_world_3d = true, transparent_bg = true)
## with 3-point OmniLight3D studio lighting (no WorldEnvironment or shadow maps)
## to stay fast on mobile WebGL2, and stays UPDATE_DISABLED until opened.

const MAX_FRAME_DT := 0.1
const AUTO_SPIN_SPEED := 0.58
const DRAG_SENSITIVITY := 0.011

var _vp: SubViewport = null
var _display: TextureRect = null
var _active := false
var _rig_root: Node3D = null
var _pivot: Node3D = null
var _model: Node3D = null
var _cam: Camera3D = null
var _pedestal_ring_mat: StandardMaterial3D = null
var _fire_rim_light: OmniLight3D = null
var _anim_player: AnimationPlayer = null

var _scene_cache: Dictionary = {}
var _active_vehicle: StringName = &""
var _dragging := false
var _drag_vel := 0.0
var _drag_pause := 0.0
var _yaw := 0.58
var _cam_dist := 3.85
var _cam_y := 1.45
var _target_y := 0.56
var _goal_dist := 3.85
var _goal_cam_y := 1.45
var _goal_target_y := 0.56
var _pop_scale := 1.0
var _accent := Color(1.0, 0.55, 0.16)
var _goal_accent := Color(1.0, 0.55, 0.16)
var _has_shown := false


static func _exp_decay(current: float, target: float, rate: float, dt: float) -> float:
	return target + (current - target) * exp(-rate * maxf(dt, 0.0))


func _ready() -> void:
	clip_contents = true
	resized.connect(_sync_viewport_size)
	_vp = get_node_or_null("PreviewViewport") as SubViewport
	_display = get_node_or_null("PreviewDisplay") as TextureRect
	if _vp == null:
		return
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.use_hdr_2d = false
	_vp.scaling_3d_scale = 1.0
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _display != null:
		_display.texture = _vp.get_texture()
	_build_studio()
	_sync_camera_and_lights(true)
	set_process(false)


func set_preview_active(active: bool) -> void:
	_active = active
	set_process(active)
	if _vp != null:
		_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if active:
		_sync_viewport_size()


func is_preview_active() -> bool:
	return _active


func _sync_viewport_size() -> void:
	if _vp == null or not _active:
		return
	var dpr := 1.0
	if DisplayServer.get_name() != "headless":
		var s := DisplayServer.screen_get_scale()
		if is_finite(s) and s > 0.0:
			dpr = clampf(s, 1.0, 2.0)
	var sz := size
	if sz.x < 16.0 or sz.y < 16.0:
		return
	var target := Vector2i(clampi(int(roundf(sz.x * dpr)), 160, 960), clampi(int(roundf(sz.y * dpr)), 120, 640))
	if _vp.size != target:
		_vp.size = target


func _exit_tree() -> void:
	if _model != null and is_instance_valid(_model):
		_model.queue_free()
	_model = null
	_anim_player = null
	_scene_cache.clear()


func _build_studio() -> void:
	if _vp == null:
		return
	_rig_root = Node3D.new()
	_rig_root.name = "RigRoot"
	_vp.add_child(_rig_root)

	var pedestal := Node3D.new()
	pedestal.name = "Pedestal"
	_rig_root.add_child(pedestal)

	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 1.32
	base_mesh.bottom_radius = 1.40
	base_mesh.height = 0.07
	base_mesh.radial_segments = 36
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.09, 0.10, 0.13)
	base_mat.metallic = 0.72
	base_mat.roughness = 0.30
	base_mesh.material = base_mat
	var base_mi := MeshInstance3D.new()
	base_mi.name = "PedestalBase"
	base_mi.mesh = base_mesh
	base_mi.position = Vector3(0.0, -0.036, 0.0)
	base_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pedestal.add_child(base_mi)

	var halo_mesh := TorusMesh.new()
	halo_mesh.outer_radius = 1.44
	halo_mesh.inner_radius = 1.36
	halo_mesh.rings = 40
	halo_mesh.ring_segments = 10
	_pedestal_ring_mat = StandardMaterial3D.new()
	_pedestal_ring_mat.albedo_color = Color(_accent.r, _accent.g, _accent.b, 0.85)
	_pedestal_ring_mat.emission_enabled = true
	_pedestal_ring_mat.emission = _accent
	_pedestal_ring_mat.emission_energy_multiplier = 2.4
	_pedestal_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pedestal_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pedestal_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_mesh.material = _pedestal_ring_mat
	var halo_mi := MeshInstance3D.new()
	halo_mi.name = "PedestalHalo"
	halo_mi.mesh = halo_mesh
	halo_mi.position = Vector3(0.0, 0.004, 0.0)
	halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pedestal.add_child(halo_mi)

	var inner_ring_mesh := TorusMesh.new()
	inner_ring_mesh.outer_radius = 1.05
	inner_ring_mesh.inner_radius = 1.02
	inner_ring_mesh.rings = 32
	inner_ring_mesh.ring_segments = 8
	var inner_mat := StandardMaterial3D.new()
	inner_mat.albedo_color = Color(1.0, 0.62, 0.18, 0.45)
	inner_mat.emission_enabled = true
	inner_mat.emission = Color(1.0, 0.56, 0.14)
	inner_mat.emission_energy_multiplier = 1.6
	inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	inner_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	inner_ring_mesh.material = inner_mat
	var inner_mi := MeshInstance3D.new()
	inner_mi.name = "InnerFireRing"
	inner_mi.mesh = inner_ring_mesh
	inner_mi.position = Vector3(0.0, 0.005, 0.0)
	inner_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pedestal.add_child(inner_mi)

	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	_rig_root.add_child(_pivot)

	var key := OmniLight3D.new()
	key.name = "KeyLight"
	key.position = Vector3(2.8, 3.6, 3.4)
	key.light_color = Color(1.0, 0.94, 0.85)
	key.light_energy = 2.8
	key.omni_range = 16.0
	key.shadow_enabled = false
	_rig_root.add_child(key)

	_fire_rim_light = OmniLight3D.new()
	_fire_rim_light.name = "FireRimLight"
	_fire_rim_light.position = Vector3(-2.6, 1.1, -2.8)
	_fire_rim_light.light_color = Color(1.0, 0.44, 0.14)
	_fire_rim_light.light_energy = 2.4
	_fire_rim_light.omni_range = 14.0
	_fire_rim_light.shadow_enabled = false
	_rig_root.add_child(_fire_rim_light)

	var fill := OmniLight3D.new()
	fill.name = "CoolFillLight"
	fill.position = Vector3(-2.9, 2.7, 2.4)
	fill.light_color = Color(0.58, 0.78, 1.0)
	fill.light_energy = 1.5
	fill.omni_range = 16.0
	fill.shadow_enabled = false
	_rig_root.add_child(fill)

	_cam = Camera3D.new()
	_cam.name = "PreviewCamera"
	_cam.current = true
	_cam.fov = 36.0
	_cam.near = 0.1
	_cam.far = 40.0
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.56, 0.54, 0.62)
	env.ambient_light_energy = 0.85
	env.glow_enabled = false
	_cam.environment = env
	_rig_root.add_child(_cam)


func show_vehicle(vehicle: StringName, accent: Color = Color(1.0, 0.55, 0.16)) -> void:
	var info := VehicleRegistry.showcase_info(vehicle)
	var cam_spec: Dictionary = info.get("cam", {})
	_goal_target_y = float(cam_spec.get("target_y", 0.56))
	_goal_dist = float(cam_spec.get("dist", 3.85))
	_goal_cam_y = float(cam_spec.get("cam_y", 1.45))
	_goal_accent = accent

	var reduced := _is_reduced_motion()
	if not _has_shown:
		_yaw = float(cam_spec.get("start_yaw", 0.58))
		_cam_dist = _goal_dist
		_cam_y = _goal_cam_y
		_target_y = _goal_target_y
		_accent = _goal_accent
		_has_shown = true

	if vehicle == _active_vehicle and _model != null and is_instance_valid(_model):
		_sync_camera_and_lights(reduced)
		return

	if _model != null and is_instance_valid(_model):
		if _model.get_parent() != null:
			_model.get_parent().remove_child(_model)
		_model.queue_free()
	_model = null
	_anim_player = null
	_active_vehicle = vehicle

	var glb_path := VehicleRegistry.model_path(vehicle)
	var ps: PackedScene = _scene_cache.get(glb_path, null) as PackedScene
	if ps == null:
		ps = load(glb_path) as PackedScene
		if ps != null:
			_scene_cache[glb_path] = ps
	if ps == null or _pivot == null:
		return

	var inst := ps.instantiate() as Node3D
	if inst == null:
		return
	var bounds := _compute_local_bounds(inst)
	var mn: Vector3 = bounds["min"]
	var mx: Vector3 = bounds["max"]
	var ctr := (mn + mx) * 0.5
	inst.position = Vector3(-ctr.x, -mn.y, -ctr.z)
	_pivot.add_child(inst)
	_model = inst

	var clip := str(info.get("idle_clip", ""))
	if clip != "":
		for cand in inst.find_children("*", "AnimationPlayer", true, false):
			if cand is AnimationPlayer:
				_anim_player = cand as AnimationPlayer
				break
		if _anim_player != null and _anim_player.has_animation(clip):
			_anim_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			_anim_player.speed_scale = 0.0 if reduced else 0.85
			_anim_player.play(clip)

	_pop_scale = 1.0 if reduced else 0.91
	_sync_camera_and_lights(reduced)


func _compute_local_bounds(root_node: Node3D) -> Dictionary:
	var mn := Vector3(1.0e9, 1.0e9, 1.0e9)
	var mx := Vector3(-1.0e9, -1.0e9, -1.0e9)
	var found := false
	for m in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != root_node:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var aabb := mi.get_aabb()
		for i in range(8):
			var pt := xf * aabb.get_endpoint(i)
			mn = mn.min(pt)
			mx = mx.max(pt)
			found = true
	if not found:
		return {"min": Vector3.ZERO, "max": Vector3.ONE}
	return {"min": mn, "max": mx}


func _is_reduced_motion() -> bool:
	var s := get_node_or_null("/root/Settings")
	if s != null and s.has_method("reduced_motion"):
		return bool(s.call("reduced_motion"))
	return false


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				_drag_vel = 0.0
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_yaw = wrapf(_yaw + mm.relative.x * DRAG_SENSITIVITY, -PI, PI)
		_drag_vel = clampf(mm.relative.x * 0.35, -6.0, 6.0)
		_drag_pause = 2.0
		accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_dragging = st.pressed
		if st.pressed:
			_drag_vel = 0.0
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if absf(sd.relative.y) > absf(sd.relative.x) * 1.4:
			return
		_dragging = true
		_yaw = wrapf(_yaw + sd.relative.x * DRAG_SENSITIVITY, -PI, PI)
		_drag_vel = clampf(sd.relative.x * 0.35, -6.0, 6.0)
		_drag_pause = 2.0
		accept_event()


func _process(delta: float) -> void:
	var dt := clampf(delta, 0.0, MAX_FRAME_DT)
	var reduced := _is_reduced_motion()
	if _anim_player != null and is_instance_valid(_anim_player):
		_anim_player.speed_scale = 0.0 if reduced else 0.85

	if _drag_pause > 0.0:
		_drag_pause = maxf(0.0, _drag_pause - dt)

	if not reduced:
		if not _dragging:
			if absf(_drag_vel) > 0.01:
				_yaw = wrapf(_yaw + _drag_vel * dt, -PI, PI)
				_drag_vel *= exp(-7.0 * dt)
			elif _drag_pause <= 0.0:
				_yaw = wrapf(_yaw + AUTO_SPIN_SPEED * dt, -PI, PI)
		_cam_dist = _exp_decay(_cam_dist, _goal_dist, 9.0, dt)
		_cam_y = _exp_decay(_cam_y, _goal_cam_y, 9.0, dt)
		_target_y = _exp_decay(_target_y, _goal_target_y, 9.0, dt)
		_pop_scale = _exp_decay(_pop_scale, 1.0, 12.0, dt)
		_accent = _accent.lerp(_goal_accent, 1.0 - exp(-8.0 * dt))
	else:
		_drag_vel = 0.0
		_cam_dist = _goal_dist
		_cam_y = _goal_cam_y
		_target_y = _goal_target_y
		_pop_scale = 1.0
		_accent = _goal_accent

	_sync_camera_and_lights(reduced)


func _sync_camera_and_lights(_reduced: bool) -> void:
	if _pivot != null:
		_pivot.rotation.y = _yaw
		_pivot.scale = Vector3.ONE * _pop_scale
	if _cam != null:
		_cam.position = Vector3(0.0, _cam_y, _cam_dist)
		_cam.look_at(Vector3(0.0, _target_y, 0.0), Vector3.UP)
	if _pedestal_ring_mat != null:
		_pedestal_ring_mat.albedo_color = Color(_accent.r, _accent.g, _accent.b, 0.85)
		_pedestal_ring_mat.emission = _accent
	if _fire_rim_light != null:
		var warm := Color(1.0, 0.44, 0.14)
		_fire_rim_light.light_color = warm.lerp(_accent, 0.45)


func get_active_vehicle() -> StringName:
	return _active_vehicle


func get_turntable_yaw() -> float:
	return _yaw


func get_active_model() -> Node3D:
	return _model


func is_auto_rotating() -> bool:
	return not _is_reduced_motion() and not _dragging and _drag_pause <= 0.0
