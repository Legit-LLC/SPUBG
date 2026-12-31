extends "res://main.gd"

# name, damage, delay, bullet speed (m/s)
const GUNS = [["Sniper", 100, 1.5, 300.0], ["Rifle", 35, 0.25, 250.0], ["Pistol", 20, 0.35, 150.0]]

var gun = 0
var ammo = [10, 0, 30]
var hp = 100
var bullets = []
var crates = []
var wind = Vector3.ZERO
var patches = FastNoiseLite.new()
var reticle = Control.new()

@rpc("authority", "call_local", "reliable")
func start(new_seed):
	super(new_seed)
	var s = get_viewport().get_visible_rect().size
	_label("CAMO", s - Vector2(200, 490))
	_label("GUN", s - Vector2(190, 650))
	_make_reticle(s / 2)
	if map_seed % 4 == 0:
		_rain()

func _ground(x, z):
	var n = patches.get_noise_2d(x, z)
	if n < -0.15:
		return Color(0.36, 0.27, 0.16)
	if n > 0.2:
		return Color(0.55, 0.5, 0.26)
	return Color(0.24, 0.36, 0.15)

func _tinted():
	var m = _material(Color.WHITE)
	m.vertex_color_use_as_albedo = true
	return m

func _prop(mesh, material, pos, size):
	var n = MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = material
	n.position = pos
	n.scale = size
	add_child(n)
	return n

func _build_map():
	noise.seed = map_seed
	noise.frequency = 0.015
	patches.seed = map_seed + 1
	patches.frequency = 0.04
	var rng = RandomNumberGenerator.new()
	rng.seed = map_seed
	wind = Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for x in range(-SIZE, SIZE, 4):
		for z in range(-SIZE, SIZE, 4):
			for c in [[0, 0], [4, 0], [0, 4], [4, 0], [4, 4], [0, 4]]:
				var px = x + c[0]
				var pz = z + c[1]
				st.set_color(_ground(px, pz))
				st.add_vertex(Vector3(px, _height(px, pz), pz))
	st.generate_normals()
	var ground = MeshInstance3D.new()
	ground.mesh = st.commit()
	ground.material_override = _tinted()
	add_child(ground)
	ground.create_trimesh_collision()
	# grass takes the colour of the ground under it
	var blade = BoxMesh.new()
	blade.size = Vector3(0.05, 0.5, 0.05)
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = blade
	mm.instance_count = 12000
	for i in mm.instance_count:
		var x = rng.randf_range(-SIZE, SIZE)
		var z = rng.randf_range(-SIZE, SIZE)
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(x, _height(x, z) + 0.2, z)))
		mm.set_instance_color(i, _ground(x, z))
	var grass = MultiMeshInstance3D.new()
	grass.multimesh = mm
	grass.material_override = _tinted()
	add_child(grass)
	var ball = SphereMesh.new()
	ball.radial_segments = 10
	ball.rings = 5
	var leaf = _material(Color(0.16, 0.3, 0.12))
	for i in 300:
		var x = rng.randf_range(-SIZE + 3, SIZE - 3)
		var z = rng.randf_range(-SIZE + 3, SIZE - 3)
		if abs(abs(x) - 60) < 6 and abs(abs(z) - 60) < 6:
			continue
		var y = _height(x, z)
		if i < 130:
			_block(Vector3(x, y + 2.5, z), Vector3(0.6, 5.5, 0.6), Color(0.23, 0.18, 0.1))
			_prop(ball, leaf, Vector3(x, y + 5.5, z), Vector3(4, 3.5, 4))
		elif i < 270:
			_prop(ball, leaf, Vector3(x, y + 0.5, z), Vector3(1.8, 1.4, 1.8))
		else:
			_block(Vector3(x, y + 0.4, z), Vector3(3, 1.4, 2), Color(0.4, 0.4, 0.38))
	for i in 5:
		_hut(rng.randf_range(-45, 45), rng.randf_range(-45, 45))
	for i in 10:
		var x = rng.randf_range(-50, 50)
		var z = rng.randf_range(-50, 50)
		crates.append(_prop(BoxMesh.new(), _material(Color(0.55, 0.36, 0.12)), Vector3(x, _height(x, z) + 0.4, z), Vector3.ONE * 0.8))
	for side in [-SIZE, SIZE]:
		_block(Vector3(side, 0, 0), Vector3(1, 50, SIZE * 2), Color(0.2, 0.2, 0.2))
		_block(Vector3(0, 0, side), Vector3(SIZE * 2, 50, 1), Color(0.2, 0.2, 0.2))
	_sky()

func _hut(x, z):
	var y = _height(x, z)
	var wood = Color(0.33, 0.24, 0.15)
	_block(Vector3(x, y + 0.5, z - 3), Vector3(6, 5, 0.3), wood)
	for dx in [-3, 3]:
		_block(Vector3(x + dx, y + 0.5, z), Vector3(0.3, 5, 6), wood)
	for dx in [-2, 2]:
		_block(Vector3(x + dx, y + 0.5, z + 3), Vector3(2, 5, 0.3), wood)
	_block(Vector3(x, y + 3.1, z), Vector3(6.6, 0.3, 6.6), Color(0.22, 0.16, 0.12))

