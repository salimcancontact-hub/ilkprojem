extends GameLevel
## "Seçim Gecesi" — oyunun başlangıcı. Dünya, 2526.
## Akış: açılış -> Ada'nın araması -> sokak (ipuçları, Deniz Arman, muhafız)
##       -> isyan (QTE) -> ara sokak: Deniz Arman'la yüzleşme -> kart -> kalkış -> "Devam edecek"

const DLG := "res://dialogs/onsoz.dlg"
const MENU_SCENE := "res://scenes/boot.tscn"
const NEXT_SCENE := "res://scenes/binis.tscn"

@onready var _arman: Npc = $Npcs/Arman
@onready var _guard: Npc = $Npcs/Muhafiz
@onready var _card: Npc = $Card
@onready var _crowd: Node3D = $Crowd
@onready var _alley: Area3D = $AlleyTrigger
@onready var _alarm: Node3D = $AlarmLights
@onready var _blast: OmniLight3D = $BlastLight

## Deniz Arman'ın ara sokakta beklediği yer
const ALLEY_SPOT := Vector3(16.2, -0.15, 10.6)

var _phase: String = "giris"
var _arman_card: Node3D
var _water: Node3D
var _cutter: Node3D
var _offer: Node3D
var _show_point: Node3D
var _radio: Node3D
var _radio_reach: bool = false
var _trembling: bool = false
var _alarm_tweens: Array[Tween] = []
## Konteynerin arkası (ceset buraya sürüklenir)
const HIDE_SPOT := Vector3(22.4, -0.15, 13.6)


func _ready() -> void:
	super()
	Story.reset()
	# İki gündür doğru dürüst yemek ve su yok
	Story.change_need("aclik", 68.0)
	Story.change_need("susuzluk", 74.0)
	Story.change_need("yorgunluk", 42.0)
	camera_shots = {
		"kalabalik": [Vector3(2.6, 2.1, 59.2), Vector3(-0.8, 1.2, 50.0)],
		"muhafiz": [Vector3(-0.9, 1.75, 55.6), Vector3(0.2, 1.55, 58.6)],
		"arman": [Vector3(-0.6, 3.0, 52.4), Vector3(1.8, 0.3, 55.0)],
		"evren_yakin": [Vector3(0.7, 1.62, -4.7), Vector3(-0.05, 1.38, -6.0)],
		"arama": [Vector3(0.9, 1.1, -4.7), Vector3(-0.05, 1.14, -5.75)],
		"sokak_genis": [Vector3(13.2, 2.4, 6.4), Vector3(15.6, 1.1, 10.6)],
		"arman_yerde": [Vector3(13.6, 2.6, 12.2), Vector3(16.0, 0.2, 10.4)],
		"surukle": [Vector3(19.0, 2.8, 17.0), Vector3(19.5, 0.4, 11.8)],
		# İpuçlarına yakın bakış (mobilde yazılar okunabilsin)
		"yakin_not": [Vector3(3.09, 1.6, 9.98), Vector3(3.752, 1.56, 10.215), true],
		"yakin_grafiti": [Vector3(2.4, 2.1, 21.0), Vector3(8.85, 2.1, 21.0), true],
		"yakin_liste": [Vector3(-5.5, 2.1, 53.6), Vector3(-5.5, 2.0, 57.8), true],
		"yakin_ilan": [Vector3(-4.6, 1.6, 2.0), Vector3(-8.85, 1.55, 2.0), true],
		"yakin_terminal": [Vector3(3.6, 1.75, 52.6), Vector3(3.6, 1.6, 56.0), true],
	}
	# Muhafızın elinde şok copu
	_guard.model.attach(Props.baton(), "hand_r", Vector3(0, 0.02, 0.03), Vector3(0, 0, 0))
	# Deniz Arman kartını elinde tutuyor
	_arman_card = Props.card()
	_arman.model.attach(_arman_card, "hand_r", Vector3(0, 0.08, 0.03), Vector3(0.3, 0, 0))
	_card.visible = false
	_card.interactable = false
	_alley.monitoring = false
	for person: Node3D in _crowd.get_children():
		person.add_to_group("extras")
	_alley.body_entered.connect(_on_alley_entered)
	for l: Light3D in _alarm.get_children():
		l.light_energy = 0.0
	_blast.light_energy = 0.0
	_dialog.fade_to(1.0, 0.0)
	await get_tree().process_frame
	_prewarm()
	ResourceLoader.load_threaded_request(NEXT_SCENE)
	await play_dialog(DLG, "giris")
	# Başlık kartı ve kararmanın açılması bitmeden aramaya geçme
	if _dialog._title_tween and _dialog._title_tween.is_running():
		await _dialog._title_tween.finished
	await _dialog.fade_to(0.0, 1.2)
	_player.face_point(Vector3(0, 0, 60))
	await play_dialog(DLG, "ada_arama")
	_phase = "sokak"


