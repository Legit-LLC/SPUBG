extends "res://voice.gd"

const CAMOS = [Color(0, 0, 0, 0), Color(0.24, 0.36, 0.15), Color(0.55, 0.5, 0.26), Color(0.36, 0.27, 0.16)]
const LENGTHS = [1.0, 0.95, 0.75, 0.75, 0.7, 0.85, 0.6, 0.55, 0.5, 0.22, 0.25, 0.2, 0.12]
const WAITS = [0, 5, 15, 30]

var camo_pick: OptionButton
var ammo_pick: OptionButton
var view_pick: OptionButton
var wait_pick: OptionButton
var third = false
var wait_time = 0
var down = 0.0
var hand: Node3D
var shown = -1
var raised = 0.0
var kick = 0.0
var weapon_label: Label

func _option(items):
	var o = OptionButton.new()
	for item in items:
		o.add_item(item)
	menu.add_child(o)
	return o

func _ready():
	super()
	camo_pick = _option(["Camo: uniform", "Camo: woodland", "Camo: dry grass", "Camo: dirt"])
	ammo_pick = _option(["Ammo: standard", "Ammo: subsonic"])
	view_pick = _option(["View: first person", "View: third person"])
	wait_pick = _option(["Respawn: at once", "Respawn: 5 seconds", "Respawn: 15 seconds", "Respawn: 30 seconds"])
	var s = get_viewport().get_visible_rect().size
	var back = ColorRect.new()
	back.color = Color(0.08, 0.11, 0.07)
	back.size = s
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(back)
	ui.move_child(back, 0)
	var title = Label.new()
	title.text = "SPUBG"
	title.add_theme_font_size_override("font_size", 72)
	title.position = Vector2(s.x / 2 - 120, 40)
	back.add_child(title)
	info.text = ""
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	for c in menu.get_children():
		menu.remove_child(c)
		c.custom_minimum_size = Vector2(420, 68)
		grid.add_child(c)
	menu.add_child(grid)
	menu.position = Vector2(s.x / 2 - 428, 160)
	menu.visibility_changed.connect(func(): back.visible = menu.visible)
	multiplayer.peer_connected.connect(func(id):
		if multiplayer.is_server():
			rules.rpc_id(id, wait_time))

func _begin(night, wet):
	wait_time = WAITS[wait_pick.selected]
	super(night, wet)

@rpc("authority", "call_remote", "reliable")
func rules(seconds):
	wait_time = seconds

func _enter(new_seed):
	third = view_pick.selected == 1
	super(new_seed)
	subsonic = ammo_pick.selected == 1
	if camo_pick.selected > 0:
		my_color = CAMOS[camo_pick.selected]
	_dress(me, style)
	me.get_node("Body").material_override.albedo_color = my_color
	# take the setup buttons off the play screen
	var s = get_viewport().get_visible_rect().size
	for c in ui.get_children():
		if c is Control and (c.position in [s - Vector2(230, 520), s - Vector2(230, 680), s - Vector2(460, 200)] or (c is Label and c.text == "AMMO")):
			c.hide()
	weapon_label = _label("", Vector2(s.x / 2 - 150, s.y - 70))
	hand = Node3D.new()
	cam.add_child(hand)
	shown = -1

func _unhandled_input(e):
	if me and e is InputEventScreenTouch and e.pressed:
		var s = get_viewport().get_visible_rect().size
		# tap the weapon name to switch
		if Rect2(s.x / 2 - 160, s.y - 90, 320, 90).has_point(e.position):
			slot = (slot + 1) % loadout.size()
			gun = loadout[slot]
			_zoom()
			return
		for off in [Vector2(230, 520), Vector2(230, 680), Vector2(460, 200)]:
			if Rect2(s - off, Vector2(200, 120)).has_point(e.position):
				look_id = e.index
				return
	super(e)

func _box(parent, size, pos, color):
	var mesh = BoxMesh.new()
	mesh.size = size
	var n = MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = _material(color)
	n.position = pos
	parent.add_child(n)
	return n

func _build_gun():
	for c in hand.get_children():
		c.queue_free()
	shown = gun
	var reach = LENGTHS[gun]
	var steel = Color(0.09, 0.09, 0.1)
	var wood = Color(0.3, 0.18, 0.08)
	_box(hand, Vector3(0.05, 0.08, reach * 0.45), Vector3.ZERO, steel)
	_box(hand, Vector3(0.025, 0.025, reach * 0.55), Vector3(0, 0.02, -reach * 0.5), steel)
	_box(hand, Vector3(0.04, 0.13, 0.06), Vector3(0, -0.09, 0.05), steel)
	if reach > 0.45:
		_box(hand, Vector3(0.05, 0.1, 0.25), Vector3(0, -0.03, reach * 0.33), wood)
	if gun < 2:
		_box(hand, Vector3(0.05, 0.05, 0.28), Vector3(0, 0.09, 0), steel)
	_box(hand, Vector3(0.09, 0.09, 0.14), Vector3(0, -0.1, 0.08), Color(0.5, 0.38, 0.3))

