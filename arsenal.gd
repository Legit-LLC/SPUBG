extends "res://combat.gd"

# weapons, sound that travels at the speed of sound, grenades, propane tanks

# name, kind, damage, delay, speed (m/s), rounds, automatic
const WEAPONS = [
	["M24 sniper", "gun", 100, 1.5, 790.0, 20, false],
	["Hunting rifle", "gun", 85, 1.2, 820.0, 20, false],
	["AR-15", "gun", 34, 0.18, 940.0, 90, false],
	["M16", "gun", 34, 0.09, 950.0, 90, true],
	["AK-47", "gun", 40, 0.1, 715.0, 90, true],
	["FAL", "gun", 50, 0.25, 840.0, 60, false],
	["Thompson .45", "gun", 28, 0.085, 285.0, 120, true],
	["Crossbow", "silent", 90, 2.5, 110.0, 12, false],
	["Bow", "silent", 60, 1.0, 70.0, 20, false],
	["1911", "gun", 35, 0.25, 255.0, 35, false],
	["Knife", "blade", 40, 0.6, 0.0, 1, false],
	["Throwing knife", "silent", 60, 0.9, 20.0, 4, false],
	["Frag grenade", "grenade", 120, 1.5, 18.0, 3, false]]

var slot = 0
var loadout = [0, 9, 10, 11, 12]
var mags = []
var subsonic = false
var fire_id = -1
var primary: OptionButton
var tanks = []
var nades = []
var sounds = {}
var walked = {}

func _ready():
	super()
	primary = OptionButton.new()
	primary.custom_minimum_size = Vector2(400, 70)
	for i in 9:
		primary.add_item(WEAPONS[i][0])
	menu.add_child(primary)
	menu.move_child(primary, 1)
	sounds = {"rifle": _wave(0.5, 9.0, 0.5), "pistol": _wave(0.3, 14.0, 0.7), "crack": _wave(0.08, 60.0, 1.0), "boom": _wave(1.4, 3.0, 0.08), "step": _wave(0.12, 35.0, 0.15), "twang": _wave(0.15, 25.0, 0.3)}
	multiplayer.peer_connected.connect(_tell_tanks)

func _wave(length, fade, sharp):
	var count = int(22050 * length)
	var data = PackedByteArray()
	data.resize(count * 2)
	var last = 0.0
	for i in count:
		last = lerp(last, randf_range(-1.0, 1.0), sharp)
		data.encode_s16(i * 2, int(clamp(last * exp(-fade * i / 22050.0) * 1.6, -1.0, 1.0) * 32000))
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	wav.data = data
	return wav

# sound arrives late by distance / 343 metres per second
func _sound(which, pos, db, extra = 0.0):
	if cam == null:
		return
	var wait = extra + cam.global_position.distance_to(pos) / 343.0
	get_tree().create_timer(max(wait, 0.001)).timeout.connect(func():
		var p = AudioStreamPlayer3D.new()
		p.stream = sounds[which]
		p.unit_size = 25.0
		p.volume_db = db
		p.position = pos
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play())

func _refill():
	mags = []
	for w in WEAPONS:
		mags.append(w[5])

func _enter(new_seed):
	loadout[0] = primary.selected
	slot = 0
	gun = loadout[0]
	_refill()
	super(new_seed)
	var s = get_viewport().get_visible_rect().size
	_circle(s - Vector2(460, 200), Vector2(200, 120), Color(0, 0, 0, 0.35))
	_label("AMMO", s - Vector2(410, 160))

func _build_map():
	super()
	var rng = RandomNumberGenerator.new()
	rng.seed = map_seed + 3
	tanks = []
	for i in 8:
		var x = rng.randf_range(-50, 50)
		var z = rng.randf_range(-50, 50)
		_block(Vector3(x, _height(x, z) + 0.6, z), Vector3(0.7, 1.3, 0.7), Color(0.85, 0.35, 0.05))
		tanks.append(get_child(get_child_count() - 1))

func _make_reticle(center):
	reticle.position = center
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle.visible = false
	ui.add_child(reticle)
	_line(Vector2(-200, -1), Vector2(400, 2))
	_line(Vector2(-1, -200), Vector2(2, 400))
	var half = get_viewport().get_visible_rect().size.y / 2
	for yards in [200, 350, 500]:
		var metres = yards * 0.9144
		var px = 9.8 * metres / (2.0 * 790.0 * 790.0) / tan(deg_to_rad(2.0)) * half
		_line(Vector2(-10, px), Vector2(20, 1))
		var l = Label.new()
		l.text = str(yards)
		l.position = Vector2(14, px - 7)
		l.add_theme_font_size_override("font_size", 9)
		reticle.add_child(l)

func _zoom():
	cam.fov = (4.0 if gun == 0 else 40.0) if scoped else 75.0
	reticle.visible = scoped and gun == 0

func _unhandled_input(e):
	if me and e is InputEventScreenTouch:
		var s = get_viewport().get_visible_rect().size
		if not e.pressed and e.index == fire_id:
			fire_id = -1
		elif e.pressed and Rect2(s - Vector2(230, 200), Vector2(200, 120)).has_point(e.position):
			fire_id = e.index
			_fire()
			return
		elif e.pressed and Rect2(s - Vector2(230, 680), Vector2(200, 120)).has_point(e.position):
			slot = (slot + 1) % loadout.size()
			gun = loadout[slot]
			_zoom()
			return
		elif e.pressed and Rect2(s - Vector2(460, 200), Vector2(200, 120)).has_point(e.position):
			subsonic = not subsonic
			return
	super(e)

