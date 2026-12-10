extends Node3D

const WORLD_SIZE := 40
const CELL_SIZE := 2.0
const MOVE_SPEED := 5.2
const LOOK_SENSITIVITY := 0.004

var player: CharacterBody3D
var camera: Camera3D
var pitch := 0.0
var yaw := 0.0
var look_touch := -1
var last_touch := Vector2.ZERO
var move_forward := false
var move_back := false
var move_left := false
var move_right := false
var jump_requested := false
var info_label: Label

func _ready() -> void:
	_setup_environment()
	_create_terrain()
	_create_trees()
	_create_player()
	_create_mobile_ui()

func _setup_environment() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.20, 0.38, 0.58)
	sky_mat.sky_horizon_color = Color(0.72, 0.82, 0.88)
	sky_mat.ground_bottom_color = Color(0.12, 0.16, 0.12)
	sky_mat.ground_horizon_color = Color(0.48, 0.55, 0.48)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.86)
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.63, 0.72, 0.76)
	env.fog_density = 0.006
	env.fog_sky_affect = 0.7
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	add_child(sun)

func _height_at(x: float, z: float) -> float:
	var broad := sin(x * 0.075) * 2.4 + cos(z * 0.062) * 2.0
	var detail := sin((x + z) * 0.16) * 0.55 + cos((x - z) * 0.12) * 0.45
	var hill := maxf(0.0, 1.0 - Vector2(x - 14.0, z + 10.0).length() / 19.0) * 4.0
	return broad + detail + hill

func _create_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in range(WORLD_SIZE):
		for x in range(WORLD_SIZE):
			var x0 := (float(x) - WORLD_SIZE * 0.5) * CELL_SIZE
			var z0 := (float(z) - WORLD_SIZE * 0.5) * CELL_SIZE
			var x1 := x0 + CELL_SIZE
			var z1 := z0 + CELL_SIZE
			var p00 := Vector3(x0, _height_at(x0, z0), z0)
			var p10 := Vector3(x1, _height_at(x1, z0), z0)
			var p01 := Vector3(x0, _height_at(x0, z1), z1)
			var p11 := Vector3(x1, _height_at(x1, z1), z1)
			_add_ground_vertex(st, p00)
			_add_ground_vertex(st, p01)
			_add_ground_vertex(st, p10)
			_add_ground_vertex(st, p10)
			_add_ground_vertex(st, p01)
			_add_ground_vertex(st, p11)
	st.generate_normals()
	var mesh := st.commit()
	var terrain := MeshInstance3D.new()
	terrain.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	terrain.material_override = mat
	add_child(terrain)

	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(mesh.get_faces())
	collision.shape = shape
	body.add_child(collision)
	add_child(body)

func _add_ground_vertex(st: SurfaceTool, p: Vector3) -> void:
	var shade := clampf(0.52 + p.y * 0.018, 0.34, 0.76)
	var green := Color(0.18, shade, 0.20)
	if p.y > 4.5:
		green = Color(0.38, 0.43, 0.36)
	st.set_color(green)
	st.add_vertex(p)

func _create_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 73421
	for i in range(75):
		var x := rng.randf_range(-WORLD_SIZE * 0.85, WORLD_SIZE * 0.85)
		var z := rng.randf_range(-WORLD_SIZE * 0.85, WORLD_SIZE * 0.85)
		if Vector2(x, z).length() < 7.0:
			continue
		var ground := _height_at(x, z)
		var tree := Node3D.new()
		tree.position = Vector3(x, ground, z)
		add_child(tree)

		var trunk := MeshInstance3D.new()
		var trunk_mesh := CylinderMesh.new()
		trunk_mesh.top_radius = 0.18
		trunk_mesh.bottom_radius = 0.28
		trunk_mesh.height = rng.randf_range(2.2, 3.2)
		trunk.mesh = trunk_mesh
		trunk.position.y = trunk_mesh.height * 0.5
		var bark := StandardMaterial3D.new()
		bark.albedo_color = Color(0.28, 0.17, 0.10)
		trunk.material_override = bark
		tree.add_child(trunk)

		var crown := MeshInstance3D.new()
		var crown_mesh := SphereMesh.new()
		crown_mesh.radius = rng.randf_range(1.0, 1.5)
		crown_mesh.height = crown_mesh.radius * 1.8
		crown.mesh = crown_mesh
		crown.position.y = trunk_mesh.height + 0.65
		var leaves := StandardMaterial3D.new()
		leaves.albedo_color = Color(0.12, rng.randf_range(0.30, 0.46), 0.16)
		leaves.roughness = 1.0
		crown.material_override = leaves
		tree.add_child(crown)

