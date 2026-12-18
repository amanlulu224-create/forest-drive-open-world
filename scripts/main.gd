extends Node3D

class SteeringWheelDisplay extends Control:
    var wheel_angle := 0.0
    func _draw() -> void:
        var center := size * 0.5
        var radius := minf(size.x, size.y) * 0.39
        draw_circle(center, radius + 12.0, Color(0.01, 0.025, 0.02, 0.55))
        draw_arc(center, radius, 0.0, TAU, 72, Color(0.16, 0.82, 0.48, 0.98), 13.0, true)
        draw_arc(center, radius - 9.0, 0.0, TAU, 72, Color(0.035, 0.10, 0.075, 1.0), 3.0, true)
        var spoke_color := Color(0.70, 0.88, 0.77, 0.95)
        for a in [-PI * 0.5, PI * 0.18, PI * 0.82]:
            var p := Vector2(cos(a + wheel_angle), sin(a + wheel_angle)) * radius * 0.78
            draw_line(center, center + p, spoke_color, 8.0, true)
        draw_circle(center, radius * 0.22, Color(0.045, 0.10, 0.075, 1.0))
        draw_arc(center, radius * 0.22, 0.0, TAU, 48, Color(0.25, 0.90, 0.57), 3.0, true)

const CAR_NAMES := ["Yellow Lamborghini Aventador SVJ", "Black Rolls-Royce Phantom VIII", "Dark Grey Mahindra Scorpio N"]
const CAR_COLORS := [Color(1.0, 0.72, 0.03), Color(0.035, 0.04, 0.045), Color(0.20, 0.22, 0.23)]
const TOP_SPEEDS := [245.0, 190.0, 175.0]

var car_index := 0
var speed := 0.0
var steering := 0.0
var steer_left_pressed := false
var steer_right_pressed := false
var steering_touch_id := -1
var steering_wheel_ui: SteeringWheelDisplay
var current_gear := 1
var garage_panel: Panel
var horn_player: AudioStreamPlayer3D
var throttle := false
var braking := false
var handbrake := false
var camera_mode := 0
var night_mode := false
var fog_mode := true
var car_body: CharacterBody3D
var car_paint: MeshInstance3D
var car_visual: Node3D
var model_details: Node3D
var chunk_nodes: Dictionary = {}
const CHUNK_SIZE := 90.0
const CHUNK_RADIUS := 1
var camera: Camera3D
var speed_label: Label
var gear_label: Label
var car_label: Label
var sun: DirectionalLight3D
var engine_player: AudioStreamPlayer3D
var hud_layer: CanvasLayer
var menu_layer: CanvasLayer
var game_started := false
var active_touches: Dictionary = {}
var steering_wheel_rect := Rect2(28, 492, 190, 190)
var touch_control_rects := {
    "brake": Rect2(890, 565, 145, 95),
    "accelerator": Rect2(1080, 565, 150, 95),
    "handbrake": Rect2(890, 665, 145, 45),
    "horn": Rect2(740, 565, 125, 95)
}

func _ready() -> void:
    _make_world()
    _make_car()
    _make_camera()
    _make_hud()
    _make_horn_audio()
    _make_engine_audio()
    _make_garage()
    _select_car(0)
    _make_main_menu()
    hud_layer.visible = false
    if "--ci-smoke-test" in OS.get_cmdline_user_args():
        _start_game()

func _physics_process(delta: float) -> void:
    if not game_started:
        return
    if garage_panel and garage_panel.visible:
        return
    var accel := 0.0
    if throttle or Input.is_action_pressed("ui_up"):
        if current_gear == -1:
            accel -= 0.72
        elif current_gear >= 1:
            accel += 1.0
    if braking or Input.is_action_pressed("ui_down"):
        accel += -signf(speed) * 1.65
    var gear_limit: float = float(TOP_SPEEDS[car_index]) if current_gear == 6 else float(TOP_SPEEDS[car_index]) * (0.18 + float(maxi(current_gear, 1)) * 0.137)
    if current_gear == -1:
        speed = clampf(speed + accel * 25.0 * delta, -22.0, 0.0)
    elif current_gear == 0:
        speed = move_toward(speed, 0.0, 9.0 * delta)
    else:
        speed = clampf(speed + accel * 34.0 * delta, 0.0, gear_limit)
    if not throttle and not braking:
        speed = move_toward(speed, 0.0, 5.5 * delta)
    var steer_input := steering
    if Input.is_action_pressed("ui_left"):
        steer_input -= 1.0
    if Input.is_action_pressed("ui_right"):
        steer_input += 1.0
    steer_input = clampf(steer_input, -1.0, 1.0)
    steering = move_toward(steering, 0.0, delta * 1.8) if steering_touch_id == -1 else steering
    if steering_wheel_ui:
        steering_wheel_ui.wheel_angle = -steering * 1.18
        steering_wheel_ui.queue_redraw()
    var steer_factor := clampf(absf(speed) / 45.0, 0.18, 1.0)
    car_body.rotate_y(-steer_input * steer_factor * delta * 1.25)
    car_body.velocity.x = (-car_body.global_basis.z * speed * 0.22).x
    car_body.velocity.z = (-car_body.global_basis.z * speed * 0.22).z
    car_body.velocity.y = maxf(car_body.velocity.y - 22.0 * delta, -30.0)
    car_body.move_and_slide()
    if handbrake:
        speed = move_toward(speed, 0.0, 24.0 * delta)
    _update_streaming()
    if engine_player:
        engine_player.pitch_scale = 0.72 + minf(absf(speed) / 180.0, 1.0) * 0.85
        engine_player.volume_db = -15.0 + minf(absf(speed) / 180.0, 1.0) * 7.0
    var camera_offset := Vector3(0, 4.2, 9.2) if camera_mode == 0 else Vector3(0, 1.35, -0.15)
    var desired_camera_position := car_body.global_position + car_body.global_basis * camera_offset
    camera.global_position = camera.global_position.lerp(desired_camera_position, 1.0 - exp(-5.5 * delta))
    if camera_mode == 0:
        camera.look_at(car_body.global_position + Vector3(0, 1.15, 0))
    else:
        camera.rotation = car_body.rotation
    speed_label.text = "SPEED  %03d km/h" % int(absf(speed))
    gear_label.text = "GEAR  " + ("R" if current_gear == -1 else ("N" if current_gear == 0 else str(current_gear)))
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
    env.fog_density = 0.0028
    env.fog_depth_begin = 18.0
    env.fog_depth_end = 520.0
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.adjustment_enabled = true
    env.adjustment_saturation = 1.08
    world_env.environment = env
    add_child(world_env)
    sun = DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -28, 0)
    sun.light_energy = 1.15
    add_child(sun)
    _update_streaming(true)
    _make_mountain_backdrop()

