extends "res://game.gd"

# host drops in first; up to 7 friends parachute in whenever they join

var others = {}
var scores = {}
var targets = []
var practice = 0
var chute = true
var canopy: MeshInstance3D
var my_color = Color(0.3, 0.33, 0.2)
var tip: Label
var ring: Panel
var dot: Panel

func _ready():
	add_child(ui)
	var s = get_viewport().get_visible_rect().size
	menu = VBoxContainer.new()
	menu.position = Vector2(s.x / 2 - 200, 100)
	ui.add_child(menu)
	var night = CheckButton.new()
	night.text = "Night"
	var wet = CheckButton.new()
	wet.text = "Rain"
	var ip = LineEdit.new()
	ip.placeholder_text = "Host's IP address"
	ip.custom_minimum_size = Vector2(400, 70)
	menu.add_child(night)
	menu.add_child(wet)
	menu.add_child(_button("START MATCH", func(): _begin(night.button_pressed, wet.button_pressed)))
	menu.add_child(ip)
	menu.add_child(_button("JOIN FRIEND", func(): _join(ip.text.strip_edges())))
	info = _label("SPUBG", Vector2(20, 16))
	tip = _label("Friends must be on the same Wi-Fi", Vector2(20, s.y - 50))
	multiplayer.peer_connected.connect(_on_peer)
	multiplayer.peer_disconnected.connect(_left)
	multiplayer.server_disconnected.connect(_restart)
	multiplayer.connection_failed.connect(_restart)

func _begin(night, wet):
	_host_party()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		var n = randi()
		while (n % 3 == 0) != night or (n % 4 == 0) != wet:
			n = randi()
		_enter(n)

func _host_party():
	var peer = ENetMultiplayerPeer.new()
	if peer.create_server(PORT, 7) != OK:
		info.text = "Could not start"
		return
	multiplayer.multiplayer_peer = peer
	var found = []
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			found.append(a)
	tip.text = "Friends join with: " + ", ".join(found)

func _on_peer(id):
	if multiplayer.is_server():
		var gone = []
		for i in crates.size():
			if crates[i] == null:
				gone.append(i)
		join_match.rpc_id(id, map_seed, gone, scores)

@rpc("authority", "call_remote", "reliable")
func join_match(new_seed, gone, table):
	scores = table
	tip.text = ""
	_enter(new_seed)
	for i in gone:
		taken(i)

func _left(id):
	if others.has(id):
		others[id].queue_free()
		others.erase(id)

func _drop_point():
	return Vector3(randf_range(-60, 60), 70, randf_range(-60, 60))

func _chute_on(node):
	var mesh = SphereMesh.new()
	mesh.radius = 1.8
	mesh.height = 1.8
	mesh.is_hemisphere = true
	var m = _material(Color(0.35, 0.4, 0.22))
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var c = MeshInstance3D.new()
	c.name = "Chute"
	c.mesh = mesh
	c.material_override = m
	c.position.y = 3.0
	node.add_child(c)
	return c

func _circle(pos, size, color):
	var p = Panel.new()
	var style = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(min(size.x, size.y) / 2))
	p.add_theme_stylebox_override("panel", style)
	p.position = pos
	p.size = size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(p)
	return p

func _enter(new_seed):
	map_seed = new_seed
	menu.hide()
	_build_map()
	me = _soldier(_drop_point())
	me.get_node("Body").hide()
	canopy = _chute_on(me)
	cam = Camera3D.new()
	cam.position.y = 0.7
	cam.far = 500
	me.add_child(cam)
	cam.current = true
	pitch = -0.5
	cam.rotation.x = pitch
	var s = get_viewport().get_visible_rect().size
	_make_reticle(s / 2)
	var names = ["FIRE", "SCOPE", "CAMO", "SWAP GUN"]
	for i in 4:
		var pos = s - Vector2(230, 200 + 160 * i)
		_circle(pos, Vector2(200, 120), Color(0.6, 0.15, 0.1, 0.5) if i == 0 else Color(0, 0, 0, 0.35))
		var l = _label(names[i], pos)
		l.size = Vector2(200, 120)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ring = _circle(Vector2.ZERO, Vector2(200, 200), Color(1, 1, 1, 0.15))
	dot = _circle(Vector2.ZERO, Vector2(80, 80), Color(1, 1, 1, 0.4))
	_label("+", s / 2 - Vector2(10, 22))
	if map_seed % 4 == 0:
		_rain()
	for i in 6:
		_block(Vector3.ZERO, Vector3(0.6, 1.7, 0.3), Color(0.8, 0.1, 0.05))
		targets.append(get_child(get_child_count() - 1))
		_move_target(targets[i])

