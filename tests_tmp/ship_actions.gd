extends Node
## Gemi etkileşimleri: kapı 412 (bilek okut), kamarada kutu/çerçeve; her olaydan 0.5 ve 1.2 sn sonra kare.
var level
var out := OS.get_environment("OUT")
func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	Story.vars.clear(); Story.set_var("oyuncu_adi", "T")
	level = load("res://scenes/binis.tscn").instantiate()
	get_tree().root.add_child.call_deferred(level)
	_run.call_deferred()
func t(s): await get_tree().create_timer(s, true, false, true).timeout
func play_out(d):
	for k in 600:
		if d.active: break
		await get_tree().process_frame
	var i := 0
	while d.active and i < 3000:
		await get_tree().process_frame; i += 1
		if not d._waiting and not d._typing and i % 30 == 0:
			d._block_input = 0
			if d._choosing: d._pick(0)
			else: d._advance()
func _run():
	var d = level._dialog
	var n := [0]
	d.event_fired.connect(func(e, _a):
		if e in ["kamera", "gorev", "esya_al"]: return
		for dt in [0.5, 1.2]:
			get_tree().create_timer(dt, true, false, true).timeout.connect(func():
				get_viewport().get_texture().get_image().save_png("%s/sa_%02d_%s.png" % [out, n[0], e]); n[0] += 1)
		print("OLAY ", e, " sorun=", level.camera_problems()))
	while level._phase == "baslangic":
		await get_tree().process_frame
		if d.active and not d._waiting and Engine.get_process_frames() % 4 == 0:
			d._block_input = 0; d._finish_typing(); d._advance()
	level._arrive_deck8()
	await t(2.0)
	level._start_dialog(level._hot["kapi412"])
	await play_out(d)
	_debug_shot(level._z2["door_panel_point"].global_position)
	level._player.global_position = level.Z2 + Vector3(3.2, 0.1, 7.0)
	await t(2.5)
	level._start_dialog(level._hot["kutu"])
	await play_out(d)
	get_tree().quit()

func _debug_shot(target: Vector3) -> void:
	var pp: Vector3 = level._player.global_position
	var flat := Vector3(target.x, pp.y, target.z)
	var pd := pp - flat; pd.y = 0
	var a := flat + pd.normalized() * 0.2
	var b := pp
	var axis := b - a; axis.y = 0; axis = axis.normalized()
	var side := axis.cross(Vector3.UP).normalized()
	var space = level.get_world_3d().direct_space_state
	var sphere := SphereShape3D.new(); sphere.radius = 0.3
	var sq := PhysicsShapeQueryParameters3D.new(); sq.shape = sphere; sq.collision_mask = 1; sq.exclude = [level._player.get_rid()]
	print("DBG etkilesim=", level.camera_shots.get("etkilesim", "YOK"), " kamera=", level.get_viewport().get_camera_3d().global_position)
	print("DBG oyuncu=", pp, " hedef=", target, " a=", a)
	for sgn in [1.0, -1.0]:
		for sc in [1.0, 0.65, 0.5]:
			var cand: Vector3 = (a + b) / 2.0 + side * sgn * 2.5 * sc
			cand.y = pp.y + 1.55
			sq.transform = Transform3D(Basis(), cand)
			var inside: bool = not space.intersect_shape(sq, 1).is_empty()
			var dekor := false
			for box in level.visual_blockers():
				if box.grow(0.25).has_point(cand): dekor = true
			print("  aday sgn=%d sc=%.2f %s içeride=%s dekor=%s görüş_a=%s görüş_b=%s" % [sgn, sc, cand, inside, dekor, level.sight_blocked(cand, Vector3(a.x, pp.y + 0.9, a.z)), level.sight_blocked(cand, Vector3(b.x, pp.y + 0.9, b.z))])
