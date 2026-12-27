extends Node3D

const CHUNK_SIZE := 8
const CELL_SIZE := 2.0
const VIEW_RADIUS := 2
const WORLD_CHUNKS := 6
const CHUNKS_PER_FRAME := 2
const TREES_PER_CHUNK := 4
const MOVE_SPEED := 5.2
const LOOK_SENSITIVITY := 0.004
const WORLD_CATALOG_PATH := "user://worlds.cfg"

var player: CharacterBody3D
var camera: Camera3D
var world_root: Node3D
var pitch := 0.0
var yaw := 0.0
var look_touch := -1
var last_touch := Vector2.ZERO
var move_forward := false
var move_back := false
var move_left := false
var move_right := false
var jump_requested := false
var hud_action_buttons: Dictionary = {}
var active_hud_touches: Dictionary = {}
var hud_tap_timers: Dictionary = {"forward": 0.0, "back": 0.0, "left": 0.0, "right": 0.0}
var hud_held_actions: Dictionary = {"forward": false, "back": false, "left": false, "right": false}
var world_seed: int = 0
var world_names: Array[String] = []
var world_seeds: Array[int] = []
var screen_root: Control
var game_layer: CanvasLayer
var game_ui: Control
var menu_layer: CanvasLayer
var paused := false
var current_world_name := ""

var chunks: Dictionary = {}
var pending_chunks: Array[Vector2i] = []
var last_player_chunk := Vector2i(9999, 9999)
var phase_x: float = 0.0
var phase_z: float = 0.0
var hill_x: float = 0.0
var hill_z: float = 0.0
var shared_ground_mat: StandardMaterial3D
var shared_trunk_mat: StandardMaterial3D
var shared_leaf_mat: StandardMaterial3D
var trunk_base_mesh: CylinderMesh
var crown_base_mesh: SphereMesh

func _ready() -> void:
	randomize()
	_load_world_catalog()
	_show_main_menu()

func _load_world_catalog() -> void:
	world_names.clear()
	world_seeds.clear()
	var cfg := ConfigFile.new()
	if cfg.load(WORLD_CATALOG_PATH) != OK:
		return
	var count := int(cfg.get_value("worlds", "count", 0))
	for i in range(count):
		var entry: Dictionary = cfg.get_value("worlds", str(i), {})
		if not entry.is_empty():
			world_names.append(str(entry.get("name", "Мир %d" % (i + 1))))
			world_seeds.append(int(entry.get("seed", i + 1)))

func _save_world_catalog() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("worlds", "count", world_names.size())
	for i in range(world_names.size()):
		cfg.set_value("worlds", str(i), {"name": world_names[i], "seed": world_seeds[i]})
	cfg.save(WORLD_CATALOG_PATH)

func _create_menu_layer() -> void:
	if is_instance_valid(menu_layer):
		menu_layer.queue_free()
	menu_layer = CanvasLayer.new()
	add_child(menu_layer)
	screen_root = Control.new()
	screen_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(screen_root)

func _show_main_menu() -> void:
	_create_menu_layer()
	var panel := _make_menu_panel(Vector2(650, 520))
	_add_title(panel, "WILDBLOCKS", "МИР, КОТОРЫЙ ТЫ СОЗДАЁШЬ САМ")
	_add_menu_button(panel, "СОЗДАТЬ", "Новый мир или продолжить игру", _show_worlds_screen)
	_add_menu_button(panel, "НАСТРОЙКИ", "Графика и управление", _show_settings_screen)
	_add_menu_button(panel, "ВЫХОД", "Закрыть игру", _exit_game)

func _show_worlds_screen() -> void:
	_create_menu_layer()
	var panel := _make_menu_panel(Vector2(780, 620))
	_add_title(panel, "ТВОИ МИРЫ", "Создай новый или выбери сохранённый")
	_add_menu_button(panel, "+ СОЗДАТЬ НОВЫЙ МИР", "Сгенерировать уникальную карту", _show_new_world_screen)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(680, 260)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	panel.add_child(scroll)
	if world_names.is_empty():
		var empty := Label.new()
		empty.text = "МИРОВ ПОКА НЕТ"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_font_size_override("font_size", 20)
		empty.add_theme_color_override("font_color", Color(0.72, 0.78, 0.72))
		list.add_child(empty)
	else:
		for i in range(world_names.size()):
			var idx := i
			var seed_text := "SEED  %d" % world_seeds[i]
			_add_world_entry(list, world_names[i], seed_text, func(): _start_world(world_names[idx], world_seeds[idx]))
	_add_menu_button(panel, "НАЗАД", "Вернуться в главное меню", _show_main_menu)