func _move_target(t):
	var x = randf_range(-65, 65)
	var z = randf_range(-65, 65)
	t.position = Vector3(x, _height(x, z) + 0.8, z)

func _fire():
	if not chute:
		super()

func _unhandled_input(e):
	if me and e is InputEventScreenTouch and e.pressed:
		var s = get_viewport().get_visible_rect().size
		if Rect2(s - Vector2(230, 520), Vector2(200, 120)).has_point(e.position):
			my_color = _ground(me.position.x, me.position.z)
			return
	super(e)

func _physics_process(delta):
	if me == null:
		return
	cooldown -= delta
	var dir = me.basis * Vector3(move.x, 0, move.y)
	# push the stick all the way to run
	var speed = 8.0 if chute else (7.0 if move.length() > 0.95 else 3.5)
	me.velocity.x = dir.x * speed
	me.velocity.z = dir.z * speed
	me.velocity.y = -9.0 if chute else me.velocity.y - 20.0 * delta
	me.move_and_slide()
	if chute and me.is_on_floor():
		chute = false
	canopy.visible = chute
	ring.visible = move_id != -1
	dot.visible = ring.visible
	ring.position = move_start - ring.size / 2
	dot.position = move_start + move * 100.0 - dot.size / 2
	_fly_bullets(delta)
	for i in crates.size():
		if crates[i] and crates[i].position.distance_to(me.position) < 2.0:
			ammo = [ammo[0] + 5, ammo[1] + 30, ammo[2] + 15]
			hp = 100
			taken.rpc(i)
	if multiplayer.get_peers().size() > 0:
		move_player.rpc(me.position, me.rotation.y, my_color, chute)
	_score()

func _fly_bullets(delta):
	var space = get_world_3d().direct_space_state
	for b in bullets.duplicate():
		b.vel += (Vector3(0, -9.8, 0) + wind * 0.4) * delta
		var next = b.pos + b.vel * delta
		var query = PhysicsRayQueryParameters3D.create(b.pos, next)
		query.exclude = [me.get_rid()]
		var result = space.intersect_ray(query)
		b.pos = next
		b.age += delta
		if result:
			for id in others:
				if result.collider == others[id]:
					hurt.rpc_id(id, b.damage)
			if result.collider in targets:
				practice += 1
				_move_target(result.collider)
		if result or b.age > 3.0:
			bullets.erase(b)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func move_player(pos, yaw, color, flying):
	if me == null:
		return
	var id = multiplayer.get_remote_sender_id()
	if not others.has(id):
		others[id] = _soldier(pos)
		_chute_on(others[id])
	var p = others[id]
	p.position = pos
	p.rotation.y = yaw
	p.get_node("Body").material_override.albedo_color = color
	p.get_node("Chute").visible = flying

@rpc("any_peer", "call_remote", "reliable")
func hurt(amount):
	if chute and hp <= 0:
		return
	hp -= amount
	if hp <= 0:
		fell.rpc(multiplayer.get_remote_sender_id())
		hp = 100
		ammo = [10, 0, 30]
		chute = true
		me.position = _drop_point()
		me.velocity = Vector3.ZERO

@rpc("any_peer", "call_local", "reliable")
func fell(killer):
	var victim = multiplayer.get_remote_sender_id()
	if victim == 0:
		victim = multiplayer.get_unique_id()
	_tally(killer)[0] += 1
	_tally(victim)[1] += 1

func _tally(id):
	if not scores.has(id):
		scores[id] = [0, 0]
	return scores[id]

func _score():
	var side = wind.dot(me.basis.x)
	var text = "HP %d   %s: %d rounds   Wind %s %d mph   Targets %d" % [hp, GUNS[gun][0], ammo[gun], ">>" if side > 0 else "<<", roundi(abs(side) * 2.237), practice]
	if chute:
		text += "\nParachuting: push the left stick to steer"
	for id in scores:
		var who = "You" if id == multiplayer.get_unique_id() else "Player %d" % (id % 1000)
		text += "\n%s: %d kills, %d deaths" % [who, scores[id][0], scores[id][1]]
	info.text = text
