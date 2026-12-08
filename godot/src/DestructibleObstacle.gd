extends StaticBody3D
## Smashable level obstacle (ramps, cover blocks, kerb/jersey barriers).
##
## Duck-types the DestructibleBuilding contract used by CombatAoe,
## CombatController and every projectile: `_intact`, `_body_size`,
## `take_damage()`, `smash()`. Deliberately does NOT bump the building-only
## smash counter (4/4 in TestRide, 7/7 in Arena).
## Debris is bounded and skipped entirely under reduced motion / particles=0,
## so a single rocket cannot flood the tree with hundreds of RigidBody3Ds.

signal smashed(obstacle_name: String)
signal respawned(obstacle_name: String)

const VFX := preload("res://src/game/VfxFactory.gd")
const MAX_OBSTACLE_DEBRIS := 24
const RESPAWN_TIME := 60.0  # seconds
const DEBRIS_LIFETIME := 9.0  # seconds; caps tree churn from chained blasts

@export var max_health := 60.0
@export var debris_pieces := 5
@export var obstacle_name := "Obstacle"
## Long barrier runs are split into many segments; each segment smashing on its
## own must not flood the scene with debris. Zero keeps collisions/VFX only.
@export var spawn_debris := true
## Speed-based ram trigger. Disabled on long barrier runs: 154 monitoring
## Area3Ds would be pure mobile overhead — those segments are still smashable
## by weapons and blasts.
@export var enable_smash_trigger := true
## When false, the obstacle cannot be smashed by bike impact (speed trigger),
## but can still be destroyed by weapons/explosions via take_damage().
@export var destructible_by_impact := true

var _intact := true
var _health := 60.0
var _body_size := Vector3.ONE
var _damage_mat: StandardMaterial3D = null
var _respawn_timer: Timer = null

static var _debris_meshes: Array[BoxMesh] = []
static var _debris_shapes: Array[BoxShape3D] = []
static var _debris_mats: Array[StandardMaterial3D] = []


static func _ensure_debris_pool() -> void:
	if not _debris_meshes.is_empty():
		return
	for sz in [Vector3(0.30, 0.24, 0.30), Vector3(0.48, 0.36, 0.42)]:
		var bm := BoxMesh.new()
		bm.size = sz
		_debris_meshes.append(bm)
		var bs := BoxShape3D.new()
		bs.size = sz
		_debris_shapes.append(bs)
	for shade in [0.62, 0.82]:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.42 * shade, 0.40 * shade, 0.38 * shade, 1.0)
		mat.roughness = 0.9
		_debris_mats.append(mat)


func _ready() -> void:
	add_to_group("destructible")
	_health = max_health
	# First BoxShape3D supplies the blast-distance size (CombatAoe reads it).
	for child in get_children():
		if child is CollisionShape3D:
			var shape := (child as CollisionShape3D).shape
			if shape is BoxShape3D:
				_body_size = (shape as BoxShape3D).size
				break
	# Only create the speed-trigger Area3D if both flags allow impact destruction.
	if not enable_smash_trigger or not destructible_by_impact:
		return
	var area := Area3D.new()
	area.name = "SmashTrigger"
	area.monitoring = true
	area.monitorable = false
	area.collision_layer = 0
	area.collision_mask = 1  # bike is on layer 1
	var trigger_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = _body_size + Vector3(0.35, 0.35, 0.35)
	trigger_shape.shape = box
	area.add_child(trigger_shape)
	area.body_entered.connect(_on_body_entered)
	add_child(area)


func _on_body_entered(body: Node) -> void:
	if not _intact or not body.is_in_group("bike"):
		return
	var speed := 0.0
	if body is VehicleBody3D:
		speed = (body as VehicleBody3D).linear_velocity.length()
	elif body is RigidBody3D:
		speed = (body as RigidBody3D).linear_velocity.length()
	if speed >= 4.5:
		smash()


func take_damage(amount: float, impulse: Vector3 = Vector3.ZERO,
		hit_point: Vector3 = Vector3.ZERO) -> void:
	if not _intact or not is_finite(amount) or amount <= 0.0:
		return
	_health -= amount
	if _health <= 0.0:
		smash(impulse)
		return
	var main_mesh := get_node_or_null("Mesh") as MeshInstance3D
	if main_mesh == null:
		for child in get_children():
			if child is MeshInstance3D:
				main_mesh = child as MeshInstance3D
				break
	if main_mesh != null:
		if _damage_mat == null and main_mesh.mesh != null:
			var src := main_mesh.get_active_material(0)
			if src is StandardMaterial3D:
				_damage_mat = (src as StandardMaterial3D).duplicate() as StandardMaterial3D
				main_mesh.material_override = _damage_mat
		if _damage_mat != null:
			_damage_mat.emission_enabled = true
			_damage_mat.emission = Color(1.0, 0.45, 0.16)
			_damage_mat.emission_energy_multiplier = 0.45
			var w_mat: WeakRef = weakref(_damage_mat)
			var flash := main_mesh.create_tween()
			flash.tween_property(_damage_mat, "emission_energy_multiplier", 0.0, 0.09)
			flash.tween_callback(func() -> void:
				var m := w_mat.get_ref() as StandardMaterial3D
				if m != null:
					m.emission_enabled = false)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null:
		var sfx_pos := hit_point if hit_point != Vector3.ZERO else global_position
		if sfx.has_method("play_3d"):
			sfx.call("play_3d", "impact", sfx_pos, -6.0, 0.7)
		elif sfx.has_method("play"):
			sfx.call("play", "impact", -6.0, 0.7)


