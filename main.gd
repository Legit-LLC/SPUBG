extends Node3D

const PORT = 24565
const SIZE = 80 # half-width of the map in metres

var noise = FastNoiseLite.new()
var me: CharacterBody3D
var other: CharacterBody3D
var cam: Camera3D
var ui = CanvasLayer.new()
var menu: VBoxContainer
var info: Label
var move_id = -1
var look_id = -1
var move_start = Vector2.ZERO
var move = Vector2.ZERO
var pitch = 0.0
var cooldown = 0.0
var scoped = false
var kills = 0
var deaths = 0
var map_seed = 0

func _ready():
	add_child(ui)
	menu = VBoxContainer.new()
	menu.position = Vector2(440, 180)
	menu.custom_minimum_size = Vector2(400, 0)
	ui.add_child(menu)
	var ip = LineEdit.new()
	ip.placeholder_text = "Host's IP address"
	menu.add_child(_button("HOST", _host))
	menu.add_child(ip)
	menu.add_child(_button("JOIN", func(): _join(ip.text.strip_edges())))
	info = _label("Both phones on the same Wi-Fi", Vector2(20, 20))
	multiplayer.peer_connected.connect(_on_peer)
	multiplayer.peer_disconnected.connect(func(_id): _restart())
	multiplayer.connection_failed.connect(_restart)

func _button(text, action):
	var b = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(400, 90)
	b.pressed.connect(action)
	return b

func _label(text, pos):
	var l = Label.new()
	l.text = text
	l.position = pos
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", 32)
	ui.add_child(l)
	return l

func _restart():
	multiplayer.multiplayer_peer = null
	get_tree().reload_current_scene.call_deferred()

func _host():
	var peer = ENetMultiplayerPeer.new()
	if peer.create_server(PORT, 1) != OK:
		info.text = "Could not host"
		return
	multiplayer.multiplayer_peer = peer
	var found = []
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			found.append(a)
	info.text = "Waiting. Your IP: " + ", ".join(found)
	menu.hide()

func _join(address):
	var peer = ENetMultiplayerPeer.new()
	if address == "" or peer.create_client(address, PORT) != OK:
		info.text = "Check the IP address"
		return
	multiplayer.multiplayer_peer = peer
	info.text = "Joining..."
	menu.hide()

func _on_peer(_id):
	if multiplayer.is_server():
		start.rpc(randi())

@rpc("authority", "call_local", "reliable")
func start(new_seed):
	map_seed = new_seed
	_build_map()
	var host = multiplayer.is_server()
	me = _soldier(_spawn(host))
	other = _soldier(_spawn(not host))
	me.rotation.y = PI * 1.25 if host else PI * 0.25
	cam = Camera3D.new()
	cam.position.y = 0.7
	cam.far = 400
	me.add_child(cam)
	cam.current = true
	me.get_node("Body").hide()
	var s = get_viewport().get_visible_rect().size
	_label("+", s / 2 - Vector2(10, 22))
	_label("FIRE", s - Vector2(190, 170))
	_label("SCOPE", s - Vector2(210, 330))
	_score()

func _score():
	info.text = "You %d   Friend %d" % [kills, deaths]

func _height(x, z):
	return noise.get_noise_2d(x, z) * 14.0

func _spawn(host_side):
	var p = -60.0 if host_side else 60.0
	return Vector3(p, _height(p, p) + 2.0, p)

func _material(color):
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	return m