func _on_story_event(event_name: String, _args: PackedStringArray) -> void:
	match event_name:
		"isyan":
			keep_world_running()
			_start_riot()
		"arman_dustu":
			_arman.visible = true
			_arman.position = _free_ground_spot()
			_arman.rotation = Vector3(0, 2.4, 0)
			_arman.get_node("Visual").rotation = Vector3.ZERO
			_arman.model.hold_last_frame("Death01")
			_arman.model.reach("r", _arman.model.bone_marker("spine_03"), 0.4)
			# Oyuncu ile yerdeki Arman'ı birlikte gösteren yan açı (Arman'ın yatan bedeninin ortasına göre)
			# (bekleme yok: hemen ardından gelen "@olay kamera arman" bu açıyı kullanır)
			var a := _arman.model.bone_position("spine_02")
			a.y = _arman.global_position.y
			var pp := _player.global_position
			var dir := pp - a
			dir.y = 0
			dir = dir.normalized()
			var right := dir.cross(Vector3.UP).normalized()
			var mid := (a + pp) / 2.0
			# TWD yan çekim: yerdeki Arman ve ayaktaki oyuncu birlikte, göz hizasına yakın (tepeden değil)
			camera_shots["arman"] = two_shot(a, pp, 3.8, 1.9, 0.55, [_arman.get_rid(), _guard.get_rid()], 0.35, 1.8)
		"arman_kos":
			_arman_waits_to_run = false
		"arman_kalkti":
			_lifting = false
			if _lift_point and _dialog.runner.current_node == "arman_kalkti":
				# Kalkarken eli onun elinde kalır
				_player.model.reach("r", _arman.model.bone_marker("hand_r"), 0.3)
			_arman_waits_to_run = _dialog.runner.current_node == "arman_kalkti"
			_arman_escape()
			if _dialog.runner.current_node == "arman_kalkti":
				# Bileğinden tutup ayağa çeker: el, Arman kalkarken onun elinde kalır
				_player.model.play("Idle", 0.5)
				await get_tree().create_timer(1.3, true, false, true).timeout
			_player.model.release_all(0.3)
			_player.model.play("Idle", 0.2)
		"kaldir_hazirlik":
			# Kalabalığı yararak yanına yürür (ışınlanma yok), göğsünün yanında çömelir;
			# ikisinin sağ eli aradaki noktada buluşur. QTE'de dokundukça bu nokta yukarı çekilir.
			var chest := _arman.model.bone_position("spine_03")
			var from := _player.global_position - chest
			from.y = 0
			from = from.normalized()
			var stand := chest + from * 0.8
			stand.y = _player.global_position.y
			_player.face_point(stand)
			_player.model.play("Walk", 0.15)
			var twk := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			twk.tween_property(_player, "global_position", stand, clampf(_player.global_position.distance_to(stand) / 1.8, 0.3, 1.6))
			await twk.finished
			_player.face_point(chest)
			_player.model.play("Crouch_Idle", 0.2)
			var meet := chest + from * 0.38
			meet.y = chest.y + 0.18
			_lift_point = _point(meet)
			_lift_base = meet.y
			_player.model.reach("r", _lift_point, 0.4)
			_arman.model.reach("r", _lift_point, 0.5)
			_lifting = true
		# --- Su şişesi
		"su_cikar":
			_water = Props.water_bottle()
			_arman.model.attach(_water, "hand_l", Vector3(0, 0.07, 0.04))
			_offer = _point((_arman.global_position + _player.global_position) / 2.0 + Vector3(0, 1.15, 0))
			_arman.model.reach("l", _offer, 0.6)
		"su_al":
			_player.model.reach("r", _offer, 0.45)
			await get_tree().create_timer(0.5, true, false, true).timeout
			if _water:
				_arman.model.detach(_water)
				_player.model.attach(_water, "hand_r", Vector3(0, 0.07, 0.04))
			_arman.model.release("l", 0.5)
			_player.model.release("r", 0.6)
		"su_ic":
			if _water:
				action_shot(30.0, 1.4)
				await drink_sequence(_water)
			Story.change_need("susuzluk", -40.0)
		"cantaya_koy":
			# Şişeyi sırttaki çantaya koyar: el omuzun arkasına gider, şişe kaybolur
			if _water:
				action_shot(75.0, 1.5)  # yandan: el omzun arkasındaki çantaya gider
				var bag := Node3D.new()
				_player.get_node("Visual").add_child(bag)
				bag.position = Vector3(0.22, 1.15, 0.22)
				_player.model.reach("r", bag, 0.45)
				await get_tree().create_timer(0.55, true, false, true).timeout
				_player.model.detach(_water)
				_water.queue_free()
				_water = null
				_player.model.release("r", 0.4)
				bag.queue_free()
		"su_geri":
			_arman.model.release("l", 0.5)
			await get_tree().create_timer(0.6, true, false, true).timeout
			if _water:
				_arman.model.detach(_water)
				_water.queue_free()
				_water = null
		# --- Kaynak kesicisi ve ölüm
		"muhafiz_yaklas":
			# Muhafız kapıdan sana doğru yürür (boğuşmaya ışınlanma yok); kamera ikisini yandan çeker
			var g_pos := _guard.global_position
			var p_pos := _player.global_position
			var dir := p_pos - g_pos
			dir.y = 0
			var dist := dir.length()
			dir = dir.normalized()
			var stop := p_pos - dir * 0.9
			stop.y = g_pos.y
			_guard.face_point(p_pos)
			_player.face_point(g_pos)
			_player.model.play("Idle", 0.2)
			var mid := (stop + p_pos) / 2.0
			var right := dir.cross(Vector3.UP).normalized()
			camera_shots["yaklas"] = [mid + right * 2.8 + Vector3(0, 1.6, 0) - dir * 0.6, mid + Vector3(0, 1.1, 0)]
			_set_camera("yaklas")
			if dist > 1.0:
				_guard.model.play("Walk", 0.15)
				var twg := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
				twg.tween_property(_guard, "global_position", stop, clampf((dist - 0.9) / 1.6, 0.4, 1.2))
				twg.tween_callback(func() -> void: _guard.model.play("Idle_Shield", 0.2))
		"cop_kaldir":
			# Muhafız copu kaldırıp sana savurur, sonra yakana yapışır
			_guard.model.play_once("Melee_Hook", "Idle_Shield", 0.1)
		"el_kaydi":
			# Tuttuğun bilek elinden kayar, kalabalık onu çeker
			_lifting = false
			_arman.model.release("r", 0.3)
			_player.model.release("r", 0.25)
			_player.model.play("Idle", 0.2)
			var away := (_arman.global_position - _player.global_position)
			away.y = 0
			create_tween().tween_property(_arman, "global_position", _arman.global_position + away.normalized() * 1.4, 0.6)
		"kac":
			# Arkasını dönüp kalabalığın içine koşar (kamera onu izler)
			_player.model.release_all(0.2)
			var dir := (_player.global_position - _arman.global_position)
			dir.y = 0
			dir = dir.normalized()
			var run_to := _player.global_position + dir * 4.5
			var side := dir.cross(Vector3.UP).normalized()
			camera_shots["kacis"] = [_player.global_position + side * 3.5 - dir * 1.5 + Vector3(0, 2.0, 0), run_to + Vector3(0, 1.0, 0)]
			_set_camera("kacis")
			_player.face_point(run_to)
			_player.model.play("Sprint", 0.15)
			var tw2 := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tw2.tween_property(_player, "global_position", run_to, 1.3)
			tw2.tween_callback(func() -> void: _player.model.play("Idle", 0.2))
		"kart_goster":
			_show_point = _point((_arman.global_position + _player.global_position) / 2.0 + Vector3(0, 1.25, 0))
			_arman.model.reach("r", _show_point, 0.5)
		"kart_geri":
			_arman.model.release("r", 0.6)
		"kart_gogus":
			_arman.model.reach("r", _arman.model.bone_marker("spine_03"), 0.5)
		"geri_cekil":
			var back := (_arman.global_position - _player.global_position)
			back.y = 0
			back = back.normalized() * 0.7
			_arman.model.play("Walk", 0.15, -0.9)
			var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tw.tween_property(_arman, "global_position", _arman.global_position + back, 0.7)
			tw.tween_callback(func() -> void: _arman.model.play("Idle", 0.2))
			_player.model.release("r", 0.4)
		"karta_uzan":
			if _arman_card:
				_player.model.reach("r", _arman_card, 0.45)
		"bilek_tut":
			_arman.model.release("r", 0.2)
			var head := _player.head_position()
			var ah := _arman.model.bone_position("hand_l")
			_cut_far = ah.lerp(_arman.head_position(), 0.2)
			_cut_near = head.lerp(ah, 0.25)
			_cut_point = _point(_cut_far.lerp(_cut_near, 0.5))
			_arman.model.reach("l", _cut_point, 0.3)
			_wrist_fight = true
			_player.model.reach("r", _arman.model.bone_marker("hand_l"), 0.3)
			_player.model.reach("l", _arman.model.bone_marker("lowerarm_l"), 0.3)
		"bilek_birak":
			_wrist_fight = false
			_arman.model.release("l", 0.3)
			_player.model.release_all(0.2)
		"telsize_uzan":
			_radio_reach = true
		"cirpinma":
			_struggle_twitch()
		"muhafiz_sendele":
			# İtilen muhafız iki adım geri sendeler, yüzü açıkta
			var back := _guard.global_position - _player.global_position
			back.y = 0
			_guard.model.play_once("Hit_Chest", "Idle_Shield", 0.1)
			var tws := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tws.tween_property(_guard, "global_position", _guard.global_position + back.normalized() * 0.5, 0.4)
		"kesici_savur":
			# Kesiciyi kaldırıp savurur: QTE aynı anda ağır çekimde başlar (yazı yok)
			_arman.face_point(_player.global_position)
			_arman.model.play_once("Melee_Hook", "Idle", 0.05)
			shake(0.08, 0.3)
		"torpido_al":
			await _glovebox_pickup()
		"muhafiza_atil":
			# Yumruk mesafesine atılır
			var gp := _guard.global_position
			var to := gp - _player.global_position
			to.y = 0
			var stand := gp - to.normalized() * 0.75
			stand.y = _player.global_position.y
			_player.face_point(gp)
			_guard.face_point(_player.global_position)
			# Yumruk ve düşüş: ikisi birlikte yandan (muhafız kadrajın dışında kalmaz)
			camera_shots["yumruk"] = two_shot(gp, stand, 3.0, 1.6, 0.95, [_guard.get_rid()], 1.8, 1.8)
			_set_camera("yumruk")
			var twa := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			twa.tween_property(_player, "global_position", stand, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		"ustune_cik":
			await _mount_arman()
		"isirdi":
			_smother = false
			_player.model.release_all(0.15)
			shake(0.2, 0.3)
			var rd := _arman.model.ragdoll
			if rd and rd.bone("Head"):
				rd.bone("Head").apply_central_impulse(Vector3(randf_range(-1, 1), 1.5, randf_range(-1, 1)))
			var twb := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			twb.tween_property(_player.get_node("Visual"), "rotation:x", 0.0, 0.25)
		"yumruk_yuze":
			await _punch_face(2)
		"eller_titrer":
			# Ellerinde onun kanı
			if not _hands_bloody:
				_hands_bloody = true
				_player.model.attach(Props.hand_blood(), "hand_r", Vector3(0, 0, 0.0))
				_player.model.attach(Props.hand_blood(), "hand_l", Vector3(0, 0, 0.0))
			_trembling_hands()
		"kesici_cebe":
			# Kesiciyle öldürdüyse alet sahne bittikten sonra çantaya girer (bildirim öldürme anında çıkmaz)
			if Story.get_var("arman_olum", "") == "kesici" and not Story.has_item("kesici"):
				_on_dialog_event("esya_al", PackedStringArray(["kesici"]))
		"eller_birak":
			_trembling = false
			_player.model.release_all(0.6)
		"kesici_cek":
			if _radio == null:
				_radio = Props.radio()
				_arman.model.attach(_radio, "spine_03", Vector3(0.12, 0.05, -0.13), Vector3(0, 0, 0))
			_cutter = Props.cutter()
			_arman.model.attach(_cutter, "hand_l", Vector3(0, 0.05, 0.06), Vector3(-1.2, 0, 0))
			_arman.model.play_once("Interact", "Idle")
			# İkisi birden kadrajda: kesicinin savrulduğu an görünsün
			var a := _arman.global_position
			var pp := _player.global_position
			var dir := a - pp
			dir.y = 0
			dir = dir.normalized()
			var right := dir.cross(Vector3.UP).normalized()
			var mid := (a + pp) / 2.0
			# Kesiciyle üstüne yürür: savuruş oyuncuya yetişecek mesafeye gelir
			var a2 := pp + dir * 1.35
			a2.y = a.y
			if a.distance_to(a2) > 0.2:
				_arman.model.play("Walk", 0.15)
				var twa := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
				twa.tween_property(_arman, "global_position", a2, 0.7)
				twa.tween_callback(func() -> void: _arman.model.play("Idle", 0.2))
			_arman.face_point(pp)
			# Oyuncunun omzunun arkasından Arman'a: ikisinin arasındaki boşluk (sokak duvarlarına girmez)
			camera_shots["kesici_yan"] = [pp - dir * 1.6 + right * 0.7 + Vector3(0, 1.7, 0), a2 + Vector3(0, 1.1, 0), true]
			_set_camera("kesici_yan")
		"kesici_dus":
			if _cutter:
				_arman.model.detach(_cutter, self)
				var land := _arman.global_position + Vector3(-0.9, 0.0, 1.1)
				land.y = -0.12
				var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
				tw.tween_property(_cutter, "global_position", land, 0.45).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
				tw.tween_property(_cutter, "rotation", Vector3(PI / 2, 1.2, 0), 0.45)
		"kesici_al":
			if _cutter:
				var cdir := _player.global_position - _cutter.global_position
				cdir.y = 0
				await _walk_clear(_cutter.global_position + cdir.normalized() * 0.6, _cutter.global_position)
				_player.model.play("Crouch_Idle", 0.25)
				_player.model.reach("r", _cutter, 0.5)
				await get_tree().create_timer(0.7, true, false, true).timeout
				_player.model.attach(_cutter, "hand_r", Vector3(0, 0.05, 0.06), Vector3(-1.2, 0, 0))
				_player.model.release("r", 0.5)
				var light: OmniLight3D = _cutter.get_node("Uc/Isik")
				light.light_energy = 4.0
		"oldur_cok":
			# Başının yanında diz çöker (gövdenin üstüne değil); kamera bedenin karşı tarafından ikisini çeker
			var neck := _arman.model.body_point("Head")
			var head := neck
			var hp := head.global_position
			var along := _arman.model.body_position("spine_03") - hp
			along.y = 0
			along = along.normalized()
			var perp := along.cross(Vector3.UP).normalized()
			var to_pl := _player.global_position - hp
			if perp.dot(to_pl) < 0:
				perp = -perp
			var kneel := hp + perp * 0.5 - along * 0.05
			kneel.y = _player.global_position.y
			await _walk_clear(kneel, hp, 1.8)
			camera_shots["oldurme_yakin"] = [hp - perp * 1.6 + along * 0.7 + Vector3(0, 1.15, 0), hp + perp * 0.25 + Vector3(0, 0.3, 0), true]
			# Dizlerinin üstüne çöker ve öne eğilir: omuzlar yere yakın, eller yerdeki başa yetişir
			_player.model.hold_pose("Fixing_Kneeling", 0.45)
			var vis: Node3D = _player.get_node("Visual")
			var twl := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			twl.tween_property(vis, "rotation:x", -0.3, 0.5).set_trans(Tween.TRANS_SINE)
			if _cutter and _cutter.get_parent() is BoneAttachment3D:
				# Kesici sağ elde boynuna, sol el göğsüne bastırır
				_player.model.reach("r", neck, 0.6)
				_player.model.reach("l", _arman.model.body_point("spine_03"), 0.6)
				_blood_after(0.7, neck, 30)
			else:
				# Avuçlar ağzına
				_player.model.reach("r", head, 0.6)
				_player.model.reach("l", head, 0.6)
		"arman_oldu":
			_player.model.release_all(0.3)
			# Başın altında yavaşça büyüyen kan gölü
			if _arman.model.ragdoll and _arman.model.ragdoll.bone("Head"):
				var hp: Vector3 = _arman.model.ragdoll.bone("Head").global_position
				Props.blood_pool(self, Vector3(hp.x, -0.146, hp.z), 0.5, 7.0)
			_player.model.unlock_pose()
			var tw_up := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tw_up.tween_property(_player.get_node("Visual"), "rotation:x", 0.0, 0.8)
			if _arman.model.ragdoll == null:
				_arman.get_node("CollisionShape3D").disabled = true
				_arman.model.go_ragdoll()
			_radio_reach = false
			# Kart onun elinde kalır; inceleme noktası kartın olduğu yere taşınır
			_card.get_node("CardMesh").visible = false
			_card.get_node("CardLight").visible = false
			_card.visible = true
			_player.model.play("Idle", 0.3)
			if _cutter and _cutter.get_parent() is BoneAttachment3D:
				_player.model.detach(_cutter)
				_cutter.queue_free()  # çantaya girdi
				_cutter = null
			await get_tree().create_timer(1.2, true, false, true).timeout
			if _arman_card:
				var at := _arman_card.global_position
				_card.global_position = Vector3(at.x, -0.15, at.z)
		"kart_al":
			# Kartı ölü adamın parmaklarının arasından alır
			var target: Node3D = _arman_card if _arman_card else _card
			var tdir := _player.global_position - target.global_position
			tdir.y = 0
			await _walk_clear(target.global_position + tdir.normalized() * 0.6, target.global_position)
			# Yandan alçak çekim: çömelen oyuncu ve parmaklarındaki kart birlikte görünür
			camera_shots["kart_al"] = two_shot(target.global_position, _player.global_position, 2.7, 1.4, 0.35, [_arman.get_rid()], 0.15, 1.2)
			_set_camera("kart_al")
			_player.model.play("Crouch_Idle", 0.25)
			_player.model.reach("r", target, 0.6)
			await get_tree().create_timer(0.8, true, false, true).timeout
			_card.interactable = false
			if _arman_card:
				_arman.model.detach(_arman_card)
				_player.model.attach(_arman_card, "hand_r", Vector3(0, 0.08, 0.03), Vector3(0.3, 0, 0))
			_player.model.release("r", 0.5)
			await get_tree().create_timer(0.7, true, false, true).timeout
			_player.model.play("Idle", 0.4)
			await get_tree().create_timer(1.0, true, false, true).timeout
			if _arman_card:
				_player.model.detach(_arman_card)
				_arman_card.queue_free()  # cebine
				_arman_card = null
		"ceset_surukle":
			_drag_body()
		"uzaklas":
			var away := _player.global_position + Vector3(-3.5, 0, -1.0)
			_player.face_point(away)
			_player.model.play("Walk", 0.2)
			var tw2 := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tw2.tween_property(_player, "global_position", away, 2.4)
			tw2.tween_callback(func() -> void: _player.model.play("Idle", 0.3))
		"arman_yerde":
			# Başını betona vurarak düşer: fizik iskeleti
			_arman.get_node("CollisionShape3D").disabled = true
			var fall := (_arman.global_position - _player.global_position)
			fall.y = 0
			_arman.model.play("Hit_Knockback", 0.05)
			# Düşüşü yandan gören açı: ikisi de kadrajda (oyuncu önünü kapatmasın)
			var fdir := fall.normalized()
			var side := fdir.cross(Vector3.UP).normalized()
			var mid := (_arman.global_position + _player.global_position) / 2.0 + fdir * 0.6
			camera_shots["dusus"] = [mid + side * 3.2 + Vector3(0, 1.6, 0), mid + Vector3(0, 0.6, 0)]
			_set_camera("dusus")
			await get_tree().create_timer(0.2, true, false, true).timeout
			_arman.model.go_ragdoll("spine_03", fall.normalized() * 16.0 + Vector3(0, 3, 0))
			# Yere düştükten sonra karar anı açısı yerdeki bedene göre kurulur
			await get_tree().create_timer(1.0, true, false, true).timeout
			var body: Vector3 = _arman.model.ragdoll.bone("spine_03").global_position
			var to_p := _player.global_position - body
			to_p.y = 0
			var side2 := to_p.normalized().cross(Vector3.UP).normalized()
			# Hedef yerin biraz altında: yerdeki beden kadrajın üst yarısında kalır, yazı kutusu kapatmaz
			# Yerdeki beden ve ayaktaki oyuncu birlikte, ekranın ortasında (seçim anında yazı üstte, seçenekler altta)
			camera_shots["arman_yerde"] = [body + side2 * 4.4 - to_p.normalized() * 0.6 + Vector3(0, 1.9, 0), body.lerp(_player.global_position, 0.45) + Vector3(0, 0.2, 0), true]
		"telefon":
			_start_call()
		"telefon_kapat":
			_end_call()
		"final":
			_final()
		"sise_at":
			_throw_bottle()
		"sise_kacti":
			_bottle_miss()
		"sise_carpti":
			_bottle_hit()
		"muhafiz_dustu":
			_guard.model.play("Hit_Knockback", 0.05)
			var gh := _guard.head_position()
			Props.blood_burst(self, gh, (_guard.global_position - _player.global_position) + Vector3(0, 0.8, 0), 12)
			var push := (_guard.global_position - _player.global_position)
			push.y = 0
			_guard.get_node("CollisionShape3D").disabled = true
			await get_tree().create_timer(0.25).timeout
			# Yumruğun etkisiyle fizik iskeletine bırak: savrulur ve yerde kalır
			_guard.model.go_ragdoll("spine_03", push.normalized() * 55.0 + Vector3(0, 8, 0))


## Arman'ın yere düşeceği, duba/bariyer/varil içinde olmayan boş bir nokta (oyuncunun 2-3 m ötesi).
func _free_ground_spot() -> Vector3:
	var space := get_world_3d().direct_space_state
	var base := _player.global_position
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.2, 0.5, 2.2)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1
	q.exclude = [_arman.get_rid(), _player.get_rid(), _guard.get_rid()]
	for r in [2.6, 3.2, 2.2, 3.8]:
		for k in 12:
			var ang: float = k * TAU / 12.0 + 0.6
			var p: Vector3 = base + Vector3(sin(ang), 0, cos(ang)) * r
			p.y = -0.15
			q.transform = Transform3D(Basis(), p + Vector3(0, 0.55, 0))
			if space.intersect_shape(q, 1).is_empty():
				return p
	return Vector3(1.8, -0.15, 55.0)