func _sky():
	var night = map_seed % 3 == 0
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	sun.light_energy = 0.12 if night else 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60
	add_child(sun)
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.03, 0.08) if night else Color(0.6, 0.7, 0.8)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.12, 0.14, 0.22) if night else Color(0.5, 0.5, 0.55)
	if map_seed % 4 == 0:
		env.fog_enabled = true
		env.fog_light_color = env.background_color
		env.fog_density = 0.01
	var world = WorldEnvironment.new()
	world.environment = env
	add_child(world)

func _rain():
	var drop = BoxMesh.new()
	drop.size = Vector3(0.01, 0.4, 0.01)
	drop.material = _material(Color(0.6, 0.65, 0.75))
	var p = CPUParticles3D.new()
	p.mesh = drop
	p.amount = 600
	p.lifetime = 0.7
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(18, 0.1, 18)
	p.gravity = Vector3(wind.x, -30, wind.z)
	p.position.y = 9
	me.add_child(p)

func _line(pos, size):
	var r = ColorRect.new()
	r.color = Color.BLACK
	r.position = pos
	r.size = size
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle.add_child(r)

# holdover marks for 100, 150 and 200 yards at the sniper's scope zoom
func _make_reticle(center):
	reticle.position = center
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle.visible = false
	ui.add_child(reticle)
	_line(Vector2(-200, -1), Vector2(400, 2))
	_line(Vector2(-1, -200), Vector2(2, 400))
	var half = get_viewport().get_visible_rect().size.y / 2
	for yards in [100, 150, 200]:
		var metres = yards * 0.9144
		var px = 9.8 * metres / (2.0 * 300.0 * 300.0) / tan(deg_to_rad(5.0)) * half
		_line(Vector2(-12, px), Vector2(24, 2))
		var l = Label.new()
		l.text = str(yards)
		l.position = Vector2(16, px - 8)
		l.add_theme_font_size_override("font_size", 10)
		reticle.add_child(l)

func _zoom():
	cam.fov = (10.0 if gun == 0 else 40.0) if scoped else 75.0
	reticle.visible = scoped and gun == 0

func _unhandled_input(e):
	if me and e is InputEventScreenTouch and e.pressed:
		var s = get_viewport().get_visible_rect().size
		if Rect2(s - Vector2(230, 520), Vector2(200, 120)).has_point(e.position):
			paint.rpc(_ground(me.position.x, me.position.z))
			return
		if Rect2(s - Vector2(230, 680), Vector2(200, 120)).has_point(e.position):
			gun = (gun + 1) % GUNS.size()
			_zoom()
			return
	super(e)
	if me:
		_zoom()

@rpc("any_peer", "call_remote", "reliable")
func paint(color):
	if other:
		other.get_node("Body").material_override.albedo_color = color

func _fire():
	if cooldown > 0 or ammo[gun] <= 0:
		return
	cooldown = GUNS[gun][2]
	ammo[gun] -= 1
	bullets.append({"pos": cam.global_position, "vel": -cam.global_basis.z * GUNS[gun][3], "damage": GUNS[gun][1], "age": 0.0})

func _physics_process(delta):
	super(delta)
	if me == null:
		return
	var space = get_world_3d().direct_space_state
	for b in bullets.duplicate():
		b.vel += (Vector3(0, -9.8, 0) + wind * 0.4) * delta
		var next = b.pos + b.vel * delta
		var query = PhysicsRayQueryParameters3D.create(b.pos, next)
		query.exclude = [me.get_rid()]
		var result = space.intersect_ray(query)
		b.pos = next
		b.age += delta
		if result and result.collider == other:
			damage.rpc(b.damage)
		if result or b.age > 3.0:
			bullets.erase(b)
	for i in crates.size():
		if crates[i] and crates[i].position.distance_to(me.position) < 2.0:
			ammo = [ammo[0] + 5, ammo[1] + 30, ammo[2] + 15]
			hp = 100
			taken.rpc(i)
	_score()

@rpc("any_peer", "call_local", "reliable")
func taken(i):
	if crates[i]:
		crates[i].queue_free()
		crates[i] = null

@rpc("any_peer", "call_remote", "reliable")
func damage(amount):
	hp -= amount
	if hp <= 0:
		deaths += 1
		hp = 100
		ammo = [10, 0, 30]
		me.position = _spawn(multiplayer.is_server())
		me.velocity = Vector3.ZERO
		scored.rpc()

@rpc("any_peer", "call_remote", "reliable")
func scored():
	kills += 1

func _score():
	var side = wind.dot(me.basis.x)
	var arrow = ">>" if side > 0 else "<<"
	info.text = "You %d  Friend %d   HP %d   %s %d   Crosswind %s %d mph" % [kills, deaths, hp, GUNS[gun][0], ammo[gun], arrow, roundi(abs(side) * 2.237)]