func _make_mountain_backdrop() -> void:
    # Layered, irregular ridge meshes replace the old isolated cone-shaped peaks.
    var ridge_specs := [
        [175.0, 225.0, 280.0, 68.0, Color(0.12, 0.20, 0.15)],
        [245.0, 300.0, 360.0, 94.0, Color(0.16, 0.24, 0.18)],
        [325.0, 390.0, 455.0, 120.0, Color(0.20, 0.27, 0.21)]
    ]
    var segments := 96
    for layer_index in range(ridge_specs.size()):
        var spec: Array = ridge_specs[layer_index]
        var inner_radius: float = spec[0]
        var crest_radius: float = spec[1]
        var outer_radius: float = spec[2]
        var peak_height: float = spec[3]
        var vertices := PackedVector3Array()
        var indices := PackedInt32Array()
        var colors := PackedColorArray()
        for i in range(segments + 1):
            var angle := TAU * float(i) / float(segments)
            var wave := sin(angle * (5.0 + layer_index) + 0.7 * layer_index) * 0.18
            wave += sin(angle * 13.0 + layer_index * 2.1) * 0.09
            wave += sin(angle * 27.0 + 0.8) * 0.035
            var peak := peak_height * (0.78 + wave)
            var inner := Vector3(cos(angle) * inner_radius, -5.0, sin(angle) * inner_radius)
            var crest := Vector3(cos(angle) * crest_radius, peak, sin(angle) * crest_radius)
            var outer := Vector3(cos(angle) * outer_radius, -8.0, sin(angle) * outer_radius)
            vertices.append(inner)
            vertices.append(crest)
            vertices.append(outer)
            var shade := 0.90 + 0.10 * sin(angle * 9.0 + layer_index)
            colors.append(Color(shade, shade, shade, 1.0))
            colors.append(Color(shade * 0.96, shade * 0.99, shade * 0.94, 1.0))
            colors.append(Color(shade * 0.84, shade * 0.88, shade * 0.82, 1.0))
            if i < segments:
                var a := i * 3
                var b := a + 3
                indices.append_array(PackedInt32Array([a, a + 1, b + 1, a, b + 1, b]))
                indices.append_array(PackedInt32Array([a + 1, a + 2, b + 2, a + 1, b + 2, b + 1]))
        var arrays := []
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX] = vertices
        arrays[Mesh.ARRAY_INDEX] = indices
        arrays[Mesh.ARRAY_COLOR] = colors
        var ridge_mesh := ArrayMesh.new()
        ridge_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
        var ridge := MeshInstance3D.new()
        ridge.name = "MountainRidge_%d" % layer_index
        ridge.mesh = ridge_mesh
        var material := StandardMaterial3D.new()
        material.albedo_color = spec[4]
        material.vertex_color_use_as_albedo = true
        material.roughness = 1.0
        material.cull_mode = BaseMaterial3D.CULL_DISABLED
        ridge.material_override = material
        ridge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(ridge)

func _terrain_height(x: float, z: float) -> float:
    # Layered rolling hills with smaller ridges; keep the road corridor gently graded.
    var broad := sin(x * 0.012 + sin(z * 0.009) * 1.8) * 4.2
    broad += cos(z * 0.016 - x * 0.006) * 3.1
    var hills := sin((x + z) * 0.031) * 1.05 + cos((x - z) * 0.026) * 0.85
    var detail := sin(x * 0.095 + z * 0.041) * 0.22 + cos(z * 0.11 - x * 0.035) * 0.18
    var road_distance := absf(x - _road_center(z))
    var road_blend := 1.0 - smoothstep(5.5, 18.0, road_distance)
    return (broad + hills + detail) * (1.0 - road_blend * 0.72)

func _road_center(z: float) -> float:
    return sin(-z * 0.014) * 20.0

func _update_streaming(force: bool = false) -> void:
    var center := Vector2i(floori(car_body.position.x / CHUNK_SIZE), floori(car_body.position.z / CHUNK_SIZE)) if car_body else Vector2i.ZERO
    var wanted: Dictionary = {}
    for cx in range(center.x - CHUNK_RADIUS, center.x + CHUNK_RADIUS + 1):
        for cz in range(center.y - CHUNK_RADIUS, center.y + CHUNK_RADIUS + 1):
            var key := Vector2i(cx, cz)
            wanted[key] = true
            if not chunk_nodes.has(key):
                _create_chunk(key)
    for key in chunk_nodes.keys():
        if not wanted.has(key):
            var old_chunk: Node = chunk_nodes[key]
            old_chunk.queue_free()
            chunk_nodes.erase(key)