func _create_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, _height_at(0, 0) + 2.0, 0)
	add_child(player)

	var capsule := CollisionShape3D.new()
	var capsule_shape := CapsuleShape3D.new()
	capsule_shape.radius = 0.34
	capsule_shape.height = 1.8
	capsule.shape = capsule_shape
	capsule.position.y = 0.9
	player.add_child(capsule)

	camera = Camera3D.new()
	camera.position = Vector3(0, 1.62, 0)
	camera.current = true
	camera.fov = 78.0
	player.add_child(camera)

	# Simple visible lower body for first-person look-down view.
	var pants := StandardMaterial3D.new()
	pants.albedo_color = Color(0.12, 0.16, 0.22)
	var leg_mesh := CapsuleMesh.new()
	leg_mesh.radius = 0.16
	leg_mesh.height = 0.78
	for side in [-1.0, 1.0]:
		var leg := MeshInstance3D.new()
		leg.mesh = leg_mesh
		leg.position = Vector3(side * 0.19, 0.28, -0.02)
		leg.material_override = pants
		player.add_child(leg)

func _create_mobile_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)

	info_label = Label.new()
	info_label.text = "WILDBLOCKS  •  ПРОТОТИП"
	info_label.position = Vector2(22, 18)
	info_label.add_theme_font_size_override("font_size", 22)
	info_label.add_theme_color_override("font_color", Color(1, 1, 1))
	root.add_child(info_label)

	_add_hold_button(root, "▲", Vector2(92, -190), Vector2(74, 74), "forward")
	_add_hold_button(root, "▼", Vector2(92, -100), Vector2(74, 74), "back")
	_add_hold_button(root, "◀", Vector2(8, -145), Vector2(74, 74), "left")
	_add_hold_button(root, "▶", Vector2(176, -145), Vector2(74, 74), "right")
	_add_hold_button(root, "ПРЫЖОК", Vector2(-150, -112), Vector2(132, 72), "jump", true)

func _add_hold_button(root: Control, caption: String, offset: Vector2, size: Vector2, action: String, right_side := false) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = size
	button.size = size
	button.anchor_left = 0.0
	button.anchor_right = 0.0
	if right_side:
		button.anchor_left = 1.0
		button.anchor_right = 1.0
		button.anchor_top = 1.0
		button.anchor_bottom = 1.0
		button.position = offset
	else:
		button.position = Vector2(offset.x, 0)
		button.anchor_top = 1.0
		button.anchor_bottom = 1.0
		button.position = offset
	button.add_theme_font_size_override("font_size", 18)
	button.modulate = Color(1, 1, 1, 0.82)
	root.add_child(button)
	if action == "jump":
		button.button_down.connect(func(): jump_requested = true)
	elif action == "forward":
		button.button_down.connect(func(): move_forward = true)
		button.button_up.connect(func(): move_forward = false)
	elif action == "back":
		button.button_down.connect(func(): move_back = true)
		button.button_up.connect(func(): move_back = false)
	elif action == "left":
		button.button_down.connect(func(): move_left = true)
		button.button_up.connect(func(): move_left = false)
	elif action == "right":
		button.button_down.connect(func(): move_right = true)
		button.button_up.connect(func(): move_right = false)

func _is_control_area(pos: Vector2) -> bool:
	var size := get_viewport().get_visible_rect().size
	if pos.y > size.y - 245.0 and pos.x < 285.0:
		return true
	if pos.y > size.y - 185.0 and pos.x > size.x - 175.0:
		return true
	return false

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			if not _is_control_area(event.position):
				look_touch = event.index
				last_touch = event.position
		elif event.index == look_touch:
			look_touch = -1
	elif event is InputEventScreenDrag and event.index == look_touch:
		var drag_delta: Vector2 = event.position - last_touch
		last_touch = event.position
		yaw -= drag_delta.x * LOOK_SENSITIVITY
		pitch = clampf(pitch - drag_delta.y * LOOK_SENSITIVITY, -1.35, 1.35)
		player.rotation.y = yaw
		camera.rotation.x = pitch
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		yaw -= event.relative.x * LOOK_SENSITIVITY
		pitch = clampf(pitch - event.relative.y * LOOK_SENSITIVITY, -1.35, 1.35)
		player.rotation.y = yaw
		camera.rotation.x = pitch

func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	var input_dir := Vector2(
		float(move_right) - float(move_left),
		float(move_back) - float(move_forward)
	)
	var direction := (player.transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	player.velocity.x = direction.x * MOVE_SPEED
	player.velocity.z = direction.z * MOVE_SPEED
	if not player.is_on_floor():
		player.velocity.y -= 20.0 * delta
	elif jump_requested:
		player.velocity.y = 7.0
	jump_requested = false
	player.move_and_slide()