func _show_new_world_screen() -> void:
	_create_menu_layer()
	var panel := _make_menu_panel(Vector2(650, 480))
	_add_title(panel, "НОВЫЙ МИР", "Дай своему миру имя")
	var name_input := LineEdit.new()
	name_input.placeholder_text = "Название мира"
	name_input.text = "Новый мир %d" % (world_names.size() + 1)
	name_input.custom_minimum_size = Vector2(520, 58)
	name_input.add_theme_font_size_override("font_size", 22)
	name_input.add_theme_color_override("font_color", Color(0.96, 0.97, 0.92))
	var input_style := StyleBoxFlat.new()
	input_style.bg_color = Color(0.08, 0.12, 0.10, 0.96)
	input_style.border_color = Color(0.34, 0.48, 0.34)
	input_style.set_border_width_all(2)
	input_style.set_corner_radius_all(12)
	input_style.content_margin_left = 16
	name_input.add_theme_stylebox_override("normal", input_style)
	name_input.add_theme_stylebox_override("focus", input_style)
	panel.add_child(name_input)
	_add_menu_button(panel, "СОЗДАТЬ И ВОЙТИ", "Миру будет присвоен уникальный seed", func():
		var world_name := name_input.text.strip_edges()
		if world_name.is_empty():
			world_name = "Новый мир %d" % (world_names.size() + 1)
		var new_seed := randi()
		if new_seed == 0:
			new_seed = 1
		world_names.append(world_name)
		world_seeds.append(new_seed)
		_save_world_catalog()
		_start_world(world_name, new_seed)
	)
	_add_menu_button(panel, "НАЗАД К МИРАМ", "Не создавать мир", _show_worlds_screen)

func _show_settings_screen() -> void:
	_create_menu_layer()
	var panel := _make_menu_panel(Vector2(650, 500))
	_add_title(panel, "НАСТРОЙКИ", "Параметры игры")
	var note := Label.new()
	note.text = "Настройки графики и дальности прорисовки\nдобавим в следующих версиях."
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 19)
	note.add_theme_color_override("font_color", Color(0.78, 0.83, 0.77))
	panel.add_child(note)
	_add_menu_button(panel, "НАЗАД", "Вернуться в главное меню", _show_main_menu)

func _make_menu_panel(panel_size: Vector2) -> VBoxContainer:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.025, 0.045, 0.035, 0.72)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen_root.add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen_root.add_child(center)
	var outer := PanelContainer.new()
	outer.custom_minimum_size = panel_size
	center.add_child(outer)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.085, 0.065, 0.97)
	style.border_color = Color(0.31, 0.43, 0.29, 1)
	style.set_border_width_all(2)
	style.set_corner_radius_all(22)
	style.content_margin_left = 34
	style.content_margin_right = 34
	style.content_margin_top = 28
	style.content_margin_bottom = 28
	outer.add_theme_stylebox_override("panel", style)
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation", 16)
	outer.add_child(panel)
	return panel

func _add_title(parent: VBoxContainer, title: String, subtitle: String) -> void:
	var heading := Label.new()
	heading.text = title
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 38)
	heading.add_theme_color_override("font_color", Color(0.88, 0.91, 0.72))
	parent.add_child(heading)
	var sub := Label.new()
	sub.text = subtitle
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", Color(0.67, 0.75, 0.66))
	parent.add_child(sub)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 8
	parent.add_child(spacer)

func _add_menu_button(parent: VBoxContainer, caption: String, hint: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption + "     ›"
	button.custom_minimum_size = Vector2(0, 68)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", Color(0.94, 0.96, 0.89))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.13, 0.20, 0.14, 1)
	normal.border_color = Color(0.34, 0.48, 0.32, 1)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(12)
	normal.content_margin_left = 20
	var hover := normal.duplicate()
	hover.bg_color = Color(0.20, 0.30, 0.19, 1)
	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.08, 0.14, 0.10, 1)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.pressed.connect(action)
	parent.add_child(button)
	var help := Label.new()
	help.text = hint
	help.add_theme_font_size_override("font_size", 13)
	help.add_theme_color_override("font_color", Color(0.65, 0.72, 0.64))
	parent.add_child(help)