func _create_chunk(key: Vector2i) -> void:
    var chunk := Node3D.new()
    chunk.name = "ForestChunk_%d_%d" % [key.x, key.y]
    chunk.position = Vector3(key.x * CHUNK_SIZE, 0, key.y * CHUNK_SIZE)
    add_child(chunk)
    chunk_nodes[key] = chunk
    var vertices := PackedVector3Array()
    var indices := PackedInt32Array()
    var divisions := 32
    var step := CHUNK_SIZE / float(divisions)
    for z in range(divisions + 1):
        for x in range(divisions + 1):
            var wx := chunk.position.x + x * step
            var wz := chunk.position.z + z * step
            vertices.append(Vector3(x * step, _terrain_height(wx, wz), z * step))
    for z in range(divisions):
        for x in range(divisions):
            var a := z * (divisions + 1) + x
            var b := a + 1
            var c := a + divisions + 1
            var d := c + 1
            indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = vertices
    arrays[Mesh.ARRAY_INDEX] = indices
    var terrain_mesh := ArrayMesh.new()
    terrain_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var terrain := MeshInstance3D.new()
    terrain.mesh = terrain_mesh
    var terrain_shader := Shader.new()
    terrain_shader.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, world_vertex_coords;
float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
    vec2 p = VERTEX.xz * 0.34;
    float broad = noise2(p * 0.12);
    float medium = noise2(p * 1.8);
    float fine = noise2(p * 13.0);
    float grass_var = noise2(p * 0.48 + vec2(17.0, 8.0));
    vec3 deep_grass = vec3(0.045, 0.16, 0.055);
    vec3 fresh_grass = vec3(0.12, 0.31, 0.075);
    vec3 sunlit_grass = vec3(0.24, 0.40, 0.12);
    vec3 grass = mix(deep_grass, fresh_grass, grass_var);
    grass = mix(grass, sunlit_grass, smoothstep(0.60, 0.88, medium) * 0.42);
    vec3 dark_soil = vec3(0.105, 0.085, 0.055);
    vec3 rich_soil = vec3(0.19, 0.145, 0.085);
    vec3 soil = mix(dark_soil, rich_soil, medium);
    float exposed_soil = smoothstep(0.74, 0.94, broad + medium * 0.12) * 0.10;
    float patch = smoothstep(0.82, 0.97, noise2(p * 0.20 + vec2(31.0, 4.0))) * 0.07;
    vec3 ground = mix(grass, soil, clamp(exposed_soil + patch, 0.0, 0.14));
    ground *= 0.94 + fine * 0.10;
    ALBEDO = ground;
    ROUGHNESS = 0.96;
}
"""
    var terrain_material := ShaderMaterial.new()
    terrain_material.shader = terrain_shader
    terrain.material_override = terrain_material
    chunk.add_child(terrain)
    var terrain_body := StaticBody3D.new()
    var terrain_collision := CollisionShape3D.new()
    var terrain_shape := terrain_mesh.create_trimesh_shape() as ConcavePolygonShape3D
    terrain_shape.backface_collision = true
    terrain_collision.shape = terrain_shape
    terrain_body.collision_layer = 1
    terrain_body.collision_mask = 1
    terrain_body.add_child(terrain_collision)
    chunk.add_child(terrain_body)
    _make_chunk_road(chunk, key)
    _make_grass_and_rocks(chunk, key)
    _make_stream_detail(chunk, key)
    var rng := RandomNumberGenerator.new()
    rng.seed = abs(hash(key))
    for i in range(28):
        var tx := rng.randf_range(4.0, CHUNK_SIZE - 4.0)
        var tz := rng.randf_range(4.0, CHUNK_SIZE - 4.0)
        var wx := chunk.position.x + tx
        var wz := chunk.position.z + tz
        if absf(wx - _road_center(wz)) < 10.0:
            continue
        _make_tree(chunk, Vector3(tx, _terrain_height(wx, wz), tz), rng.randf_range(0.8, 1.5), rng)

func _make_chunk_road(chunk: Node3D, key: Vector2i) -> void:
    # A continuous curved road mesh follows the same height field as the terrain.
    var road := StaticBody3D.new()
    road.name = "WindingRoad"
    var road_mesh := ArrayMesh.new()
    var segments := 36
    var road_vertices := PackedVector3Array()
    var road_indices := PackedInt32Array()
    var road_uvs := PackedVector2Array()
    var shoulder_vertices := PackedVector3Array()
    var shoulder_indices := PackedInt32Array()
    var shoulder_uvs := PackedVector2Array()
    for i in range(segments + 1):
        var z_local := float(i) / float(segments) * CHUNK_SIZE
        var z_world := chunk.position.z + z_local
        var center_x := _road_center(z_world) - chunk.position.x
        var surface_y := _terrain_height(chunk.position.x + center_x, z_world) + 0.10
        for side in range(2):
            var sign := -1.0 if side == 0 else 1.0
            road_vertices.append(Vector3(center_x + sign * 3.5, surface_y, z_local))
            road_uvs.append(Vector2(float(side), float(i) / 5.0))
            shoulder_vertices.append(Vector3(center_x + sign * 4.7, surface_y - 0.025, z_local))
            shoulder_uvs.append(Vector2(float(side), float(i) / 4.0))
        if i < segments:
            var a := i * 2
            road_indices.append_array(PackedInt32Array([a, a + 2, a + 1, a + 1, a + 2, a + 3]))
            shoulder_indices.append_array(PackedInt32Array([a, a + 2, a + 1, a + 1, a + 2, a + 3]))
    var road_arrays := []
    road_arrays.resize(Mesh.ARRAY_MAX)
    road_arrays[Mesh.ARRAY_VERTEX] = road_vertices
    road_arrays[Mesh.ARRAY_INDEX] = road_indices
    road_arrays[Mesh.ARRAY_TEX_UV] = road_uvs
    road_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, road_arrays)
    var asphalt_shader := Shader.new()
    asphalt_shader.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, world_vertex_coords;
float hash21(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 19.19);
    return fract(p.x * p.y);
}
float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
    vec2 p = VERTEX.xz * vec2(2.7, 3.6);
    float grain = noise2(p * 5.0) * 0.10 + noise2(p * 22.0) * 0.045;
    float aggregate = noise2(p * 0.55) * 0.07;
    float wear = smoothstep(0.62, 0.92, noise2(p * 0.18 + vec2(12.0, 5.0))) * 0.035;
    ALBEDO = vec3(0.075, 0.083, 0.080) + grain * 0.42 + aggregate * 0.35 - wear * 0.4;
    ROUGHNESS = 0.91;
}
"""
    var asphalt := ShaderMaterial.new()
    asphalt.shader = asphalt_shader
    road_mesh.surface_set_material(0, asphalt)
    var road_instance := MeshInstance3D.new()
    road_instance.mesh = road_mesh
    road_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    road.add_child(road_instance)
    var shoulder_arrays := []
    shoulder_arrays.resize(Mesh.ARRAY_MAX)
    shoulder_arrays[Mesh.ARRAY_VERTEX] = shoulder_vertices
    shoulder_arrays[Mesh.ARRAY_INDEX] = shoulder_indices
    shoulder_arrays[Mesh.ARRAY_TEX_UV] = shoulder_uvs
    var shoulder_mesh := ArrayMesh.new()
    shoulder_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, shoulder_arrays)
    var shoulder_instance := MeshInstance3D.new()
    shoulder_instance.mesh = shoulder_mesh
    var gravel_shader := Shader.new()
    gravel_shader.code = """
shader_type spatial;
render_mode world_vertex_coords;
float hash21(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 19.19);
    return fract(p.x * p.y);
}
void fragment() {
    vec2 p = VERTEX.xz * 3.8;
    float grit = hash21(floor(p)) * 0.16 + hash21(floor(p * 4.0)) * 0.08;
    float damp = smoothstep(0.55, 0.9, hash21(floor(p * 0.11)));
    ALBEDO = mix(vec3(0.16, 0.145, 0.105), vec3(0.28, 0.25, 0.19), damp) + grit;
    ROUGHNESS = 0.98;
}
"""
    var gravel := ShaderMaterial.new()
    gravel.shader = gravel_shader
    shoulder_instance.material_override = gravel
    road.add_child(shoulder_instance)
    # Continuous pale edge lines make the asphalt lane readable at a glance.
    var edge_vertices := PackedVector3Array()
    var edge_indices := PackedInt32Array()
    for i in range(segments):
        var z0 := float(i) / float(segments) * CHUNK_SIZE
        var z1 := float(i + 1) / float(segments) * CHUNK_SIZE
        var wz0 := chunk.position.z + z0
        var wz1 := chunk.position.z + z1
        var cx0 := _road_center(wz0) - chunk.position.x
        var cx1 := _road_center(wz1) - chunk.position.x
        var y0 := _terrain_height(chunk.position.x + cx0, wz0) + 0.145
        var y1 := _terrain_height(chunk.position.x + cx1, wz1) + 0.145
        for side in [-1.0, 1.0]:
            var base := edge_vertices.size()
            edge_vertices.append(Vector3(cx0 + side * 3.18, y0, z0))
            edge_vertices.append(Vector3(cx0 + side * 3.34, y0, z0))
            edge_vertices.append(Vector3(cx1 + side * 3.34, y1, z1))
            edge_vertices.append(Vector3(cx1 + side * 3.18, y1, z1))
            edge_indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
    var edge_arrays := []
    edge_arrays.resize(Mesh.ARRAY_MAX)
    edge_arrays[Mesh.ARRAY_VERTEX] = edge_vertices
    edge_arrays[Mesh.ARRAY_INDEX] = edge_indices
    var edge_mesh := ArrayMesh.new()
    edge_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, edge_arrays)
    var edge_instance := MeshInstance3D.new()
    edge_instance.mesh = edge_mesh
    var edge_material := StandardMaterial3D.new()
    edge_material.albedo_color = Color(0.78, 0.80, 0.72)
    edge_material.roughness = 0.82
    edge_instance.material_override = edge_material
    edge_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    chunk.add_child(edge_instance)
    var road_collision := CollisionShape3D.new()
    road_collision.shape = road_mesh.create_trimesh_shape()
    road.add_child(road_collision)
    road.position = Vector3.ZERO
    chunk.add_child(road)
    # Broken centre-line reflectors, spaced along the winding road.
    for marker_i in range(2, segments, 4):
        var z_local := float(marker_i) / float(segments) * CHUNK_SIZE
        var z_world := chunk.position.z + z_local
        var center_x := _road_center(z_world) - chunk.position.x
        var marker := MeshInstance3D.new()
        var marker_mesh := BoxMesh.new()
        marker_mesh.size = Vector3(0.18, 0.045, 2.8)
        marker.mesh = marker_mesh
        marker.position = Vector3(center_x, _terrain_height(chunk.position.x + center_x, z_world) + 0.145, z_local)
        var paint := StandardMaterial3D.new()
        paint.albedo_color = Color(0.82, 0.78, 0.56)
        paint.roughness = 0.8
        marker.material_override = paint
        chunk.add_child(marker)