## Oyuncuyu bir noktanın yanına (aradaki mesafe kadar) yerleştirip ona baktırır.
func _beside(point: Vector3, distance: float) -> void:
	var from := _player.global_position - point
	from.y = 0
	if from.length() < 0.01:
		from = Vector3(-1, 0, 0)
	var pos := point + from.normalized() * distance
	pos.y = _player.global_position.y
	_player.global_position = pos
	_player.face_point(point)


## Cesedi konteynerin arkasına sürükleme ara sahnesi (gerçek fizik):
## oyuncu çömelip bileklerinden tutar ve geri geri yürür; ceset ragdoll olarak sürüklenir.
var _drag_grips: Array = []
var _drag_cam_offset := Vector3.ZERO


func _drag_body() -> void:
	busy += 1  # sahne bitmeden (kararmadan) sürükleme tamamlanır
	var rd := _arman.model.ragdoll
	if rd == null:
		_arman.model.go_ragdoll()
		rd = _arman.model.ragdoll
	var hands := (rd.bone("hand_l").global_position + rd.bone("hand_r").global_position) / 2.0
	var dir := (HIDE_SPOT - hands)
	dir.y = 0
	dir = dir.normalized()
	# Kamera yandan
	var mid := (hands + HIDE_SPOT) / 2.0
	var side := dir.cross(Vector3.UP).normalized()
	if (mid + side).distance_to(Vector3(19.0, 0, 18.0)) > (mid - side).distance_to(Vector3(19.0, 0, 18.0)):
		side = -side
	# Oyuncu ellerin önünde, cesede dönük. Yürürken: oyuncu ve ceset birlikte
	var start := hands + dir * 0.55
	start.y = _player.global_position.y
	camera_shots["surukle_yol"] = two_shot(hands, _player.global_position, 3.4, 1.7, 0.6, [], 0.3, 1.8)
	_set_camera("surukle_yol")
	await _walk_clear(start, hands, 1.6)
	# Sürükleme açısı: yandan, geri geri yürüyüşü izler
	camera_shots["surukle"] = [mid + side * 3.8 + Vector3(0, 1.7, 0), mid + Vector3(0, 0.35, 0)]
	_set_camera("surukle")
	if _cam_tween:
		_cam_tween.kill()
	_drag_cam_offset = side * 3.4 + Vector3(0, 1.5, 0)
	var grip_l := Node3D.new()
	var grip_r := Node3D.new()
	_player.get_node("Visual").add_child(grip_l)
	_player.get_node("Visual").add_child(grip_r)
	grip_l.position = Vector3(-0.13, 0.38, -0.42)
	grip_r.position = Vector3(0.13, 0.38, -0.42)
	_drag_grips = [grip_l, grip_r]
	# 1) Eğilip bileklerinden yakalar
	_player.model.play("Crouch_Idle", 0.2)
	_player.model.reach("l", _arman.model.body_point("hand_r"), 0.4)
	_player.model.reach("r", _arman.model.body_point("hand_l"), 0.4)
	await get_tree().create_timer(0.7, true, false, true).timeout
	# 2) Doğrulur: bilekler bel hizasına kalkar, gövde yükün tersine hafif geriye yaslanır (TWD: ayakta,
	#    yüzü cesede dönük, geri geri çekerek yürür; çömelerek/oturarak değil)
	var vis: Node3D = _player.get_node("Visual")
	_player.model.play("Idle", 0.25)
	# Eller artık doğrudan tutuş noktalarında; cesedin bilekleri de oraya çekilir (el ele, boşluksuz)
	_player.model.reach("l", grip_l, 0.3)
	_player.model.reach("r", grip_r, 0.3)
	var up := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	# Tutuş kolun yetişebildiği yerde (omuzdan ~0,58 m): bel hizası, 42 cm önde
	up.tween_property(grip_l, "position", Vector3(-0.14, 0.95, -0.42), 0.5)
	up.tween_property(grip_r, "position", Vector3(0.14, 0.95, -0.42), 0.5)
	up.tween_property(vis, "rotation:x", -0.1, 0.5)  # hafif öne eğik, yükü çeker
	await up.finished
	# 3) Geri geri yürür (yürüyüş animasyonu tersten, adım hızı yer değiştirmeyle uyumlu)
	var travel := HIDE_SPOT - hands
	travel.y = 0
	var dur := maxf(travel.length() / 0.85, 2.5)
	_player.model.play("Walk", 0.2, -0.75)
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_player, "global_position", _player.global_position + travel, dur)
	_blood_trail(rd, dur)
	await tw.finished
	# 4) Bırakır: bilekleri yere indirip doğrulur
	_player.model.play("Crouch_Idle", 0.3)
	var down := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	down.tween_property(grip_l, "position", Vector3(-0.15, 0.3, -0.5), 0.45)
	down.tween_property(grip_r, "position", Vector3(0.15, 0.3, -0.5), 0.45)
	down.tween_property(vis, "rotation:x", 0.0, 0.45)
	await down.finished
	_drag_grips = []
	_drag_cam_offset = Vector3.ZERO
	_player.model.release_all(0.4)
	_player.model.play("Idle", 0.4)
	await get_tree().create_timer(0.6, true, false, true).timeout
	# Ceset konteynerin arkasında yatmaya devam eder (gizlenmez); oyuncu artık ona takılmaz
	for b in rd.bones.values():
		(b as PhysicalBone3D).collision_layer = 0
	grip_l.queue_free()
	grip_r.queue_free()
	Story.set_var("ceset_yeri", "konteyner")
	busy -= 1


