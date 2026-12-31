extends "res://party.gd"

# bullet materials, impacts, characters, shooting from the parachute

const CONCRETE = Color(0.62, 0.62, 0.6)
const CINDER = Color(0.55, 0.32, 0.25)
# name, uniform colour
const KITS = [["Scout", Color(0.22, 0.32, 0.16)], ["Marksman", Color(0.55, 0.47, 0.26)], ["Rifleman", Color(0.33, 0.34, 0.2)], ["Arctic", Color(0.9, 0.92, 0.95)]]

var style = 0
var kits = {}
var choice: OptionButton

func _ready():
	super()
	choice = OptionButton.new()
	choice.custom_minimum_size = Vector2(400, 70)
	for k in KITS:
		choice.add_item(k[0])
	menu.add_child(choice)
	menu.move_child(choice, 0)
	multiplayer.peer_connected.connect(func(id): kit.rpc_id(id, style))

func _enter(new_seed):
	style = choice.selected
	my_color = KITS[style][1]
	super(new_seed)
	# tell anyone already connected
	if multiplayer.get_peers().size() > 0:
		kit.rpc(style)

@rpc("any_peer", "call_remote", "reliable")
func kit(k):
	kits[multiplayer.get_remote_sender_id()] = k

@rpc("any_peer", "call_remote", "unreliable_ordered")
func move_player(pos, yaw, color, flying):
	super(pos, yaw, color, flying)
	var id = multiplayer.get_remote_sender_id()
	if others.has(id) and kits.has(id) and not others[id].has_meta("dressed"):
		_dress(others[id], kits[id])

func _part(parent, mesh, color, y):
	var n = MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = _material(color)
	n.position.y = y
	parent.add_child(n)

func _dress(soldier, k):
	soldier.set_meta("dressed", true)
	var body = soldier.get_node("Body")
	var head = SphereMesh.new()
	head.radius = 0.24
	head.height = 0.48
	_part(body, head, Color(0.5, 0.38, 0.3), 0.9)
	var hat = SphereMesh.new()
	hat.radius = 0.44 if k == 1 else 0.3
	hat.height = hat.radius
	hat.is_hemisphere = true
	_part(body, hat, KITS[k][1], 0.95)
	if k == 0:
		var brim = CylinderMesh.new()
		brim.top_radius = 0.42
		brim.bottom_radius = 0.42
		brim.height = 0.04
		_part(body, brim, KITS[k][1], 0.97)
	if k == 2:
		var vest = BoxMesh.new()
		vest.size = Vector3(0.85, 0.55, 0.85)
		_part(body, vest, Color(0.18, 0.2, 0.14), 0.15)

func _block(pos, size, color):
	super(pos, size, color)
	var made = "concrete"
	if color == Color(0.4, 0.4, 0.38):
		made = "rock"
	elif color == Color(0.23, 0.18, 0.1):
		made = "trunk"
	elif color == Color(0.33, 0.24, 0.15) or color == Color(0.22, 0.16, 0.12):
		made = "wood"
	elif color == CINDER:
		made = "block"
	get_child(get_child_count() - 1).set_meta("made", made)

func _build_map():
	super()
	var rng = RandomNumberGenerator.new()
	rng.seed = map_seed + 2
	for i in 16:
		var x = rng.randf_range(-50, 50)
		var z = rng.randf_range(-50, 50)
		var size = Vector3(5, 2.4, 0.3) if i % 4 < 2 else Vector3(0.3, 2.4, 5)
		_block(Vector3(x, _height(x, z) + 0.7, z), size, CONCRETE if i % 2 == 0 else CINDER)

func _fire():
	if cooldown > 0 or ammo[gun] <= 0:
		return
	cooldown = GUNS[gun][2]
	ammo[gun] -= 1
	bullets.append({"pos": cam.global_position, "vel": -cam.global_basis.z * GUNS[gun][3], "damage": GUNS[gun][1], "age": 0.0})

func _fly_bullets(delta):
	var space = get_world_3d().direct_space_state
	for b in bullets.duplicate():
		b.vel += (Vector3(0, -9.8, 0) + wind * 0.4) * delta
		var next = b.pos + b.vel * delta
		var query = PhysicsRayQueryParameters3D.create(b.pos, next)
		query.exclude = [me.get_rid()]
		var result = space.intersect_ray(query)
		b.age += delta
		var spent = b.age > 3.0
		if result:
			spent = _strike(b, result)
		else:
			b.pos = next
		if spent:
			bullets.erase(b)

# returns true when the bullet is finished
func _strike(b, result):
	var thing = result.collider
	for id in others:
		if thing == others[id]:
			hurt.rpc_id(id, roundi(b.damage))
			impact.rpc(result.position, Color(0.6, 0.05, 0.05))
			return true
	if thing in targets:
		practice += 1
		_move_target(thing)
		return true
	var made = thing.get_meta("made", "dirt")
	var dir = b.vel.normalized()
	var glancing = abs(dir.dot(result.normal)) < 0.35
	if glancing and made in ["rock", "concrete", "trunk"]:
		impact.rpc(result.position, Color(1.0, 0.8, 0.3))
		b.vel = b.vel.bounce(result.normal) * 0.5
		b.damage *= 0.5
		b.pos = result.position + result.normal * 0.05
	elif made in ["wood", "block"]:
		impact.rpc(result.position, Color(0.75, 0.6, 0.4))
		var keep = 0.7 if made == "wood" else 0.5
		b.vel = b.vel.rotated(Vector3.UP, randf_range(-0.04, 0.04)) * keep
		b.vel.y += randf_range(-4.0, 4.0)
		b.damage *= keep
		# a ray that starts inside a box ignores it, so this exits the far side
		b.pos = result.position + dir * 0.05
	else:
		impact.rpc(result.position, Color(0.5, 0.45, 0.35))
		return true
	return b.damage < 5

@rpc("any_peer", "call_local", "unreliable")
func impact(pos, color):
	if me == null:
		return
	var puff = SphereMesh.new()
	puff.radius = 0.15
	puff.height = 0.3
	var n = _prop(puff, _material(color), pos, Vector3.ONE)
	get_tree().create_timer(0.25).timeout.connect(n.queue_free)