func _make_tree(parent: Node3D, pos: Vector3, scale_factor: float, rng: RandomNumberGenerator) -> void:
    var obstacle := StaticBody3D.new()
    obstacle.position = pos
    var trunk := MeshInstance3D.new()
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.16 * scale_factor
    trunk_mesh.bottom_radius = 0.30 * scale_factor
    trunk_mesh.height = 3.8 * scale_factor
    trunk.mesh = trunk_mesh
    var bark := StandardMaterial3D.new()
    bark.albedo_color = Color(0.19, 0.105, 0.055)
    bark.roughness = 1.0
    trunk.material_override = bark
    trunk.position.y = 1.9 * scale_factor
    obstacle.add_child(trunk)
    var trunk_collider := CollisionShape3D.new()
    var trunk_shape := CylinderShape3D.new()
    trunk_shape.radius = 0.34 * scale_factor
    trunk_shape.height = 3.8 * scale_factor
    trunk_collider.shape = trunk_shape
    trunk_collider.position.y = 1.9 * scale_factor
    obstacle.add_child(trunk_collider)
    var pine := rng.randf() < 0.48
    var autumn := false
    if pine:
        # Three overlapping conifer tiers create a recognizable forest pine silhouette.
        for tier in range(3):
            var crown := MeshInstance3D.new()
            var cone := CylinderMesh.new()
            cone.top_radius = 0.0
            cone.bottom_radius = (1.75 - tier * 0.30) * scale_factor
            cone.height = (2.65 - tier * 0.12) * scale_factor
            cone.radial_segments = 7
            crown.mesh = cone
            var needles := StandardMaterial3D.new()
            needles.albedo_color = [Color(0.035, 0.15, 0.075), Color(0.045, 0.19, 0.085), Color(0.07, 0.22, 0.10)][rng.randi_range(0, 2)]
            needles.roughness = 1.0
            crown.material_override = needles
            crown.position.y = (3.15 + tier * 0.82) * scale_factor
            obstacle.add_child(crown)
    else:
        # Broadleaf trees use several offset crowns rather than one oversized sphere.
        for crown_i in range(5):
            var crown := MeshInstance3D.new()
            var crown_mesh := SphereMesh.new()
            crown_mesh.radius = rng.randf_range(0.85, 1.25) * scale_factor
            crown_mesh.height = rng.randf_range(1.55, 2.25) * scale_factor
            crown.mesh = crown_mesh
            var leaves := StandardMaterial3D.new()
            if autumn:
                leaves.albedo_color = [Color(0.72, 0.39, 0.075), Color(0.88, 0.62, 0.12), Color(0.58, 0.20, 0.055), Color(0.78, 0.70, 0.24)][rng.randi_range(0, 3)]
            else:
                leaves.albedo_color = [Color(0.07, 0.22, 0.095), Color(0.10, 0.28, 0.12), Color(0.14, 0.31, 0.14)][rng.randi_range(0, 2)]
            leaves.roughness = 1.0
            crown.material_override = leaves
            crown.position = Vector3(rng.randf_range(-0.85, 0.85) * scale_factor, rng.randf_range(3.4, 4.5) * scale_factor, rng.randf_range(-0.75, 0.75) * scale_factor)
            obstacle.add_child(crown)
    parent.add_child(obstacle)