## Boğulurken/susturulurken bedenin son çırpınışları (fizik darbeleri, giderek azalır).
func _struggle_twitch() -> void:
	await get_tree().create_timer(0.4, true, false, true).timeout
	var rd := _arman.model.ragdoll
	if rd == null:
		return
	for k in 10:
		var power := (1.0 - k / 10.0) * 3.5
		for b in ["calf_l", "calf_r", "foot_l", "hand_l", "lowerarm_l"]:
			if randf() < 0.6 and rd.bone(b):
				rd.bone(b).apply_central_impulse(Vector3(randf_range(-1, 1), randf_range(0.3, 1.0), randf_range(-1, 1)) * power)
		await get_tree().create_timer(0.14, true, false, true).timeout


## Öldürdükten sonra: eller göz hizasında, titreyerek.
func _trembling_hands() -> void:
	var vis: Node3D = _player.get_node("Visual")
	var hl := Node3D.new()
	var hr := Node3D.new()
	vis.add_child(hl)
	vis.add_child(hr)
	var base_l := Vector3(-0.12, 1.32, -0.32)
	var base_r := Vector3(0.12, 1.32, -0.32)
	hl.position = base_l
	hr.position = base_r
	_player.model.play("Idle", 0.3)
	_player.model.reach("l", hl, 0.6)
	_player.model.reach("r", hr, 0.6)
	var head := _player.head_position()
	var fwd := -vis.global_basis.z
	var side := vis.global_basis.x
	camera_shots["eller"] = [head + fwd * 1.15 + side * 0.4 + Vector3(0, -0.05, 0), head + fwd * 0.2 + Vector3(0, -0.12, 0)]
	_set_camera("eller")
	_trembling = true
	while _trembling:
		var j := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.012
		hl.position = base_l + j
		hr.position = base_r - j * 0.8
		await get_tree().create_timer(0.05, true, false, true).timeout
	hl.queue_free()
	hr.queue_free()


