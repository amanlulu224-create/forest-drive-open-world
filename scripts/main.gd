extends Node3D

const CAR_NAMES := ["Yellow Lamborghini Aventador SVJ", "Black Rolls-Royce Phantom VIII", "Dark Grey Mahindra Scorpio N"]
const CAR_COLORS := [Color(1.0, 0.72, 0.03), Color(0.035, 0.04, 0.045), Color(0.20, 0.22, 0.23)]
const TOP_SPEEDS := [245.0, 190.0, 175.0]

var car_index := 0
var speed := 0.0
var steering := 0.0
var steer_left_pressed := false
var steer_right_pressed := false
var garage_panel: Panel
var horn_player: AudioStreamPlayer3D
var throttle := false
var braking := false
var handbrake := false
var camera_mode := 0
var night_mode := false
var fog_mode := true
var car_body: MeshInstance3D
var camera: Camera3D
var speed_label: Label
var gear_label: Label
var car_label: Label
var sun: DirectionalLight3D

func _ready() -> void:
    _make_world()
    _make_car()
    _make_camera()
    _make_hud()
    _make_horn_audio()
    _make_garage()
    _select_car(0)

func _process(delta: float) -> void:
    var accel := 0.0
    if throttle or Input.is_action_pressed("ui_up"):
        accel += 1.0
    if braking or Input.is_action_pressed("ui_down"):
        accel -= 1.5
    speed = clampf(speed + accel * 34.0 * delta, -18.0, TOP_SPEEDS[car_index])
    if not throttle and not braking:
        speed = move_toward(speed, 0.0, 5.5 * delta)
    var steer_input := float(steer_right_pressed) - float(steer_left_pressed) + steering
    if Input.is_action_pressed("ui_left"):
        steer_input -= 1.0
    if Input.is_action_pressed("ui_right"):
        steer_input += 1.0
    var steer_factor := clampf(absf(speed) / 45.0, 0.18, 1.0)
    car_body.rotate_y(-steer_input * steer_factor * delta * 1.45)
    car_body.position += -car_body.global_basis.z * speed * delta * 0.22
    if handbrake:
        speed = move_toward(speed, 0.0, 24.0 * delta)
    if camera_mode == 0:
        camera.global_position = car_body.global_position + car_body.global_basis * Vector3(0, 4.5, 10.0)
        camera.look_at(car_body.global_position + Vector3(0, 1.2, 0))
    else:
        camera.global_position = car_body.global_position + car_body.global_basis * Vector3(0, 1.35, -0.15)
        camera.rotation = car_body.rotation
    speed_label.text = "SPEED  %03d km/h" % int(absf(speed))
    gear_label.text = "GEAR  " + ("R" if speed < -0.5 else ("1" if speed < 1.0 else str(clampi(int(absf(speed) / 35.0) + 1, 1, 8))))
    car_label.text = CAR_NAMES[car_index]

func _make_world() -> void:
    var world_env := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    env.sky = Sky.new()
    env.sky.sky_material = ProceduralSkyMaterial.new()
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_energy = 0.65
    env.fog_enabled = true
    env.fog_light_color = Color(0.66, 0.76, 0.70)
    env.fog_density = 0.006
    world_env.environment = env
    add_child(world_env)
    sun = DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -28, 0)
    sun.light_energy = 1.15
    add_child(sun)
    var ground := MeshInstance3D.new()
    var plane := PlaneMesh.new()
    plane.size = Vector2(1200, 1200)
    ground.mesh = plane
    var gm := StandardMaterial3D.new()
    gm.albedo_color = Color(0.12, 0.23, 0.12)
    ground.material_override = gm
    ground.position.y = -0.15
    add_child(ground)
    _make_road()
    for i in range(520):
        var x := randf_range(-260, 260)
        var z := randf_range(-260, 260)
        if absf(x) < 7.0:
            continue
        _make_tree(Vector3(x, 0, z), randf_range(0.75, 1.5))