func _make_grass_and_rocks(chunk: Node3D, key: Vector2i) -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = abs(hash(Vector3i(key.x, key.y, 77)))

    # Batch ground cover into MultiMeshes so streamed chunks do not create
    # hundreds of individual nodes on mobile devices.
    var grass_mesh := BoxMesh.new()
    grass_mesh.size = Vector3(0.075, 0.42, 0.075)
    var grass_mat := StandardMaterial3D.new()
    grass_mat.vertex_color_use_as_albedo = true
    grass_mat.roughness = 1.0
    var grass_mm := MultiMesh.new()
    grass_mm.transform_format = MultiMesh.TRANSFORM_3D
    grass_mm.use_colors = true
    grass_mm.mesh = grass_mesh
    var grass_transforms: Array[Transform3D] = []
    var grass_colors: Array[Color] = []
    for i in range(170):
        var gx := rng.randf_range(3.0, CHUNK_SIZE - 3.0)
        var gz := rng.randf_range(3.0, CHUNK_SIZE - 3.0)
        var wx := chunk.position.x + gx
        var wz := chunk.position.z + gz
        if absf(wx - _road_center(wz)) < 7.5:
            continue
        var h := rng.randf_range(0.55, 1.65)
        var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(1.0, h, 1.0))
        grass_transforms.append(Transform3D(basis, Vector3(gx, _terrain_height(wx, wz) + 0.20 * h, gz)))
        grass_colors.append([Color(0.55, 0.78, 0.38), Color(0.72, 0.86, 0.48), Color(0.38, 0.66, 0.30)][rng.randi_range(0, 2)])
    grass_mm.instance_count = grass_transforms.size()
    for i in range(grass_transforms.size()):
        grass_mm.set_instance_transform(i, grass_transforms[i])
        grass_mm.set_instance_color(i, grass_colors[i])
    var grass_batch := MultiMeshInstance3D.new()
    grass_batch.multimesh = grass_mm
    grass_batch.material_override = grass_mat
    grass_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    chunk.add_child(grass_batch)

    # Small green forest-floor leaves replace the previous golden autumn scatter.
    var litter_mesh := PlaneMesh.new()
    litter_mesh.size = Vector2(0.24, 0.38)
    var litter_mat := StandardMaterial3D.new()
    litter_mat.vertex_color_use_as_albedo = true
    litter_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    litter_mat.roughness = 1.0
    var litter_mm := MultiMesh.new()
    litter_mm.transform_format = MultiMesh.TRANSFORM_3D
    litter_mm.use_colors = true
    litter_mm.mesh = litter_mesh
    var litter_transforms: Array[Transform3D] = []
    var litter_colors: Array[Color] = []
    for i in range(95):
        var lx := rng.randf_range(2.0, CHUNK_SIZE - 2.0)
        var lz := rng.randf_range(2.0, CHUNK_SIZE - 2.0)
        var lwx := chunk.position.x + lx
        var lwz := chunk.position.z + lz
        if absf(lwx - _road_center(lwz)) < 5.5:
            continue
        var rot := rng.randf_range(0.0, TAU)
        var basis := Basis(Vector3.UP, rot) * Basis(Vector3.RIGHT, -PI * 0.5)
        basis = basis.scaled(Vector3(rng.randf_range(0.65, 1.4), 1.0, rng.randf_range(0.65, 1.4)))
        litter_transforms.append(Transform3D(basis, Vector3(lx, _terrain_height(lwx, lwz) + 0.045, lz)))
        litter_colors.append([Color(0.08, 0.20, 0.045), Color(0.12, 0.26, 0.055), Color(0.18, 0.29, 0.075)][rng.randi_range(0, 2)])
    litter_mm.instance_count = litter_transforms.size()
    for i in range(litter_transforms.size()):
        litter_mm.set_instance_transform(i, litter_transforms[i])
        litter_mm.set_instance_color(i, litter_colors[i])
    var litter_batch := MultiMeshInstance3D.new()
    litter_batch.multimesh = litter_mm
    litter_batch.material_override = litter_mat
    litter_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    chunk.add_child(litter_batch)

    # Sparse wildflowers are batched too.
    var flower_mesh := SphereMesh.new()
    flower_mesh.radius = 0.11
    flower_mesh.height = 0.16
    var flower_mat := StandardMaterial3D.new()
    flower_mat.vertex_color_use_as_albedo = true
    var flower_mm := MultiMesh.new()
    flower_mm.transform_format = MultiMesh.TRANSFORM_3D
    flower_mm.use_colors = true
    flower_mm.mesh = flower_mesh
    var flower_transforms: Array[Transform3D] = []
    var flower_colors: Array[Color] = []
    for i in range(20):
        var fx := rng.randf_range(4.0, CHUNK_SIZE - 4.0)
        var fz := rng.randf_range(4.0, CHUNK_SIZE - 4.0)
        var fwx := chunk.position.x + fx
        var fwz := chunk.position.z + fz
        if absf(fwx - _road_center(fwz)) < 8.0:
            continue
        flower_transforms.append(Transform3D(Basis.IDENTITY, Vector3(fx, _terrain_height(fwx, fwz) + 0.14, fz)))
        flower_colors.append([Color(0.86,0.62,0.72), Color(0.95,0.86,0.56), Color(0.78,0.86,0.92)][rng.randi_range(0,2)])
    flower_mm.instance_count = flower_transforms.size()
    for i in range(flower_transforms.size()):
        flower_mm.set_instance_transform(i, flower_transforms[i])
        flower_mm.set_instance_color(i, flower_colors[i])
    var flower_batch := MultiMeshInstance3D.new()
    flower_batch.multimesh = flower_mm
    flower_batch.material_override = flower_mat
    flower_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    chunk.add_child(flower_batch)

    # Rock collision remains separate, but visual clutter is kept low.
    for i in range(7):
        var rx := rng.randf_range(5.0, CHUNK_SIZE - 5.0)
        var rz := rng.randf_range(5.0, CHUNK_SIZE - 5.0)
        var rwx := chunk.position.x + rx
        var rwz := chunk.position.z + rz
        if absf(rwx - _road_center(rwz)) < 8.0:
            continue
        var rock_body := StaticBody3D.new()
        rock_body.position = Vector3(rx, _terrain_height(rwx, rwz) + 0.35, rz)
        var rock := MeshInstance3D.new()
        var rock_mesh := SphereMesh.new()
        rock_mesh.radius = rng.randf_range(0.35, 0.95)
        rock_mesh.height = rock_mesh.radius * rng.randf_range(0.8, 1.4)
        rock.mesh = rock_mesh
        rock.scale = Vector3(rng.randf_range(0.8, 1.5), 0.7, rng.randf_range(0.8, 1.4))
        var rock_mat := StandardMaterial3D.new()
        rock_mat.albedo_color = Color(0.19, 0.22, 0.18)
        rock_mat.roughness = 0.95
        rock.material_override = rock_mat
        rock_body.add_child(rock)
        var rock_collision := CollisionShape3D.new()
        var rock_shape := SphereShape3D.new()
        rock_shape.radius = rock_mesh.radius * 0.8
        rock_collision.shape = rock_shape
        rock_collision.position.y = 0.2
        rock_body.add_child(rock_collision)
        chunk.add_child(rock_body)