func _physics_process(_delta: float) -> void:
	# Yerdeki adamın eli telsize uzanır (fizik iskeleti)
	if _radio_reach and _radio and _arman.model.ragdoll:
		_arman.model.ragdoll.pull("hand_l", _radio.global_position + Vector3(0, 0.03, 0), 6.0, 1.2)
	if _drag_grips.size() == 2 and _arman.model.ragdoll:
		var rd := _arman.model.ragdoll
		var gl: Vector3 = (_drag_grips[0] as Node3D).global_position
		var gr: Vector3 = (_drag_grips[1] as Node3D).global_position
		# Oyuncunun bileği IK ile tam tutma noktasında; avucu ~8 cm ileride (cesede doğru).
		# Arman'ın bilek eklemi oraya çekilir: el ele kavrama.
		var fwd := -(_player.get_node("Visual") as Node3D).global_basis.z
		rd.pull("hand_l", gr + fwd * 0.04, 14.0, 4.0, true)
		rd.pull("hand_r", gl + fwd * 0.04, 14.0, 4.0, true)
		# Göğüs kolların arkasından gelir (kollar gergin, sırt yerde)
		var back := -(_player.get_node("Visual") as Node3D).global_basis.z
		var chest := (gl + gr) / 2.0 + back * 0.42
		chest.y = 0.4  # bileklerinden yukarı çekilen bedenin omuzları yerden kalkar, kalça yerde sürünür
		rd.pull("spine_03", chest, 8.0, 3.0)
		# Kamera yandan izler
		if _drag_cam_offset != Vector3.ZERO:
			var focus := (rd.bone("pelvis").global_position + _player.global_position) / 2.0
			_dialog_cam.global_position = _dialog_cam.global_position.lerp(focus + _drag_cam_offset, 0.08)
			_dialog_cam.look_at(focus + Vector3(0, 0.3, 0), Vector3.UP)


## Yerde yatan beden (fizik iskeleti) yürüme engelidir: oyuncu üstüne basmaz, yanından dolaşır.
func walk_obstacles() -> Array[Vector3]:
	var out: Array[Vector3] = []
	var rd := _arman.model.ragdoll if _arman and _arman.model else null
	if rd and rd.simulator and rd.simulator.active:
		for bn in ["Head", "spine_02", "pelvis", "thigh_l", "thigh_r", "calf_l", "calf_r", "foot_l", "foot_r"]:
			var bone: PhysicalBone3D = rd.bone(bn)
			if bone:
				out.append(bone.global_position)
	return out


func _walk_clear(to: Vector3, look_at_point: Vector3 = Vector3.INF, speed: float = 1.5) -> void:
	await walk_to(to, look_at_point, speed)


## Kaydırma QTE'sinde kaçılan tehlike: havadaki şişe ya da kesiciyi savuran Deniz.
func _qte_threat() -> Vector3:
	if _bottle and is_instance_valid(_bottle):
		return _guard.global_position.lerp(_player.global_position, 0.4)
	if _arman and _arman.visible:
		return _arman.global_position
	return Vector3.INF


## Dünyada sabit bir hedef noktası (IK için).
func _point(at: Vector3) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	n.global_position = at
	return n


# --- Gölgelendirici ön ısıtma --------------------------------------------------

## Mobil ekran kartları bir nesneyi ilk çizdiklerinde gölgelendiricisini derler ve oyun
## bir anlığına donar. Ekran siyahken sahnede sonradan çıkacak her şey kameranın önünde
## birkaç kare çizdirilir, böylece derleme oyun sırasında değil şimdi yapılır.
func _prewarm() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var holder := Node3D.new()
	add_child(holder)
	holder.global_transform = cam.global_transform.translated_local(Vector3(0, 0, -2.0))
	var items: Array[Node3D] = [Props.card(), Props.water_bottle(), Props.cutter(), Props.baton(),
		Props.radio(), Props.energy_bar(), Props.phone()]
	var x := -0.6
	for it in items:
		holder.add_child(it)
		it.position = Vector3(x, 0, 0)
		x += 0.2
	var holo := HoloCall.new()
	holo.caller_scene = load("res://scenes/characters/ada_model.tscn")
	holder.add_child(holo)
	holo.position = Vector3(0.6, 0, 0)
	var fire: Node3D = load("res://scenes/props/fire_barrel.tscn").instantiate()
	holder.add_child(fire)
	var bottle := _make_bottle()
	holder.add_child(bottle)
	Props.blood_burst(holder, holder.global_position, Vector3.UP, 6)
	Props.blood_pool(holder, holder.global_position + Vector3(0, -0.5, 0), 0.3, 0.1)
	for k in 3:
		var sm := MeshInstance3D.new()
		sm.mesh = BoxMesh.new()
		sm.material_override = Props.smear_material(k)
		holder.add_child(sm)
		sm.position = Vector3(0.2 * k, -0.4, 0.2)
		sm.scale = Vector3.ONE * 0.1
	var hb := Props.hand_blood()
	holder.add_child(hb)
	bottle.position = Vector3(-0.3, 0.3, 0)
	_dialog._qte.prewarm()
	fire.position = Vector3(0, -1.2, -1.0)
	_shatter(holder.global_position + holder.global_basis * Vector3(0.3, 0.2, 0))
	for k in 6:
		await get_tree().process_frame
	holder.queue_free()
	# İsyan anını önceden çiz (alarm ışıkları yanık, kalabalık koşuyor): o an telefonda takılma olmasın
	var saved := cam.global_transform
	var shot: Array = camera_shots["kalabalik"]
	cam.global_transform = Transform3D(Basis.looking_at((shot[1] - shot[0]).normalized()), shot[0])
	for l: Light3D in _alarm.get_children():
		l.light_energy = 4.0
	_blast.light_energy = 4.0
	var prev := {}
	for person: CharacterModel in _crowd.get_children():
		prev[person] = person.current_animation()
		person.play("Sprint", 0.0)
	for k in 5:
		await get_tree().process_frame
	for l: Light3D in _alarm.get_children():
		l.light_energy = 0.0
	_blast.light_energy = 0.0
	for person: CharacterModel in prev:
		person.play(prev[person] if prev[person] != "" else "Idle", 0.0)
	cam.global_transform = saved