func _make_tree(pos: Vector3, scale_factor: float) -> void:
    var trunk := MeshInstance3D.new()
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.22 * scale_factor
    trunk_mesh.bottom_radius = 0.34 * scale_factor
    trunk_mesh.height = 3.0 * scale_factor
    trunk.mesh = trunk_mesh
    var bark := StandardMaterial3D.new()
    bark.albedo_color = Color(0.22, 0.12, 0.065)
    trunk.material_override = bark
    trunk.position = pos + Vector3(0, 1.5 * scale_factor, 0)
    add_child(trunk)
    var crown := MeshInstance3D.new()
    var crown_mesh := SphereMesh.new()
    crown_mesh.radius = 1.65 * scale_factor
    crown_mesh.height = 3.5 * scale_factor
    crown.mesh = crown_mesh
    var leaves := StandardMaterial3D.new()
    leaves.albedo_color = [Color(0.06, 0.20, 0.09), Color(0.08, 0.27, 0.12), Color(0.12, 0.30, 0.14)].pick_random()
    crown.material_override = leaves
    crown.position = pos + Vector3(0, 3.7 * scale_factor, 0)
    add_child(crown)

func _make_road() -> void:
    for segment in range(18):
        var road := MeshInstance3D.new()
        var mesh := BoxMesh.new()
        mesh.size = Vector3(9, 0.12, 32)
        road.mesh = mesh
        var mat := StandardMaterial3D.new()
        mat.albedo_color = Color(0.22, 0.20, 0.16)
        road.material_override = mat
        road.position = Vector3(sin(float(segment) * 0.38) * 20.0, 0.02, -segment * 28.0)
        road.rotation.y = sin(float(segment) * 0.38) * 0.28
        add_child(road)

func _make_car() -> void:
    car_body = MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = Vector3(2.05, 0.85, 4.4)
    car_body.mesh = mesh
    add_child(car_body)
    car_body.position = Vector3(0, 0.75, 5)
    for x in [-0.82, 0.82]:
        for z in [-1.35, 1.35]:
            var wheel := MeshInstance3D.new()
            var wm := CylinderMesh.new()
            wm.top_radius = 0.38
            wm.bottom_radius = 0.38
            wm.height = 0.24
            wheel.mesh = wm
            wheel.rotation.z = PI / 2
            var rubber := StandardMaterial3D.new()
            rubber.albedo_color = Color(0.025, 0.025, 0.025)
            wheel.material_override = rubber
            wheel.position = Vector3(x, -0.28, z)
            car_body.add_child(wheel)

func _make_camera() -> void:
    camera = Camera3D.new()
    camera.current = true
    camera.fov = 75
    add_child(camera)

func _make_hud() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)
    var panel := ColorRect.new()
    panel.color = Color(0.015, 0.025, 0.02, 0.78)
    panel.position = Vector2(18, 18)
    panel.size = Vector2(270, 106)
    layer.add_child(panel)
    speed_label = _label(layer, "SPEED  000 km/h", Vector2(32, 28), 22)
    gear_label = _label(layer, "GEAR  1", Vector2(32, 62), 16)
    car_label = _label(layer, CAR_NAMES[0], Vector2(32, 92), 12)
    _button(layer, "ACCEL", Vector2(1090, 565), Vector2(150, 95), func(): throttle = true, func(): throttle = false)
    _button(layer, "BRAKE", Vector2(920, 565), Vector2(145, 95), func(): braking = true, func(): braking = false)
    _button(layer, "HANDBRAKE", Vector2(760, 620), Vector2(145, 55), func(): handbrake = true, func(): handbrake = false)
    _button(layer, "STEER LEFT", Vector2(35, 565), Vector2(150, 95), func(): steer_left_pressed = true, func(): steer_left_pressed = false)
    _button(layer, "STEER RIGHT", Vector2(195, 565), Vector2(150, 95), func(): steer_right_pressed = true, func(): steer_right_pressed = false)
    _button(layer, "CAMERA", Vector2(1070, 28), Vector2(150, 48), _toggle_camera)
    _button(layer, "GARAGE", Vector2(900, 28), Vector2(120, 48), _toggle_garage)
    _button(layer, "HORN", Vector2(770, 565), Vector2(135, 95), _play_horn)
    _button(layer, "DAY / NIGHT", Vector2(730, 28), Vector2(150, 48), _toggle_day)
    _button(layer, "FOG", Vector2(560, 28), Vector2(150, 48), _toggle_fog)

