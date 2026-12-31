extends "res://arsenal.gd"

# live proximity voice, and walls or hills muffle everything you hear

var capture: AudioEffectCapture
var talking = false
var mic_label: Label
var voices = {}

# decibels lost to whatever stands between you and a sound
func _muffle(pos):
	var space = get_world_3d().direct_space_state
	var skip = [me.get_rid()]
	for id in others:
		skip.append(others[id].get_rid())
	var lost = 0.0
	for i in 3:
		var query = PhysicsRayQueryParameters3D.create(cam.global_position, pos)
		query.exclude = skip
		var result = space.intersect_ray(query)
		if not result or result.position.distance_to(pos) < 1.0:
			break
		var made = result.collider.get_meta("made", "dirt")
		lost += 5.0 if made in ["wood", "trunk"] else 10.0
		skip.append(result.rid)
	return lost

func _sound(which, pos, db, extra = 0.0):
	if cam == null:
		return
	# footsteps only carry about 100 feet
	if which == "step" and cam.global_position.distance_to(pos) > 30.0:
		return
	super(which, pos, db - _muffle(pos), extra)

func _enter(new_seed):
	super(new_seed)
	var s = get_viewport().get_visible_rect().size
	_circle(s - Vector2(460, 360), Vector2(200, 120), Color(0, 0, 0, 0.35))
	mic_label = _label("MIC OFF", s - Vector2(425, 320))

func _start_mic():
	OS.request_permissions()
	AudioServer.add_bus()
	var bus = AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, "Mic")
	capture = AudioEffectCapture.new()
	AudioServer.add_bus_effect(bus, capture)
	AudioServer.set_bus_mute(bus, true)
	var mic = AudioStreamPlayer.new()
	mic.stream = AudioStreamMicrophone.new()
	mic.bus = "Mic"
	add_child(mic)
	mic.play()

func _unhandled_input(e):
	if me and e is InputEventScreenTouch and e.pressed:
		var s = get_viewport().get_visible_rect().size
		if Rect2(s - Vector2(460, 360), Vector2(200, 120)).has_point(e.position):
			if capture == null:
				_start_mic()
			talking = not talking
			capture.clear_buffer()
			mic_label.text = "MIC ON" if talking else "MIC OFF"
			return
	super(e)

func _physics_process(delta):
	super(delta)
	if me == null or capture == null:
		return
	if not talking or multiplayer.get_peers().is_empty():
		capture.clear_buffer()
		return
	# shrink to 11 kHz mono before sending
	var step = AudioServer.get_mix_rate() / 11025.0
	while capture.get_frames_available() >= 1024:
		var frames = capture.get_buffer(1024)
		var data = PackedByteArray()
		data.resize(int(1024 / step) * 2)
		for i in int(1024 / step):
			data.encode_s16(i * 2, int(clamp(frames[int(i * step)].x, -1.0, 1.0) * 32000))
		speak.rpc(data)

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func speak(data):
	var id = multiplayer.get_remote_sender_id()
	if me == null or not others.has(id):
		return
	if not voices.has(id) or not is_instance_valid(voices[id]):
		var made = AudioStreamPlayer3D.new()
		var stream = AudioStreamGenerator.new()
		stream.mix_rate = 11025
		stream.buffer_length = 0.3
		made.stream = stream
		made.unit_size = 8.0
		# a raised voice carries about 150 feet
		made.max_distance = 45.0
		others[id].add_child(made)
		made.play()
		voices[id] = made
	var p = voices[id]
	p.volume_db = 6.0 - _muffle(others[id].position + Vector3(0, 0.7, 0))
	var playback = p.get_stream_playback()
	for i in data.size() / 2:
		var v = data.decode_s16(i * 2) / 32768.0
		playback.push_frame(Vector2(v, v))