# --- Görüntülü arama ---------------------------------------------------------

var _phone: Node3D
var _holo: HoloCall
var _phone_hand: Node3D


## Telefonu göğüs hizasında tutar (el IK ile telefona gider), üstünde Ada'nın hologramı.
func _start_call() -> void:
	_player.face_point(Vector3(0, 0, 60))
	_player.model.play("Idle", 0.3)
	var vis: Node3D = _player.get_node("Visual")
	_phone = Props.phone()
	vis.add_child(_phone)
	_phone.position = Vector3(0.14, 1.3, -0.36)
	_phone.rotation = Vector3(deg_to_rad(-55), 0, 0)  # ekran yüzüne dönük
	_phone_hand = Node3D.new()
	_phone.add_child(_phone_hand)
	_phone_hand.position = Vector3(0.0, -0.04, 0.02)
	var elbow := Node3D.new()
	elbow.name = "Dirsek"
	vis.add_child(elbow)
	elbow.position = Vector3(0.38, 1.0, 0.0)
	_player.model.reach("r", _phone_hand, 0.5, elbow)
	_holo = HoloCall.new()
	_holo.caller_scene = load("res://scenes/characters/ada_model.tscn")
	_holo.caller_name = "ADA"
	_phone.add_child(_holo)
	_holo.position = Vector3(0, 0.08, 0.02)
	_holo.rotation = Vector3(deg_to_rad(55), 0, 0)
	var glow := OmniLight3D.new()
	glow.name = "PhoneGlow"
	glow.light_color = Color(0.55, 0.8, 1.0)
	glow.light_energy = 1.4
	glow.omni_range = 1.2
	glow.position = Vector3(0.0, 0.05, -0.1)
	_phone.add_child(glow)
	_dialog.speaker_changed.connect(_on_call_speaker)


func _on_call_speaker(id: String) -> void:
	if _holo:
		_holo.set_talking(id == "ADA")


func _end_call() -> void:
	if _dialog.speaker_changed.is_connected(_on_call_speaker):
		_dialog.speaker_changed.disconnect(_on_call_speaker)
	_player.model.release("r", 0.5)
	await get_tree().create_timer(0.5, true, false, true).timeout
	if _phone:
		_phone.queue_free()
		_phone = null
		_holo = null
	var e := _player.get_node_or_null("Visual/Dirsek")
	if e:
		e.queue_free()
	_player.model.play("Idle", 0.4)


# --- Şişe ------------------------------------------------------------------

var _bottle: MeshInstance3D
var _bottle_tween: Tween


func _throw_bottle() -> void:
	_bottle = _make_bottle()
	add_child(_bottle)
	var head := _player.head_position()
	var from := head + Vector3(-3.0, 2.6, -9.0)
	_bottle.global_position = from
	# Oyuncunun omzunun arkasından şişenin geldiği yöne bakan yakın açı (TWD): tehlike görünsün
	var d := (from - head).normalized()
	var side := d.cross(Vector3.UP).normalized()
	camera_shots["sise_gelis"] = [head - d * 1.5 + side * 0.75 + Vector3(0, 0.25, 0), head + d * 3.0, true]
	_set_camera("sise_gelis")
	_bottle_tween = create_tween().set_parallel(true)
	_bottle_tween.tween_property(_bottle, "global_position", head + Vector3(0, 0.05, 0), 2.2)
	_bottle_tween.tween_property(_bottle, "rotation", Vector3(TAU * 3.0, 0, TAU), 2.2)


## Fırlatılan cam şişe (parlak, arkasında iz bırakır).
func _make_bottle() -> MeshInstance3D:
	var bottle := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.025
	mesh.bottom_radius = 0.045
	mesh.height = 0.28
	bottle.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.55, 0.3)
	mat.emission_enabled = true
	mat.emission = Color(0.15, 0.35, 0.15)
	mat.emission = Color(0.4, 0.9, 0.45)
	mat.emission_energy_multiplier = 2.5
	bottle.material_override = mat
	bottle.scale = Vector3.ONE * 1.8
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.6, 1.0, 0.6)
	glow.light_energy = 1.5
	glow.omni_range = 2.0
	bottle.add_child(glow)
	var trail := CPUParticles3D.new()
	var dot := SphereMesh.new()
	dot.radius = 0.03
	dot.height = 0.06
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = Color(0.7, 1.0, 0.7, 0.8)
	tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dot.material = tm
	trail.mesh = dot
	trail.amount = 24
	trail.lifetime = 0.35
	trail.local_coords = false
	trail.gravity = Vector3.ZERO
	trail.initial_velocity_min = 0.0
	trail.initial_velocity_max = 0.1
	trail.scale_amount_min = 0.6
	bottle.add_child(trail)
	return bottle


func _bottle_miss() -> void:
	if _bottle == null:
		return
	if _bottle_tween:
		_bottle_tween.kill()
	var target := _guard.head_position()
	# İkisini yandan gören açı: şişe oyuncunun yanından geçip muhafızın kaskında patlar
	var a := _player.global_position
	var b := _guard.global_position
	var dir := (b - a)
	dir.y = 0
	dir = dir.normalized()
	var mid := (a + b) / 2.0
	var right := dir.cross(Vector3.UP).normalized()
	camera_shots["sise_yan"] = [mid + right * 3.6 + Vector3(0, 1.7, 0), mid + Vector3(0, 1.3, 0)]
	_set_camera("sise_yan")
	_bottle.global_position = _player.head_position() + Vector3(0, 0.25, 0) - dir * 0.6
	var tw := create_tween()
	tw.tween_property(_bottle, "global_position", target, 0.5)
	tw.tween_callback(func() -> void:
		_shatter(_bottle.global_position)
		_guard.model.play_once("Hit_Head", "Idle_Shield"))


func _bottle_hit() -> void:
	if _bottle == null:
		return
	if _bottle_tween:
		_bottle_tween.kill()
	_shatter(_player.head_position())
	Props.blood_burst(self, _player.head_position(), Vector3(0.3, 0.6, 0.3), 20)
	var ph := _player.global_position
	Props.blood_splatter(self, Vector3(ph.x, -0.147, ph.z), 4, 0.5)


## Cam kırıkları
func _shatter(at: Vector3) -> void:
	if _bottle:
		_bottle.queue_free()
		_bottle = null
	var p := CPUParticles3D.new()
	var shard := BoxMesh.new()
	shard.size = Vector3(0.03, 0.005, 0.02)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.85, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(0.3, 0.6, 0.35)
	shard.material = mat
	p.mesh = shard
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 24
	p.lifetime = 0.9
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.5
	p.gravity = Vector3(0, -9.8, 0)
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)


# --- İsyan -----------------------------------------------------------------