func _label(parent: Node, value: String, pos: Vector2, font_size: int) -> Label:
    var label := Label.new()
    label.text = value
    label.position = pos
    label.add_theme_font_size_override("font_size", font_size)
    label.add_theme_color_override("font_color", Color(0.78, 1.0, 0.86))
    parent.add_child(label)
    return label

func _button(parent: Node, value: String, pos: Vector2, size: Vector2, down: Callable, up: Callable = Callable()) -> void:
    var button := Button.new()
    button.text = value
    button.position = pos
    button.size = size
    button.button_down.connect(down)
    if up.is_valid():
        button.button_up.connect(up)
    button.add_theme_color_override("font_color", Color.WHITE)
    button.add_theme_color_override("font_hover_color", Color(0.2, 1.0, 0.6))
    parent.add_child(button)

func _make_horn_audio() -> void:
    var sample_rate := 22050
    var sample_count := int(sample_rate * 0.42)
    var bytes := PackedByteArray()
    bytes.resize(sample_count * 2)
    for i in range(sample_count):
        var t := float(i) / float(sample_rate)
        var envelope := minf(t * 35.0, 1.0) * (1.0 - t / 0.42)
        var wave := sin(TAU * 440.0 * t) * 0.65 + sin(TAU * 554.37 * t) * 0.35
        bytes.encode_s16(i * 2, int(clampf(wave * envelope, -1.0, 1.0) * 18000.0))
    var horn_stream := AudioStreamWAV.new()
    horn_stream.format = AudioStreamWAV.FORMAT_16_BITS
    horn_stream.mix_rate = sample_rate
    horn_stream.stereo = false
    horn_stream.data = bytes
    horn_player = AudioStreamPlayer3D.new()
    horn_player.stream = horn_stream
    horn_player.volume_db = 3.0
    add_child(horn_player)
    horn_player.position = Vector3(0, 0.8, 5)

func _play_horn() -> void:
    if horn_player:
        horn_player.play()

func _make_garage() -> void:
    var layer := get_node_or_null("CanvasLayer") as CanvasLayer
    if layer == null:
        return
    garage_panel = Panel.new()
    garage_panel.position = Vector2(360, 190)
    garage_panel.size = Vector2(560, 330)
    garage_panel.visible = false
    layer.add_child(garage_panel)
    var heading := Label.new()
    heading.text = "FOREST DRIVE  |  GARAGE"
    heading.position = Vector2(24, 18)
    heading.add_theme_font_size_override("font_size", 25)
    garage_panel.add_child(heading)
    var names := ["LAMBORGHINI AVENTADOR SVJ", "ROLLS-ROYCE PHANTOM VIII", "MAHINDRA SCORPIO N"]
    for i in range(names.size()):
        var choice := Button.new()
        choice.text = names[i]
        choice.position = Vector2(28, 78 + i * 66)
        choice.size = Vector2(500, 52)
        choice.pressed.connect(_garage_select.bind(i))
        garage_panel.add_child(choice)
    var close_button := Button.new()
    close_button.text = "CLOSE GARAGE"
    close_button.position = Vector2(185, 278)
    close_button.size = Vector2(190, 38)
    close_button.pressed.connect(_toggle_garage)
    garage_panel.add_child(close_button)

func _toggle_garage() -> void:
    if garage_panel:
        garage_panel.visible = not garage_panel.visible
        throttle = false
        braking = false
        handbrake = false
        steer_left_pressed = false
        steer_right_pressed = false

func _garage_select(index: int) -> void:
    _select_car(index)
    if garage_panel:
        garage_panel.visible = false

func _toggle_camera() -> void:
    camera_mode = 1 - camera_mode

func _next_car() -> void:
    _select_car((car_index + 1) % CAR_NAMES.size())

func _select_car(index: int) -> void:
    car_index = index
    var mat := StandardMaterial3D.new()
    mat.albedo_color = CAR_COLORS[car_index]
    car_body.material_override = mat

func _toggle_day() -> void:
    night_mode = not night_mode
    sun.light_energy = 0.12 if night_mode else 1.15
    sun.light_color = Color(0.30, 0.38, 0.65) if night_mode else Color.WHITE

func _toggle_fog() -> void:
    fog_mode = not fog_mode
    var env_node := get_node_or_null("WorldEnvironment") as WorldEnvironment
    if env_node:
        env_node.environment.fog_enabled = fog_mode