func _make_stream_detail(chunk: Node3D, key: Vector2i) -> void:
    if abs(hash(Vector2i(key.x * 3 + 11, key.y * 5 - 7))) % 4 != 0:
        return
    var water := MeshInstance3D.new()
    var water_mesh := PlaneMesh.new()
    water_mesh.size = Vector2(5.5, CHUNK_SIZE)
    water.mesh = water_mesh
    water.position = Vector3(66.0, -0.25, CHUNK_SIZE * 0.5)
    var water_mat := StandardMaterial3D.new()
    water_mat.albedo_color = Color(0.10, 0.30, 0.34, 0.78)
    water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    water_mat.metallic = 0.28
    water_mat.roughness = 0.16
    water_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    water.material_override = water_mat
    chunk.add_child(water)

func _make_car() -> void:
    car_body = CharacterBody3D.new()
    var spawn_x := _road_center(5.0)
    car_body.position = Vector3(spawn_x, _terrain_height(spawn_x, 5.0) + 0.78, 5.0)
    car_body.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
    car_body.up_direction = Vector3.UP
    car_body.floor_snap_length = 1.6
    car_body.floor_max_angle = deg_to_rad(55.0)
    car_body.floor_constant_speed = true
    car_body.floor_stop_on_slope = true
    car_body.safe_margin = 0.04
    car_body.collision_layer = 2
    car_body.collision_mask = 1
    var collision := CollisionShape3D.new()
    var collision_box := BoxShape3D.new()
    collision_box.size = Vector3(2.0, 1.15, 4.25)
    collision.shape = collision_box
    collision.position.y = 0.10
    car_body.add_child(collision)
    add_child(car_body)
    car_visual = Node3D.new()
    car_visual.name = "VehicleVisual"
    car_body.add_child(car_visual)
    var model_specs := [
        ["AventadorSVJModel", "res://assets/vehicles/aventador_svj.obj"],
        ["RollsRoycePhantomModel", "res://assets/vehicles/rolls_royce_phantom.obj"],
        ["ScorpioNModel", "res://assets/vehicles/scorpio_n.obj"]
    ]
    for spec in model_specs:
        var model := MeshInstance3D.new()
        model.name = spec[0]
        model.mesh = load(spec[1]) as Mesh
        model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        if model.mesh == null:
            push_error("Vehicle mesh failed to load: " + spec[1])
        car_visual.add_child(model)


func _build_vehicle_identity() -> void:
    var model_names := ["AventadorSVJModel", "RollsRoycePhantomModel", "ScorpioNModel"]
    for i in range(model_names.size()):
        var model := car_visual.get_node_or_null(model_names[i])
        if model:
            model.visible = i == car_index
    if car_index == 0:
        car_visual.scale = Vector3.ONE
    elif car_index == 1:
        car_visual.scale = Vector3(1.0, 1.0, 1.08)
    else:
        car_visual.scale = Vector3(1.0, 1.08, 1.0)