func _fire():
	if down > 0:
		return
	var before = cooldown
	var old = cam.transform
	if third and not scoped:
		# shoot from the soldier toward what the crosshair is on
		var from = cam.global_position
		var target = from - cam.global_basis.z * 400.0
		var query = PhysicsRayQueryParameters3D.create(from, target)
		query.exclude = [me.get_rid()]
		var result = get_world_3d().direct_space_state.intersect_ray(query)
		if result:
			target = result.position
		cam.global_position = me.global_position + Vector3(0, 0.7, 0)
		cam.look_at(target)
	super()
	cam.transform = old
	if cooldown > before:
		raised = 2.0
		kick = 0.09

func _physics_process(delta):
	if me == null:
		return
	if down > 0:
		down -= delta
		if multiplayer.get_peers().size() > 0:
			move_player.rpc(Vector3(0, -100, 0), 0.0, my_color, false)
		info.text = "You're down. Dropping back in %d" % ceili(down)
		return
	super(delta)
	var outside = third and not scoped
	me.get_node("Body").visible = outside
	if outside:
		var head = me.global_position + Vector3(0, 0.7, 0)
		var want = me.to_global(Vector3(0.7, 1.3, 3.2))
		var query = PhysicsRayQueryParameters3D.create(head, want)
		query.exclude = [me.get_rid()]
		var result = get_world_3d().direct_space_state.intersect_ray(query)
		if result:
			want = result.position.lerp(head, 0.1)
		cam.global_position = want
	else:
		cam.position = Vector3(0, 0.7, 0)
	if shown != gun:
		_build_gun()
	raised -= delta
	kick = move_toward(kick, 0.0, delta * 0.6)
	var up = raised > 0
	var goal = Vector3(0.14, -0.17, -0.45) if up else Vector3(0.26, -0.34, -0.45)
	hand.position = hand.position.lerp(goal + Vector3(0, 0, kick), 0.3)
	hand.rotation.x = lerp(hand.rotation.x, kick if up else -0.55, 0.3)
	hand.visible = not third and not scoped
	weapon_label.text = "%s  (tap to switch)" % WEAPONS[gun][0]

@rpc("any_peer", "call_local", "reliable")
func fell(killer):
	super(killer)
	if multiplayer.get_remote_sender_id() in [0, multiplayer.get_unique_id()]:
		down = wait_time

func _chute_on(node):
	var c = super(node)
	for end in [Vector3(1.7, 0, 0), Vector3(-1.7, 0, 0), Vector3(0, 0, 1.7), Vector3(0, 0, -1.7)]:
		var start = Vector3(0, -2.4, 0)
		var line = _box(c, Vector3(0.025, start.distance_to(end), 0.025), (start + end) / 2, Color(0.1, 0.1, 0.1))
		line.basis = Basis(Quaternion(Vector3.UP, (end - start).normalized()))
	return c

@rpc("any_peer", "call_local", "unreliable")
func impact(pos, color):
	if me == null:
		return
	var bit = BoxMesh.new()
	bit.size = Vector3(0.035, 0.035, 0.035)
	var m = _material(color)
	if color.r > 0.9:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bit.material = m
	var p = CPUParticles3D.new()
	p.mesh = bit
	p.amount = 28
	p.lifetime = 0.6
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 75.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 6.0
	p.position = pos
	add_child(p)
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)
	var hole = SphereMesh.new()
	hole.radius = 0.06
	hole.height = 0.12
	var mark = _prop(hole, _material(Color(0.04, 0.03, 0.02)), pos, Vector3.ONE)
	get_tree().create_timer(20.0).timeout.connect(mark.queue_free)

# many small triangles make leaves and grass look ragged instead of solid
func _scatter(count, grass):
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in count:
		var at = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).limit_length(1.0) * 0.5
		var tip_at = at + Vector3(randf_range(-0.1, 0.1), randf_range(-0.05, 0.1), randf_range(-0.1, 0.1))
		var side = Vector3(randf_range(-0.07, 0.07), 0.02, randf_range(-0.07, 0.07))
		if grass:
			at = Vector3(randf_range(-0.2, 0.2), -0.22, randf_range(-0.2, 0.2))
			tip_at = at + Vector3(randf_range(-0.12, 0.12), randf_range(0.25, 0.6), randf_range(-0.12, 0.12))
			side = Vector3(0.025, 0, 0.012)
		var shade = randf_range(0.7, 1.25)
		st.set_color(Color(shade, shade, shade))
		st.set_normal(Vector3.UP)
		st.add_vertex(at - side)
		st.set_normal(Vector3.UP)
		st.add_vertex(tip_at)
		st.set_normal(Vector3.UP)
		st.add_vertex(at + side)
	return st.commit()

func _build_map():
	super()
	var tuft = _scatter(7, true)
	var leaves = _scatter(160, false)
	var leaf = _tinted()
	leaf.albedo_color = Color(0.17, 0.32, 0.12)
	leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
	for n in get_children():
		if n is MultiMeshInstance3D:
			n.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
			var mm = n.multimesh
			mm.mesh = tuft
			for i in mm.instance_count:
				var at = mm.get_instance_transform(i).origin
				mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, randf() * TAU), at))
		elif n is MeshInstance3D and n.mesh is SphereMesh:
			n.mesh = leaves
			n.material_override = leaf
			n.rotation.y = randf() * TAU