func _build_map():
	noise.seed = map_seed
	noise.frequency = 0.015
	var rng = RandomNumberGenerator.new()
	rng.seed = map_seed
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for x in range(-SIZE, SIZE, 4):
		for z in range(-SIZE, SIZE, 4):
			for c in [[0, 0], [4, 0], [0, 4], [4, 0], [4, 4], [0, 4]]:
				st.add_vertex(Vector3(x + c[0], _height(x + c[0], z + c[1]), z + c[1]))
	st.generate_normals()
	var ground = MeshInstance3D.new()
	ground.mesh = st.commit()
	ground.material_override = _material(Color(0.28, 0.36, 0.18))
	add_child(ground)
	ground.create_trimesh_collision()
	for i in 220:
		var x = rng.randf_range(-SIZE + 3, SIZE - 3)
		var z = rng.randf_range(-SIZE + 3, SIZE - 3)
		if abs(abs(x) - 60) < 6 and abs(abs(z) - 60) < 6:
			continue
		var tree = i % 3 > 0
		var box = Vector3(0.7, rng.randf_range(4, 8), 0.7) if tree else Vector3(3, 1.4, 2)
		_block(Vector3(x, _height(x, z) + box.y / 2 - 0.3, z), box, Color(0.23, 0.2, 0.12) if tree else Color(0.4, 0.4, 0.38))
	for side in [-SIZE, SIZE]:
		_block(Vector3(side, 0, 0), Vector3(1, 50, SIZE * 2), Color(0.2, 0.2, 0.2))
		_block(Vector3(0, 0, side), Vector3(SIZE * 2, 50, 1), Color(0.2, 0.2, 0.2))
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	add_child(sun)
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.6, 0.7, 0.8)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.5, 0.55)
	var world = WorldEnvironment.new()
	world.environment = env
	add_child(world)

func _block(pos, size, color):
	var body = StaticBody3D.new()
	body.position = pos
	var mesh = MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.material_override = _material(color)
	var shape = CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(mesh)
	body.add_child(shape)
	add_child(body)

func _soldier(pos):
	var p = CharacterBody3D.new()
	p.position = pos
	var shape = CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = 0.4
	shape.shape.height = 1.8
	p.add_child(shape)
	var body = MeshInstance3D.new()
	body.name = "Body"
	body.mesh = CapsuleMesh.new()
	body.mesh.radius = 0.4
	body.mesh.height = 1.8
	body.material_override = _material(Color(0.3, 0.33, 0.2))
	var gun = MeshInstance3D.new()
	gun.mesh = BoxMesh.new()
	gun.mesh.size = Vector3(0.1, 0.1, 1.0)
	gun.position = Vector3(0.3, 0.3, -0.5)
	gun.material_override = _material(Color(0.08, 0.08, 0.08))
	body.add_child(gun)
	p.add_child(body)
	add_child(p)
	return p

func _unhandled_input(e):
	if me == null:
		return
	var s = get_viewport().get_visible_rect().size
	if e is InputEventScreenTouch:
		if not e.pressed:
			if e.index == move_id:
				move_id = -1
				move = Vector2.ZERO
			if e.index == look_id:
				look_id = -1
		elif Rect2(s - Vector2(230, 200), Vector2(200, 120)).has_point(e.position):
			_fire()
		elif Rect2(s - Vector2(230, 360), Vector2(200, 120)).has_point(e.position):
			scoped = not scoped
			cam.fov = 20.0 if scoped else 75.0
		elif e.position.x < s.x / 2:
			move_id = e.index
			move_start = e.position
		else:
			look_id = e.index
	elif e is InputEventScreenDrag:
		if e.index == move_id:
			move = ((e.position - move_start) / 100.0).limit_length(1.0)
		elif e.index == look_id:
			var speed = 0.0012 if scoped else 0.005
			me.rotation.y -= e.relative.x * speed
			pitch = clamp(pitch - e.relative.y * speed, -1.4, 1.4)
			cam.rotation.x = pitch

func _physics_process(delta):
	if me == null:
		return
	cooldown -= delta
	var dir = me.basis * Vector3(move.x, 0, move.y)
	me.velocity.x = dir.x * 5.0
	me.velocity.z = dir.z * 5.0
	me.velocity.y -= 20.0 * delta
	me.move_and_slide()
	move_other.rpc(me.position, me.rotation.y)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func move_other(pos, yaw):
	if other:
		other.position = pos
		other.rotation.y = yaw

func _fire():
	if cooldown > 0:
		return
	cooldown = 1.2
	var from = cam.global_position
	var query = PhysicsRayQueryParameters3D.create(from, from - cam.global_basis.z * 300.0)
	query.exclude = [me.get_rid()]
	var result = get_world_3d().direct_space_state.intersect_ray(query)
	if result and result.collider == other:
		hit.rpc()

@rpc("any_peer", "call_local", "reliable")
func hit():
	var sender = multiplayer.get_remote_sender_id()
	if sender == 0 or sender == multiplayer.get_unique_id():
		kills += 1
	else:
		deaths += 1
		me.position = _spawn(multiplayer.is_server())
		me.velocity = Vector3.ZERO
	_score()