func _add_car_part(parent: Node3D, pos: Vector3, dimensions: Vector3, color: Color, glass: bool = false) -> void:
    var part := MeshInstance3D.new()
    var shape := BoxMesh.new()
    shape.size = dimensions
    part.mesh = shape
    part.position = pos
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    if glass:
        mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        mat.albedo_color.a = 0.72
        mat.metallic = 0.25
        mat.roughness = 0.12
    part.material_override = mat
    parent.add_child(part)

func _make_camera() -> void:
    camera = Camera3D.new()
    camera.current = true
    camera.fov = 75
    add_child(camera)

func _make_hud() -> void:
    hud_layer = CanvasLayer.new()
    add_child(hud_layer)
    var layer := hud_layer
    var panel := ColorRect.new()
    panel.color = Color(0.015, 0.025, 0.02, 0.78)
    panel.position = Vector2(18, 18)
    panel.size = Vector2(270, 106)
    layer.add_child(panel)
    speed_label = _label(layer, "SPEED  000 km/h", Vector2(32, 28), 22)
    gear_label = _label(layer, "GEAR  1", Vector2(32, 62), 16)
    car_label = _label(layer, CAR_NAMES[0], Vector2(32, 92), 12)
    steering_wheel_ui = SteeringWheelDisplay.new()
    steering_wheel_ui.position = steering_wheel_rect.position
    steering_wheel_ui.size = steering_wheel_rect.size
    steering_wheel_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(steering_wheel_ui)
    _touch_pad(layer, "BRAKE", Vector2(890, 565), Vector2(145, 95))
    _touch_pad(layer, "ACCEL", Vector2(1080, 565), Vector2(150, 95))
    _touch_pad(layer, "HANDBRAKE", Vector2(890, 665), Vector2(145, 45))
    _touch_pad(layer, "HORN", Vector2(740, 565), Vector2(125, 95))
    var gear_names := ["R", "N", "1", "2", "3", "4", "5", "6"]
    for i in range(gear_names.size()):
        var gear_button := Button.new()
        gear_button.text = gear_names[i]
        gear_button.position = Vector2(350 + i * 62, 625)
        gear_button.size = Vector2(54, 48)
        gear_button.add_theme_font_size_override("font_size", 19)
        gear_button.pressed.connect(_set_gear.bind(i - 1))
        layer.add_child(gear_button)
    _button(layer, "CAMERA", Vector2(1070, 28), Vector2(150, 48), _toggle_camera)
    _button(layer, "GARAGE", Vector2(900, 28), Vector2(120, 48), _toggle_garage)
    _button(layer, "DAY / NIGHT", Vector2(730, 28), Vector2(150, 48), _toggle_day)
    _button(layer, "FOG", Vector2(560, 28), Vector2(150, 48), _toggle_fog)

func _touch_pad(parent: Node, value: String, pos: Vector2, size: Vector2) -> void:
    var pad := Panel.new()
    pad.position = pos
    pad.size = size
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.025, 0.075, 0.055, 0.72)
    style.border_color = Color(0.18, 0.82, 0.48, 0.9)
    style.set_border_width_all(2)
    style.set_corner_radius_all(18)
    pad.add_theme_stylebox_override("panel", style)
    pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(pad)
    var caption := Label.new()
    caption.text = value
    caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    caption.add_theme_font_size_override("font_size", 22)
    caption.add_theme_color_override("font_color", Color(0.88, 1.0, 0.92))
    caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
    pad.add_child(caption)

func _input(event: InputEvent) -> void:
    if not game_started:
        return
    if event is InputEventScreenTouch:
        if event.pressed:
            _assign_touch(event.index, event.position)
        else:
            active_touches.erase(event.index)
            if steering_touch_id == event.index:
                steering_touch_id = -1
            _refresh_touch_controls()
    elif event is InputEventScreenDrag:
        _assign_touch(event.index, event.position)
    elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        if event.pressed:
            _assign_touch(-1, event.position)
        else:
            active_touches.erase(-1)
            if steering_touch_id == -1:
                steering_touch_id = -1
            _refresh_touch_controls()
    elif event is InputEventMouseMotion and active_touches.has(-1):
        _assign_touch(-1, event.position)

func _assign_touch(touch_id: int, point: Vector2) -> void:
    if active_touches.get(touch_id, "") == "steering_wheel" or steering_wheel_rect.has_point(point):
        active_touches[touch_id] = "steering_wheel"
        steering_touch_id = touch_id
        var wheel_center := steering_wheel_rect.position.x + steering_wheel_rect.size.x * 0.5
        var wheel_radius := steering_wheel_rect.size.x * 0.38
        steering = clampf((point.x - wheel_center) / wheel_radius, -1.0, 1.0)
        if steering_wheel_ui:
            steering_wheel_ui.wheel_angle = -steering * 1.18
            steering_wheel_ui.queue_redraw()
        return
    var action := ""
    for key in touch_control_rects:
        if touch_control_rects[key].has_point(point):
            action = key
            break
    if action == "":
        active_touches.erase(touch_id)
        if steering_touch_id == touch_id:
            steering_touch_id = -1
    else:
        active_touches[touch_id] = action
    _refresh_touch_controls()

func _refresh_touch_controls() -> void:
    var held: Dictionary = {}
    for action in active_touches.values():
        held[action] = true
    steer_left_pressed = false
    steer_right_pressed = false
    braking = held.has("brake")
    throttle = held.has("accelerator")
    handbrake = held.has("handbrake")
    if held.has("horn") and not horn_player.playing:
        _play_horn()

func _set_gear(value: int) -> void:
    if absf(speed) > 3.0:
        return
    current_gear = clampi(value, -1, 6)
    gear_label.text = "GEAR  " + ("R" if current_gear == -1 else ("N" if current_gear == 0 else str(current_gear)))