func _start_riot() -> void:
	# Kalabalığın kaçışı her oynayışta aynı (TWD: sahne hep aynı kurulur; kamera önüne biri girmez)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2526
	if _phase != "sokak":
		return
	_phase = "isyan"
	shake(0.06, 1.2)
	for npc: Npc in get_tree().get_nodes_in_group("npcs"):
		if npc != _card:
			npc.interactable = false
	refresh_interactions()
	_guard.model.play("Idle_Shield", 0.2)

	# Alarm ışıkları yanıp söner
	for l: OmniLight3D in _alarm.get_children():
		var tw := create_tween().set_loops()
		_alarm_tweens.append(tw)
		tw.tween_property(l, "light_energy", 4.0, 0.35)
		tw.tween_property(l, "light_energy", 0.3, 0.35)

	# Kalabalık dağılır
	var i := 0
	for person: Node3D in _crowd.get_children():
		var away := Vector3(rng.randf_range(-7.0, 7.0), -0.15, person.position.z - rng.randf_range(18.0, 30.0))
		if i % 3 == 0:
			away = Vector3(rng.randf_range(-7.0, 7.0), -0.15, person.position.z + rng.randf_range(4.0, 8.0))
		_run_to(person as CharacterModel, person, [away], rng.randf_range(5.0, 7.0), "Sprint" if i % 2 == 0 else "Jog_Fwd", i % 3 != 0)
		i += 1
	for npc: Npc in [$Npcs/Yasli, $Npcs/Kadin]:
		_run_to(npc.model, npc, [npc.position + Vector3(rng.randf_range(-3, 3), 0, -25)], 6.0, "Jog_Fwd", true)
	_alley.monitoring = true
	for k in 3:
		await get_tree().create_timer(rng.randf_range(1.0, 2.0)).timeout
		if _phase != "isyan":
			return
		shake(0.35, 0.5)


## Deniz Arman yerden kalkıp ara sokağa koşar ve orada nefeslenir.
var _arman_waits_to_run: bool = false
var _lift_point: Node3D
var _lift_base: float = 0.0
var _lifting: bool = false


## KALDIR: dokundukça el ele tutuşan eller yukarı çekilir, Arman'ın kolu ve gövdesi kalkar.
var _wrist_fight: bool = false
var _cut_point: Node3D
var _cut_far: Vector3
var _cut_near: Vector3


func _on_qte_fill(fill: float) -> void:
	if _wrist_fight and _cut_point:
		# Güç azsa alev yüzüne yaklaşır, dokundukça geri itilir
		_cut_point.global_position = _cut_near.lerp(_cut_far, clampf(fill, 0.0, 1.0))
	if _lifting and _lift_point:
		var p := _lift_point.global_position
		p.y = _lift_base + fill * 0.55
		_lift_point.global_position = p


## Sürüklenen bedenin başı/gövdesi yerde kan izi bırakır (sürüklenen yol boyunca uzun lekeler).
func _blood_trail(rd: Ragdoll, duration: float) -> void:
	# Yalnızca yaralı baştan: kesik kesik, giderek incelen koyu leke izi
	var t := 0.0
	var last := Vector3.INF
	while t < duration and rd:
		var b: PhysicalBone3D = rd.bone("Head")
		if b:
			var p: Vector3 = b.global_position
			p.y = -0.147
			if last == Vector3.INF or p.distance_to(last) > 0.09:
				var dir: Vector3 = Vector3.FORWARD if last == Vector3.INF else (p - last).normalized()
				var fade := 1.0 - 0.55 * (t / duration)
				if randf() > 0.15:
					_smear(p + dir.cross(Vector3.UP) * randf_range(-0.03, 0.03), dir, fade)
				if randf() < 0.3:
					_smear(p + Vector3(randf_range(-0.12, 0.12), 0, randf_range(-0.12, 0.12)), Vector3.ZERO, 0.35)
				last = p
		await get_tree().create_timer(0.08, true, false, true).timeout
		t += 0.08


func _smear(at: Vector3, dir: Vector3, amount: float = 1.0) -> void:
	var mi := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.5
	bm.bottom_radius = 0.5
	bm.height = 0.003
	bm.radial_segments = 10
	bm.rings = 1
	mi.mesh = bm
	mi.material_override = Props.smear_material(randi() % 3)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = at + Vector3(0, randf() * 0.0008, 0)
	var w := randf_range(0.1, 0.16) * amount
	var l := randf_range(0.14, 0.24) * amount if dir.length() > 0.01 else w
	mi.scale = Vector3(w, 1.0, l)
	if dir.length() > 0.01:
		mi.rotation.y = atan2(dir.x, dir.z)
	_trail.append(mi)


var _trail: Array = []


## Gecikmeli kan sıçraması (ör. kesici boyna değdiği an)
func _blood_after(delay: float, at: Node3D, amount: int) -> void:
	await get_tree().create_timer(delay, true, false, true).timeout
	if is_instance_valid(at):
		Props.blood_burst(self, at.global_position, Vector3(0, 1, 0), amount)
		var g := at.global_position
		Props.blood_splatter(self, Vector3(g.x, -0.147, g.z), 8, 0.5)
		shake(0.15, 0.25)


## Kamyonet (sokaktaki S_VehiclePickup): yerel +Z ön, -X sol (sürücü) kapı.
const TRUCK := Transform3D(Basis(Vector3.UP, 0.35), Vector3(4.6, 0.0, 9.0))


## TWD sabit sahnesi: kapıya yürür, içeri uzanır, barı torpidodan alır, göğsüne getirip çantaya koyar.
func _glovebox_pickup() -> void:
	busy += 1
	var door := TRUCK * Vector3(-1.75, 0, 0.9)
	var glove := TRUCK * Vector3(-0.55, 1.05, 1.35)
	# Yürürken: oyuncu ve arabanın kapısı birlikte (boş arabaya bakan açı yok)
	camera_shots["torpido_yol"] = two_shot(door, _player.global_position, 3.2, 1.7, 0.9, [], 1.0, 1.8)
	_set_camera("torpido_yol")
	await walk_to(door, glove)
	# Varınca: yandan yakın çekim, eli torpidoya uzanırken yüzü ve eli görünür (ense değil)
	action_shot(80.0, 1.5, 1.45, 1.15)
	var bar := Props.energy_bar()
	add_child(bar)
	bar.global_position = glove
	var grab := _point(glove)
	_player.model.reach("r", grab, 0.5)
	await get_tree().create_timer(0.6, true, false, true).timeout
	_player.model.attach(bar, "hand_r", Vector3(0, 0.08, 0.04), Vector3(0, 0, PI / 2))
	# Göğsüne getirip bakar
	var chest := _point(_player.global_position + Vector3(0, 1.25, 0) + (glove - door).normalized() * 0.35)
	_player.model.reach("r", chest, 0.5)
	await get_tree().create_timer(0.8, true, false, true).timeout
	# Sırttaki çantaya
	var bag := Node3D.new()
	_player.get_node("Visual").add_child(bag)
	bag.position = Vector3(0.22, 1.15, 0.22)
	_player.model.reach("r", bag, 0.45)
	await get_tree().create_timer(0.55, true, false, true).timeout
	_player.model.detach(bar)
	bar.queue_free()
	_player.model.release("r", 0.4)
	for n in [grab, chest, bag]:
		n.queue_free()
	busy -= 1


var _smother: bool = false
var _hands_bloody: bool = false
var _mount_hold: Node3D


## Yerdeki Arman'ın göğsüne çöker (iki dizi iki yanında), avuçlarını ağzına bastırır.
func _mount_arman() -> void:
	var rd := _arman.model.ragdoll
	if rd == null:
		return
	var hp: Vector3 = rd.bone("Head").global_position
	var chest: Vector3 = rd.bone("spine_02").global_position if rd.bone("spine_02") else rd.bone("spine_03").global_position
	var along := hp - chest
	along.y = 0
	along = along.normalized()
	var spot := chest - along * 0.15
	spot.y = _player.global_position.y
	await _walk_clear(spot, hp, 1.8)
	_player.model.hold_pose("Fixing_Kneeling", 0.45)
	var vis: Node3D = _player.get_node("Visual")
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(vis, "rotation:x", -0.35, 0.4).set_trans(Tween.TRANS_SINE)
	_mount_hold = rd.bone("Head")
	_player.model.reach("r", _mount_hold, 0.4)
	_player.model.reach("l", _mount_hold, 0.45)
	var side := along.cross(Vector3.UP).normalized()
	camera_shots["oldurme_yakin"] = [hp + side * 1.7 - along * 0.6 + Vector3(0, 1.0, 0), hp.lerp(spot, 0.45) + Vector3(0, 0.35, 0), true]
	_smother = true