func smash(impulse: Vector3 = Vector3.ZERO) -> void:
	if not _intact:
		return
	_intact = false
	collision_layer = 0
	collision_mask = 0
	var origin := global_position
	# Hide visuals and disable colliders (deferred: smash can run in a physics flush).
	for child in get_children():
		if child is VisualInstance3D:
			(child as VisualInstance3D).visible = false
		elif child is CollisionShape3D:
			(child as CollisionShape3D).set_deferred("disabled", true)
		elif child is Area3D and child.name == "SmashTrigger":
			(child as Area3D).set_deferred("monitoring", false)
	var parent := get_parent()
	var q := Settings.quality_multiplier()
	var reduced := Settings.reduced_motion()
	var count := 0 if reduced or q <= 0.0 or not spawn_debris \
			else clampi(int(debris_pieces * q), 0, MAX_OBSTACLE_DEBRIS)
	if parent != null and count > 0:
		_ensure_debris_pool()
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(obstacle_name) + int(abs(origin.x * 997.0)) + int(abs(origin.z * 911.0))
		for i in range(count):
			var variant := rng.randi_range(0, _debris_meshes.size() - 1)
			var chunk := RigidBody3D.new()
			chunk.mass = rng.randf_range(6.0, 18.0)
			chunk.collision_layer = 0
			chunk.collision_mask = 1
			chunk.continuous_cd = false
			var col := CollisionShape3D.new()
			col.shape = _debris_shapes[variant]
			chunk.add_child(col)
			var mesh := MeshInstance3D.new()
			mesh.mesh = _debris_meshes[variant]
			mesh.material_override = _debris_mats[rng.randi_range(0, _debris_mats.size() - 1)]
			chunk.add_child(mesh)
			chunk.add_to_group("building_debris")
			parent.add_child(chunk)
			chunk.global_position = origin + Vector3(
					rng.randf_range(-0.7, 0.7), rng.randf_range(0.2, 1.0),
					rng.randf_range(-0.7, 0.7))
			var outward := Vector3(rng.randf_range(-1.0, 1.0), 0.0,
					rng.randf_range(-1.0, 1.0)).normalized()
			chunk.linear_velocity = outward * rng.randf_range(1.5, 4.0) \
					+ Vector3(0.0, rng.randf_range(1.5, 3.5), 0.0) + impulse * 0.20
			chunk.angular_velocity = Vector3(rng.randf_range(-5.0, 5.0),
					rng.randf_range(-5.0, 5.0), rng.randf_range(-5.0, 5.0))
			# 9 s debris lifetime cap — prevents tree churn from chained blasts.
			var dtimer := Timer.new()
			dtimer.one_shot = true
			dtimer.wait_time = DEBRIS_LIFETIME
			dtimer.timeout.connect(func() -> void:
				if is_instance_valid(chunk):
					chunk.remove_from_group("building_debris")
					chunk.queue_free()
			)
			chunk.add_child(dtimer)
			dtimer.start()
	# Cap the shared debris group so a chained barrier blast cannot explode it.
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var existing := tree.get_nodes_in_group("building_debris")
		var excess := existing.size() - 56
		for victim in existing:
			if excess <= 0:
				break
			if is_instance_valid(victim):
				(victim as Node).remove_from_group("building_debris")
				(victim as Node).queue_free()
				excess -= 1
	# VFX + audio (no extra lights).
	if not reduced and parent != null:
		VFX.smash_burst(parent, origin, _body_size)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null:
		if sfx.has_method("play_3d"):
			sfx.call("play_3d", "impact", origin, -5.0, 0.8)
		elif sfx.has_method("play"):
			sfx.call("play", "impact", -5.0, 0.8)
	emit_signal("smashed", obstacle_name)

	# Schedule respawn after 60 seconds.
	if _respawn_timer == null:
		_respawn_timer = Timer.new()
		_respawn_timer.one_shot = true
		_respawn_timer.timeout.connect(_on_respawn_timeout)
		add_child(_respawn_timer)
	_respawn_timer.wait_time = RESPAWN_TIME
	_respawn_timer.start()


func _on_respawn_timeout() -> void:
	# Occupied respawn deferral: if a bike or hazard is on top of the spawn
	# volume, defer by 2 s and re-check. Ignore Ground/static level geometry on layer 1.
	var space := get_world_3d()
	if space != null:
		var shape := BoxShape3D.new()
		shape.size = _body_size
		var params := PhysicsShapeQueryParameters3D.new()
		params.shape_rid = shape.get_rid()
		params.transform = global_transform
		params.collision_mask = 1 | 2  # layer 1 = bikes, layer 2 = hazards
		params.exclude = [get_rid()]
		var overlap := space.direct_space_state.intersect_shape(params, 16)
		var blocked := false
		for hit in overlap:
			var col: Variant = (hit as Dictionary).get("collider", null)
			if col is Node:
				var node := col as Node
				if node.is_in_group("bike") or node.is_in_group("hazard"):
					blocked = true
					break
		if blocked:
			# Defer respawn by 2 s.
			if _respawn_timer != null:
				_respawn_timer.wait_time = 2.0
				_respawn_timer.start()
			return

	_intact = true
	_health = max_health
	collision_layer = 1
	collision_mask = 1
	# Restore visuals and colliders.
	for child in get_children():
		if child is VisualInstance3D:
			(child as VisualInstance3D).visible = true
		elif child is CollisionShape3D:
			(child as CollisionShape3D).set_deferred("disabled", false)
		elif child is Area3D and child.name == "SmashTrigger":
			(child as Area3D).set_deferred("monitoring", true)
	# Reset damage material if any.
	if _damage_mat != null:
		_damage_mat.emission_enabled = false
	emit_signal("respawned", obstacle_name)