func _fire():
	var w = WEAPONS[gun]
	if cooldown > 0 or mags[gun] <= 0:
		return
	cooldown = w[3]
	var aim = -cam.global_basis.z
	var from = cam.global_position
	if w[1] == "blade":
		_stab(from, aim, w[2])
		return
	mags[gun] -= 1
	if w[1] == "grenade":
		nades.append({"pos": from + aim, "vel": aim * w[4] + Vector3(0, 4, 0), "fuse": 3.0})
		return
	var speed = w[4]
	var damage = w[2]
	if subsonic and w[1] == "gun":
		speed = min(speed, 320.0)
		damage = damage * 0.8
	bullets.append({"pos": from, "vel": aim * speed, "damage": damage, "age": 0.0})
	var noise_name = "twang" if w[1] == "silent" else ("pistol" if gun == 9 or gun == 6 else "rifle")
	shot.rpc(from, aim, noise_name, speed)

func _stab(from, aim, damage):
	var query = PhysicsRayQueryParameters3D.create(from, from + aim * 2.2)
	query.exclude = [me.get_rid()]
	var result = get_world_3d().direct_space_state.intersect_ray(query)
	for id in others:
		if result and result.collider == others[id]:
			# from behind is a silent takedown
			var behind = me.basis.z.dot(others[id].basis.z) > 0.5
			hurt.rpc_id(id, 100 if behind else damage)

@rpc("any_peer", "call_local", "unreliable")
func shot(from, aim, which, speed):
	if cam == null:
		return
	var mine = multiplayer.get_remote_sender_id() in [0, multiplayer.get_unique_id()]
	var quiet = which == "twang" or speed <= 320.0
	_sound(which, from, -10.0 if quiet else 6.0)
	if not quiet:
		_flash(from + aim * 1.2, 0.12)
		# echo off the hills
		_sound(which, from, -10.0, 0.45)
	if not mine and speed > 343.0:
		var along = max((cam.global_position - from).dot(aim), 0.0)
		var near = from + aim * along
		if near.distance_to(cam.global_position) < 10.0:
			_sound("crack", near, 8.0, along / speed)

func _flash(pos, radius):
	var ball = SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2
	var m = _material(Color(1.0, 0.6, 0.15))
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var n = _prop(ball, m, pos, Vector3.ONE)
	get_tree().create_timer(0.08 + radius * 0.1).timeout.connect(n.queue_free)

func _physics_process(delta):
	super(delta)
	if me == null:
		return
	if fire_id != -1 and WEAPONS[gun][6]:
		_fire()
	for g in nades.duplicate():
		g.fuse -= delta
		g.vel.y -= 9.8 * delta
		var next = g.pos + g.vel * delta
		var result = get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(g.pos, next))
		if result:
			g.vel = g.vel.bounce(result.normal) * 0.4
		else:
			g.pos = next
		if g.fuse <= 0:
			nades.erase(g)
			boom.rpc(g.pos)
	if not chute:
		_steps(0, me.position)
	for id in others:
		_steps(id, others[id].position)

func _steps(id, pos):
	if not walked.has(id) or walked[id].distance_to(pos) > 10.0:
		walked[id] = pos
	elif walked[id].distance_to(pos) > 1.8:
		walked[id] = pos
		_sound("step", pos, -12.0)

@rpc("any_peer", "call_local", "reliable")
func boom(pos):
	if me == null:
		return
	_flash(pos, 2.5)
	_sound("boom", pos, 12.0)
	var reach = me.position.distance_to(pos)
	if reach < 9.0:
		hp -= roundi(130.0 * (1.0 - reach / 9.0))
		if hp <= 0:
			var who = multiplayer.get_remote_sender_id()
			fell.rpc(who if who != 0 else multiplayer.get_unique_id())
			hp = 100
			_refill()
			chute = true
			me.position = _drop_point()

func _strike(b, result):
	var i = tanks.find(result.collider)
	if i != -1:
		burst.rpc(i)
		return true
	return super(b, result)

@rpc("any_peer", "call_local", "reliable")
func burst(i):
	if i >= tanks.size() or tanks[i] == null:
		return
	var pos = tanks[i].position
	tanks[i].queue_free()
	tanks[i] = null
	if multiplayer.get_remote_sender_id() in [0, multiplayer.get_unique_id()]:
		boom.rpc(pos)

func _tell_tanks(id):
	if multiplayer.is_server():
		for i in tanks.size():
			if tanks[i] == null:
				burst.rpc_id(id, i)

@rpc("any_peer", "call_remote", "reliable")
func hurt(amount):
	var was = chute
	var before = hp
	super(amount)
	if before - amount <= 0 and (chute or was):
		_refill()

@rpc("any_peer", "call_local", "reliable")
func taken(i):
	super(i)
	if me and multiplayer.get_remote_sender_id() in [0, multiplayer.get_unique_id()]:
		_refill()

func _score():
	var side = wind.dot(me.basis.x)
	var text = "HP %d   %s: %d   %s   Wind %s %d mph" % [hp, WEAPONS[gun][0], mags[gun], "Subsonic" if subsonic else "Standard", ">>" if side > 0 else "<<", roundi(abs(side) * 2.237)]
	if chute:
		text += "\nParachuting: push the left stick to steer"
	for id in scores:
		var who = "You" if id == multiplayer.get_unique_id() else "Player %d" % (id % 1000)
		text += "\n%s: %d kills, %d deaths" % [who, scores[id][0], scores[id][1]]
	info.text = text