## Yüzüne yumruk: sağ el yukarı kalkar, başa iner (count kez); her darbede baş yere çarpar.
func _punch_face(count: int) -> void:
	var rd := _arman.model.ragdoll
	if rd == null:
		return
	var head: Node3D = rd.bone("Head")
	var fist := _point(head.global_position + Vector3(0, 0.6, 0))
	_player.model.hold_pose("Fixing_Kneeling", 0.45)
	for i in count:
		fist.global_position = head.global_position + Vector3(0, 0.6, 0) + _player.get_node("Visual").global_basis.z * 0.15
		_player.model.reach("r", fist, 0.15)
		await get_tree().create_timer(0.3, true, false, true).timeout
		var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_property(fist, "global_position", head.global_position + Vector3(0, 0.05, 0), 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await tw.finished
		head.apply_central_impulse(Vector3(0, -2.5, 0) + _player.get_node("Visual").global_basis.x * randf_range(-1.5, 1.5))
		Props.blood_burst(self, head.global_position + Vector3(0, 0.05, 0), Vector3(randf_range(-0.6, 0.6), 1.0, randf_range(-0.6, 0.6)), 30)
		var hp0 := head.global_position
		Props.blood_splatter(self, Vector3(hp0.x, -0.147, hp0.z), 6, 0.4)
		shake(0.25, 0.2)
		await get_tree().create_timer(0.25, true, false, true).timeout
	_player.model.release("r", 0.3)
	fist.queue_free()


func _qte_end(_step: Dictionary, _ok: bool) -> void:
	_smother = false


func _on_qte_tap() -> void:
	if _smother:
		# Altında çırpınır; her bastırışta ekran sarsılır
		shake(0.07, 0.12)
		var rd := _arman.model.ragdoll
		if rd:
			for b in ["calf_l", "calf_r", "hand_l", "hand_r", "lowerarm_l"]:
				if randf() < 0.5 and rd.bone(b):
					rd.bone(b).apply_central_impulse(Vector3(randf_range(-1, 1), randf_range(0.4, 1.0), randf_range(-1, 1)) * 2.0)
	if _wrist_fight:
		shake(0.05, 0.1)
	if _lifting:
		shake(0.04, 0.1)


func _arman_escape() -> void:
	_arman.model.release("r", 0.3)
	_arman.model.unlock_pose()
	_arman.model.play("LayToIdle", 0.1)
	await get_tree().create_timer(1.6, true, false, true).timeout
	# Ayağa kaldırıldıysa önce teşekkür eder ("arman_kos" olayıyla koşar)
	while _arman_waits_to_run and _dialog.active:
		_arman.model.play("Idle", 0.3)
		_arman.face_point(_player.global_position)
		await get_tree().process_frame
	if _phase != "isyan":
		return  # oyuncu ara sokağa çoktan vardı
	_run_to(_arman.model, _arman, [Vector3(5.0, -0.15, 40.0), Vector3(6.5, -0.15, 13.0), Vector3(12.5, -0.15, 10.6), ALLEY_SPOT], 9.0, "Sprint", false)
	await get_tree().create_timer(9.1).timeout
	if _phase == "isyan":
		_arman.model.play("Idle", 0.3)


var _run_tweens: Dictionary = {}


func _run_to(model: CharacterModel, mover: Node3D, points: Array, duration: float, anim: String, hide_at_end: bool) -> void:
	if model == null:
		return
	model.play(anim, 0.15)
	if _run_tweens.has(mover) and _run_tweens[mover]:
		(_run_tweens[mover] as Tween).kill()
	var tw := create_tween()
	_run_tweens[mover] = tw
	var prev: Vector3 = mover.position
	var seg := duration / points.size()
	for p: Vector3 in points:
		var dir := p - prev
		var yaw := atan2(-dir.x, -dir.z)
		tw.tween_callback(func() -> void: mover.rotation.y = yaw)
		tw.tween_property(mover, "position", p, seg)
		prev = p
	if hide_at_end:
		tw.tween_callback(func() -> void: mover.visible = false)
	else:
		# Hedefe varınca durur (yerinde koşmaya devam etmesin), korkuyla etrafa bakar
		tw.tween_callback(func() -> void: model.play("Idle_FoldArms" if (model.get_instance_id() % 2) == 0 else "Idle", 0.3))


# --- Ara sokak: yüzleşme -----------------------------------------------------

func _on_alley_entered(body: Node3D) -> void:
	if not body is Player or _phase != "isyan":
		return
	_phase = "sokak_sonu"
	_alley.set_deferred("monitoring", false)
	_hud.set_objective("")
	# İsyan efektlerini durdur; uzakta bir patlama
	for tw in _alarm_tweens:
		tw.kill()
	_alarm_tweens.clear()
	for l: Light3D in _alarm.get_children():
		l.light_energy = 0.0
	_blast.light_energy = 10.0
	create_tween().tween_property(_blast, "light_energy", 0.0, 1.0)
	shake(0.35, 0.8)
	# Deniz Arman ara sokakta, nefes nefese (hâlâ koşuyorsa koşusu burada biter)
	if _run_tweens.has(_arman) and _run_tweens[_arman]:
		(_run_tweens[_arman] as Tween).kill()
	_arman_waits_to_run = false
	_arman.visible = true
	_arman.rotation = Vector3.ZERO
	_arman.position = ALLEY_SPOT
	_arman.model.play("Idle", 0.2)
	# Konuşma oyuncu KONUŞ'a basınca başlar (otomatik başlamaz)
	# Sahne işareti sabit: oyuncu Arman'ın geldiği yönde, sokağın ağzına dönük durur
	set_mark(_arman, ALLEY_SPOT + Vector3(-1.15, 0, 0))
	_arman.face_point(_arman.stand_mark)
	_arman.start_node = "ara_sokak"
	_arman.set_interactable(true)
	_hud.set_objective("Deniz Arman'la konuş")
	live_world = true  # boğuşma, ragdoll ve sürükleme diyalog sırasında fizikle oynar
	while not (_dialog.active and _talking_to == _arman):
		await get_tree().process_frame
	_hud.set_objective("")
	await _dialog.dialog_finished
	_arman.model.hold_last_frame("Death01")  # diyalog sonu bekleme duruşunu geri al
	_crowd.visible = false
	_guard.visible = false
	_card.set_interactable(true)
	_phase = "kart"


# --- Final -----------------------------------------------------------------

func _final() -> void:
	if _phase == "final":
		return
	_phase = "final"
	cinematic_hold = true
	if _dialog.active:
		await _dialog.dialog_finished
	# Süren bir sahne eylemi (ör. cesedi sürükleme) bitmeden kararma başlamaz
	var guard := 0
	while busy > 0 and guard < 600:
		await get_tree().process_frame
		guard += 1
	_card.set_interactable(false)
	_player.input_enabled = false
	_hud.set_gameplay_visible(false)
	await _dialog.fade_to(1.0, 2.0)
	await play_dialog(DLG, "kalkis")
	_hud.set_gameplay_visible(false)
	LoadingOverlay.show_on(self, "Gemiye biniliyor")
	# Bölüm 2: Biniş (arka planda yüklendi)
	# Yükleme bitene kadar kare kare bekle (ana iş parçacığını kilitleyerek beklemek donmaya yol açabiliyor)
	var tries := 0
	while ResourceLoader.load_threaded_get_status(NEXT_SCENE) == ResourceLoader.THREAD_LOAD_IN_PROGRESS and tries < 1800:
		await get_tree().process_frame
		tries += 1
	var next: PackedScene = null
	if ResourceLoader.load_threaded_get_status(NEXT_SCENE) == ResourceLoader.THREAD_LOAD_LOADED:
		next = ResourceLoader.load_threaded_get(NEXT_SCENE) as PackedScene
	if next == null:
		Game.boot_log("bölüm 2 arka planda yüklenemedi, doğrudan yükleniyor")
		next = load(NEXT_SCENE)
	Game.save_checkpoint("binis")
	get_tree().change_scene_to_packed(next)