func _add_world_entry(parent: VBoxContainer, world_name: String, seed_text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = world_name + "     •     " + seed_text + "     ›"
	button.custom_minimum_size = Vector2(0, 58)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", 18)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.18, 0.13, 1)
	style.border_color = Color(0.28, 0.40, 0.27, 1)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 14
	button.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate()
	hover.bg_color = Color(0.20, 0.29, 0.19, 1)
	button.add_theme_stylebox_override("hover", hover)
	button.pressed.connect(action)
	parent.add_child(button)

func _exit_game() -> void:
	get_tree().quit()

func _start_world(world_name: String, seed_value: int) -> void:
	current_world_name = world_name
	world_seed = seed_value
	paused = false
	if is_instance_valid(menu_layer):
		menu_layer.queue_free()
	menu_layer = null
	_reset_world()
	_prepare_height_params()
	_setup_shared_resources()
	_setup_environment()
	# Сначала земля, потом игрок — иначе проваливается сквозь мир
	_create_player()
	_force_update_chunks()
	_snap_player_to_ground()
	_create_game_ui()

func _reset_world() -> void:
	if is_instance_valid(world_root):
		world_root.queue_free()
	world_root = Node3D.new()
	world_root.name = "GeneratedWorld"
	add_child(world_root)
	player = null
	camera = null
	yaw = 0.0
	pitch = 0.0
	move_forward = false
	move_back = false
	move_left = false
	move_right = false
	chunks.clear()
	pending_chunks.clear()
	last_player_chunk = Vector2i(9999, 9999)

func _prepare_height_params() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	phase_x = rng.randf_range(-100.0, 100.0)
	phase_z = rng.randf_range(-100.0, 100.0)
	hill_x = rng.randf_range(-22.0, 22.0)
	hill_z = rng.randf_range(-22.0, 22.0)

func _setup_shared_resources() -> void:
	shared_ground_mat = StandardMaterial3D.new()
	shared_ground_mat.vertex_color_use_as_albedo = true
	shared_ground_mat.roughness = 1.0
	shared_trunk_mat = StandardMaterial3D.new()
	shared_trunk_mat.albedo_color = Color(0.28, 0.17, 0.10)
	shared_leaf_mat = StandardMaterial3D.new()
	shared_leaf_mat.albedo_color = Color(0.12, 0.38, 0.16)
	shared_leaf_mat.roughness = 1.0
	trunk_base_mesh = CylinderMesh.new()
	trunk_base_mesh.top_radius = 0.18
	trunk_base_mesh.bottom_radius = 0.28
	trunk_base_mesh.height = 1.0
	crown_base_mesh = SphereMesh.new()
	crown_base_mesh.radius = 1.2
	crown_base_mesh.height = 2.2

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
	world_root.add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_energy = 1.15
	sun.shadow_enabled = false
	world_root.add_child(sun)

func _height_at(x: float, z: float) -> float:
	var broad := sin((x + phase_x) * 0.075) * 2.4 + cos((z + phase_z) * 0.062) * 2.0
	var detail := sin((x + z + phase_x) * 0.16) * 0.55 + cos((x - z + phase_z) * 0.12) * 0.45
	var hill := maxf(0.0, 1.0 - Vector2(x - hill_x, z - hill_z).length() / 19.0) * 4.0
	var ridge := sin((x * 0.035 + z * 0.021) + float(world_seed % 997) * 0.01) * 1.8
	return broad + detail + hill + ridge

func _add_ground_vertex(st: SurfaceTool, p: Vector3) -> void:
	var shade := clampf(0.52 + p.y * 0.018, 0.34, 0.76)
	var green := Color(0.18, shade, 0.20)
	if p.y > 4.5:
		green = Color(0.38, 0.43, 0.36)
	st.set_color(green)
	st.add_vertex(p)

func _world_to_chunk(pos: Vector3) -> Vector2i:
	var cs := CHUNK_SIZE * CELL_SIZE
	return Vector2i(int(floor(pos.x / cs)), int(floor(pos.z / cs)))

func _chunk_in_bounds(key: Vector2i) -> bool:
	var half := WORLD_CHUNKS / 2
	return key.x >= -half and key.x < half and key.y >= -half and key.y < half

func _create_chunk(cx: int, cz: int) -> Node3D:
	var chunk := Node3D.new()
	chunk.name = "Chunk_%d_%d" % [cx, cz]
	var origin_x := float(cx * CHUNK_SIZE) * CELL_SIZE
	var origin_z := float(cz * CHUNK_SIZE) * CELL_SIZE
	chunk.position = Vector3(origin_x, 0.0, origin_z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in range(CHUNK_SIZE):
		for x in range(CHUNK_SIZE):
			var wx0 := origin_x + float(x) * CELL_SIZE
			var wz0 := origin_z + float(z) * CELL_SIZE
			var x0 := float(x) * CELL_SIZE
			var z0 := float(z) * CELL_SIZE
			var x1 := x0 + CELL_SIZE
			var z1 := z0 + CELL_SIZE
			var p00 := Vector3(x0, _height_at(wx0, wz0), z0)
			var p10 := Vector3(x1, _height_at(wx0 + CELL_SIZE, wz0), z0)
			var p01 := Vector3(x0, _height_at(wx0, wz0 + CELL_SIZE), z1)
			var p11 := Vector3(x1, _height_at(wx0 + CELL_SIZE, wz0 + CELL_SIZE), z1)
			_add_ground_vertex(st, p00)
			_add_ground_vertex(st, p01)
			_add_ground_vertex(st, p10)
			_add_ground_vertex(st, p10)
			_add_ground_vertex(st, p01)
			_add_ground_vertex(st, p11)
	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = shared_ground_mat
	chunk.add_child(mi)
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape: Shape3D = mesh.create_trimesh_shape()
	if shape == null:
		var concave := ConcavePolygonShape3D.new()
		concave.set_faces(mesh.get_faces())
		shape = concave
	col.shape = shape
	body.add_child(col)
	chunk.add_child(body)
	_add_trees_to_chunk(chunk, cx, cz, origin_x, origin_z)
	return chunk

func _add_trees_to_chunk(chunk: Node3D, cx: int, cz: int, origin_x: float, origin_z: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed ^ (cx * 73856093) ^ (cz * 19349663)
	var count := TREES_PER_CHUNK
	if count <= 0:
		return
	var trunk_mm := MultiMesh.new()
	trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
	trunk_mm.mesh = trunk_base_mesh
	trunk_mm.instance_count = count
	var crown_mm := MultiMesh.new()
	crown_mm.transform_format = MultiMesh.TRANSFORM_3D
	crown_mm.mesh = crown_base_mesh
	crown_mm.instance_count = count
	for i in range(count):
		var lx := rng.randf_range(0.5, CHUNK_SIZE * CELL_SIZE - 0.5)
		var lz := rng.randf_range(0.5, CHUNK_SIZE * CELL_SIZE - 0.5)
		var wx := origin_x + lx
		var wz := origin_z + lz
		var h := _height_at(wx, wz)
		var th := rng.randf_range(2.2, 3.2)
		var cr := rng.randf_range(0.9, 1.4)
		var trunk_t := Transform3D()
		trunk_t = trunk_t.scaled(Vector3(1.0, th, 1.0))
		trunk_t.origin = Vector3(lx, h + th * 0.5, lz)
		trunk_mm.set_instance_transform(i, trunk_t)
		var crown_t := Transform3D()
		crown_t = crown_t.scaled(Vector3(cr, cr, cr))
		crown_t.origin = Vector3(lx, h + th + 0.5, lz)
		crown_mm.set_instance_transform(i, crown_t)
	var trunk_inst := MultiMeshInstance3D.new()
	trunk_inst.multimesh = trunk_mm
	trunk_inst.material_override = shared_trunk_mat
	chunk.add_child(trunk_inst)
	var crown_inst := MultiMeshInstance3D.new()
	crown_inst.multimesh = crown_mm
	crown_inst.material_override = shared_leaf_mat
	chunk.add_child(crown_inst)

func _queue_chunk(key: Vector2i) -> void:
	if chunks.has(key):
		return
	if key in pending_chunks:
		return
	if not _chunk_in_bounds(key):
		return
	pending_chunks.append(key)

func _force_update_chunks() -> void:
	if not is_instance_valid(player):
		return
	var pc := _world_to_chunk(player.global_position)
	last_player_chunk = pc
	for dz in range(-VIEW_RADIUS, VIEW_RADIUS + 1):
		for dx in range(-VIEW_RADIUS, VIEW_RADIUS + 1):
			var key := Vector2i(pc.x + dx, pc.y + dz)
			if chunks.has(key) or not _chunk_in_bounds(key):
				continue
			var chunk := _create_chunk(key.x, key.y)
			world_root.add_child(chunk)
			chunks[key] = chunk

func _snap_player_to_ground() -> void:
	if not is_instance_valid(player):
		return
	var p := player.global_position
	var ground_y := _height_at(p.x, p.z)
	player.global_position = Vector3(p.x, ground_y + 2.0, p.z)
	player.velocity = Vector3.ZERO

func _update_chunks() -> void:
	if not is_instance_valid(player):
		return
	var pc := _world_to_chunk(player.global_position)
	if pc == last_player_chunk and pending_chunks.is_empty():
		return
	last_player_chunk = pc
	var needed: Dictionary = {}
	for dz in range(-VIEW_RADIUS, VIEW_RADIUS + 1):
		for dx in range(-VIEW_RADIUS, VIEW_RADIUS + 1):
			var key := Vector2i(pc.x + dx, pc.y + dz)
			if not _chunk_in_bounds(key):
				continue
			needed[key] = true
			if not chunks.has(key):
				_queue_chunk(key)
	var to_remove: Array[Vector2i] = []
	for key in chunks.keys():
		if not needed.has(key):
			to_remove.append(key)
	for key in to_remove:
		(chunks[key] as Node).queue_free()
		chunks.erase(key)
	var still_pending: Array[Vector2i] = []
	for key in pending_chunks:
		if needed.has(key) and not chunks.has(key):
			still_pending.append(key)
	pending_chunks = still_pending

func _process_chunk_queue() -> void:
	var n := 0
	while pending_chunks.size() > 0 and n < CHUNKS_PER_FRAME:
		var key: Vector2i = pending_chunks.pop_front()
		if chunks.has(key):
			continue
		if not _chunk_in_bounds(key):
			continue
		var chunk := _create_chunk(key.x, key.y)
		world_root.add_child(chunk)
		chunks[key] = chunk
		n += 1

func _create_player() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed ^ 0x5F3759DF
	var spawn_x := rng.randf_range(-8.0, 8.0)
	var spawn_z := rng.randf_range(-8.0, 8.0)
	player = CharacterBody3D.new()
	player.floor_stop_on_slope = true
	player.floor_max_angle = deg_to_rad(50.0)
	player.floor_snap_length = 0.3
	player.position = Vector3(spawn_x, _height_at(spawn_x, spawn_z) + 5.0, spawn_z)
	player.velocity = Vector3.ZERO
	world_root.add_child(player)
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

func _create_game_ui() -> void:
	hud_action_buttons.clear()
	active_hud_touches.clear()
	game_layer = CanvasLayer.new()
	add_child(game_layer)
	game_ui = Control.new()
	game_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	game_layer.add_child(game_ui)
	var world_label := Label.new()
	world_label.text = current_world_name
	world_label.position = Vector2(22, 16)
	world_label.add_theme_font_size_override("font_size", 22)
	world_label.add_theme_color_override("font_color", Color(1, 1, 1))
	game_ui.add_child(world_label)
	var pause_button := _make_hud_button("Ⅱ", Vector2(-82, 18), Vector2(64, 58), true)
	pause_button.pressed.connect(_show_pause_menu)
	_add_hold_button(game_ui, "▲", Vector2(96, -190), Vector2(70, 70), "forward")
	_add_hold_button(game_ui, "▼", Vector2(96, -42), Vector2(70, 70), "back")
	_add_hold_button(game_ui, "◀", Vector2(18, -116), Vector2(70, 70), "left")
	_add_hold_button(game_ui, "▶", Vector2(174, -116), Vector2(70, 70), "right")
	_add_hold_button(game_ui, "ПРЫЖОК", Vector2(-158, -84), Vector2(136, 68), "jump", true)

func _make_hud_button(caption: String, offset: Vector2, size: Vector2, right_side := false, bottom_anchor := false) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = size
	button.size = size
	button.add_theme_font_size_override("font_size", 22)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.10, 0.08, 0.78)
	style.border_color = Color(0.55, 0.67, 0.49, 0.85)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("hover", style)
	if right_side:
		button.anchor_left = 1.0
		button.anchor_right = 1.0
	if bottom_anchor:
		button.anchor_top = 1.0
		button.anchor_bottom = 1.0
	button.position = offset
	game_ui.add_child(button)
	return button

func _add_hold_button(root: Control, caption: String, offset: Vector2, size: Vector2, action: String, right_side := false) -> void:
	var button := _make_hud_button(caption, offset, size, right_side, true)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.focus_mode = Control.FOCUS_NONE
	button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	button.button_down.connect(func(): _set_hud_action(action, true))
	button.button_up.connect(func(): _set_hud_action(action, false))
	button.pressed.connect(func(): _pulse_hud_action(action))
	button.gui_input.connect(func(event: InputEvent):
		if event is InputEventScreenTouch:
			if event.pressed:
				_set_hud_action(action, true)
			else:
				_set_hud_action(action, false)
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_set_hud_action(action, event.pressed)
	)

func _set_hud_action(action: String, active: bool) -> void:
	if hud_held_actions.has(action):
		hud_held_actions[action] = active
		_update_hud_movement_states()
	elif action == "jump" and active:
		jump_requested = true

func _pulse_hud_action(action: String) -> void:
	if hud_tap_timers.has(action):
		hud_tap_timers[action] = 0.28
		_update_hud_movement_states()

func _update_hud_movement_states() -> void:
	move_forward = bool(hud_held_actions["forward"]) or float(hud_tap_timers["forward"]) > 0.0
	move_back = bool(hud_held_actions["back"]) or float(hud_tap_timers["back"]) > 0.0
	move_left = bool(hud_held_actions["left"]) or float(hud_tap_timers["left"]) > 0.0
	move_right = bool(hud_held_actions["right"]) or float(hud_tap_timers["right"]) > 0.0

func _show_pause_menu() -> void:
	if paused:
		return
	paused = true
	get_tree().paused = true
	var overlay := ColorRect.new()
	overlay.name = "PauseOverlay"
	overlay.color = Color(0.01, 0.025, 0.018, 0.72)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	game_ui.add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.add_child(center)
	var panel := VBoxContainer.new()
	panel.custom_minimum_size = Vector2(420, 300)
	panel.add_theme_constant_override("separation", 14)
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	center.add_child(panel)
	var title := Label.new()
	title.text = "ПАУЗА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.9, 0.93, 0.75))
	panel.add_child(title)
	var resume := _make_pause_button("ПРОДОЛЖИТЬ")
	resume.pressed.connect(func():
		overlay.queue_free()
		paused = false
		get_tree().paused = false
	)
	panel.add_child(resume)
	var exit := _make_pause_button("В МЕНЮ МИРОВ")
	exit.pressed.connect(func():
		get_tree().paused = false
		paused = false
		if is_instance_valid(game_layer):
			game_layer.queue_free()
		_show_worlds_screen()
	)
	panel.add_child(exit)

func _make_pause_button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(0, 62)
	button.add_theme_font_size_override("font_size", 20)
	button.process_mode = Node.PROCESS_MODE_ALWAYS
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.13, 0.20, 0.14, 1)
	style.set_corner_radius_all(10)
	button.add_theme_stylebox_override("normal", style)
	return button

func _is_control_area(pos: Vector2) -> bool:
	var size := get_viewport().get_visible_rect().size
	if pos.y > size.y - 245.0 and pos.x < 285.0:
		return true
	if pos.y > size.y - 160.0 and pos.x > size.x - 180.0:
		return true
	if pos.y < 100.0 and pos.x > size.x - 120.0:
		return true
	return false

func _input(event: InputEvent) -> void:
	if not is_instance_valid(player) or paused:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			if not _is_control_area(event.position):
				look_touch = event.index
				last_touch = event.position
		else:
			if event.index == look_touch:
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
	if not is_instance_valid(player) or paused:
		return
	for action in hud_tap_timers.keys():
		hud_tap_timers[action] = maxf(0.0, float(hud_tap_timers[action]) - delta)
	_update_hud_movement_states()
	var key_forward := Input.is_action_pressed("ui_up") or Input.is_key_pressed(KEY_W)
	var key_back := Input.is_action_pressed("ui_down") or Input.is_key_pressed(KEY_S)
	var key_left := Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A)
	var key_right := Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D)
	if Input.is_key_pressed(KEY_SPACE):
		jump_requested = true
	var input_dir := Vector2(
		float(move_right or key_right) - float(move_left or key_left),
		float(move_back or key_back) - float(move_forward or key_forward)
	)
	var direction := Vector3.ZERO
	if input_dir.length_squared() > 0.0:
		direction = (player.transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	player.velocity.x = direction.x * MOVE_SPEED
	player.velocity.z = direction.z * MOVE_SPEED
	# Защита от проваливания в пустоту
	if player.global_position.y < -30.0:
		_snap_player_to_ground()
		_force_update_chunks()
	if not player.is_on_floor():
		player.velocity.y -= 20.0 * delta
	elif jump_requested:
		player.velocity.y = 7.0
	jump_requested = false
	player.move_and_slide()
	if player.global_position.y < _height_at(player.global_position.x, player.global_position.z) - 0.5:
		_snap_player_to_ground()
	_update_chunks()
	_process_chunk_queue()