func _make_main_menu() -> void:
    menu_layer = CanvasLayer.new()
    menu_layer.layer = 10
    add_child(menu_layer)
    var backdrop := ColorRect.new()
    backdrop.color = Color(0.012, 0.035, 0.028, 0.97)
    backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    menu_layer.add_child(backdrop)
    var title := Label.new()
    title.text = "FOREST DRIVE"
    title.position = Vector2(120, 125)
    title.size = Vector2(1040, 90)
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size", 64)
    title.add_theme_color_override("font_color", Color(0.30, 0.95, 0.58))
    menu_layer.add_child(title)
    var subtitle := Label.new()
    subtitle.text = "OPEN WORLD  •  EXPLORE THE WILD"
    subtitle.position = Vector2(120, 215)
    subtitle.size = Vector2(1040, 42)
    subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    subtitle.add_theme_font_size_override("font_size", 20)
    subtitle.add_theme_color_override("font_color", Color(0.72, 0.82, 0.75))
    menu_layer.add_child(subtitle)
    _menu_button(menu_layer, "PLAY", Vector2(465, 330), Vector2(350, 72), _start_game)
    _menu_button(menu_layer, "GARAGE", Vector2(465, 420), Vector2(350, 62), _open_menu_garage)
    _menu_button(menu_layer, "EXIT", Vector2(465, 500), Vector2(350, 54), func(): get_tree().quit())

func _menu_button(parent: Node, caption: String, pos: Vector2, size: Vector2, action: Callable) -> void:
    var button := Button.new()
    button.text = caption
    button.position = pos
    button.size = size
    button.add_theme_font_size_override("font_size", 24)
    button.add_theme_color_override("font_color", Color(0.92, 1.0, 0.95))
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.035, 0.16, 0.10)
    style.border_color = Color(0.20, 0.85, 0.48)
    style.set_border_width_all(2)
    style.set_corner_radius_all(16)
    button.add_theme_stylebox_override("normal", style)
    button.pressed.connect(action)
    parent.add_child(button)

func _start_game() -> void:
    game_started = true
    menu_layer.visible = false
    hud_layer.visible = true

func _open_menu_garage() -> void:
    menu_layer.visible = false
    hud_layer.visible = true
    if garage_panel:
        garage_panel.visible = true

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
        active_touches.clear()
        if not garage_panel.visible and not game_started:
            hud_layer.visible = false
            menu_layer.visible = true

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
    car_index = clampi(index, 0, CAR_NAMES.size() - 1)
    _build_vehicle_identity()
    _build_cockpit()

func _build_cockpit() -> void:
    var old_cabin := car_visual.get_node_or_null("CockpitInterior")
    if old_cabin:
        old_cabin.queue_free()
    var cabin := Node3D.new()
    cabin.name = "CockpitInterior"
    car_visual.add_child(cabin)
    var dark := Color(0.035, 0.04, 0.045)
    var leather := Color(0.10, 0.075, 0.055)
    _add_car_part(cabin, Vector3(0, 0.43, -1.22), Vector3(1.72, 0.25, 0.55), dark)
    _add_car_part(cabin, Vector3(0, 0.27, -0.82), Vector3(0.48, 0.20, 0.72), Color(0.06, 0.065, 0.07))
    _add_car_part(cabin, Vector3(-0.48, 0.44, -1.18), Vector3(0.34, 0.16, 0.025), Color(0.12, 0.25, 0.22))
    for x in [-0.52, 0.52]:
        _add_car_part(cabin, Vector3(x, 0.30, 0.28), Vector3(0.66, 0.20, 0.78), leather)
        _add_car_part(cabin, Vector3(x, 0.72, 0.62), Vector3(0.66, 0.78, 0.20), leather)
        _add_car_part(cabin, Vector3(x, 1.15, 0.62), Vector3(0.42, 0.30, 0.20), leather)
    var wheel := MeshInstance3D.new()
    var wheel_mesh := TorusMesh.new()
    wheel_mesh.inner_radius = 0.20
    wheel_mesh.outer_radius = 0.27
    wheel.mesh = wheel_mesh
    wheel.position = Vector3(-0.52, 0.57, -0.78)
    wheel.rotation.x = PI / 2.0
    var wheel_mat := StandardMaterial3D.new()
    wheel_mat.albedo_color = Color(0.025, 0.025, 0.025)
    wheel_mat.metallic = 0.25
    wheel.material_override = wheel_mat
    cabin.add_child(wheel)
    _add_car_part(cabin, Vector3(-0.52, 0.57, -0.78), Vector3(0.07, 0.07, 0.07), Color(0.45, 0.38, 0.22))

func _make_engine_audio() -> void:
    var rate := 22050
    var frames := rate * 2
    var data := PackedByteArray()
    data.resize(frames * 2)
    for i in range(frames):
        var t := float(i) / float(rate)
        var phase := TAU * (62.0 * t + 2.5 * sin(TAU * t))
        var sample := sin(phase) * 0.42 + sin(phase * 2.0) * 0.18 + sin(phase * 3.0) * 0.08
        data.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 10500.0))
    var stream := AudioStreamWAV.new()
    stream.format = AudioStreamWAV.FORMAT_16_BITS
    stream.mix_rate = rate
    stream.stereo = false
    stream.data = data
    stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
    stream.loop_begin = 0
    stream.loop_end = frames
    engine_player = AudioStreamPlayer3D.new()
    engine_player.stream = stream
    engine_player.volume_db = -15.0
    engine_player.max_distance = 55.0
    add_child(engine_player)
    engine_player.position = Vector3(0, 0.7, 5.0)
    engine_player.play()

func _toggle_day() -> void:
    night_mode = not night_mode
    sun.light_energy = 0.12 if night_mode else 1.15
    sun.light_color = Color(0.30, 0.38, 0.65) if night_mode else Color.WHITE

func _toggle_fog() -> void:
    fog_mode = not fog_mode
    var env_node := get_node_or_null("WorldEnvironment") as WorldEnvironment
    if env_node:
        env_node.environment.fog_enabled = fog_mode
