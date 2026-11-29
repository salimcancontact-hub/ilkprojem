extends Node
## Mekanik film: oyunu baştan sona oynar (YOL=A/B/C farklı dallar) ve her fiziksel olaydan sonra
## (0.5 sn ve 1.5 sn) kare çeker: mk_<yol>_<sıra>_<olay>_<a|b>.png. QTE'lerin ortasında da çeker.
## A: yardım et, boğma, cesedi sakla.  B: kaç, kesici, bırak.  C: yardım et, yalvar, sakla.
var f := 0
var level
var stage := "menu"
var wait := 0
var yol := OS.get_environment("YOL") if OS.get_environment("YOL") != "" else "A"
var out := OS.get_environment("OUT")
var shots: Array = []  # [kare, ad]
var n := 0
var hooked: Dictionary = {}
const SKIP := ["kamera", "gorev", "siyah", "kararti", "aydinlat", "baslik", "cizgi", "cizgi_bitti", "esya_al", "otomatik", "kayit"]


func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	ToonStyle.set_quality("dusuk")
	var boot = load("res://scenes/boot.tscn").instantiate()
	get_tree().root.add_child.call_deferred(boot)
	(func(): get_tree().current_scene = boot).call_deferred()


func _hook(lv) -> void:
	if hooked.has(lv):
		return
	hooked[lv] = true
	var d = lv.get_node("DialogUI")
	d.event_fired.connect(func(e: String, args: PackedStringArray) -> void:
		if e in SKIP: return
		n += 1
		var nm := "%s_%03d_%s" % [yol, n, e]
		print("OLAY ", nm, " ", " ".join(args), " düğüm=", d.runner.current_node)
		shots.append([f + 15, nm + "_a"])
		shots.append([f + 45, nm + "_b"]))
	d.qte_began.connect(func(step: Dictionary) -> void:
		n += 1
		var nm := "%s_%03d_QTE_%s" % [yol, n, str(step.get("label", step.get("kind", "")))]
		print("QTE ", nm)
		shots.append([f + 12, nm + "_a"])
		shots.append([f + 30, nm + "_b"]))


func _snap(name: String) -> void:
	get_viewport().get_texture().get_image().save_png("%s/mk_%s.png" % [out, name])


func _pick(txt: String, node: String) -> int:
	match yol:
		"A":
			if txt.contains("Caddenin ağzında"): return 0
			if txt.contains("Uzakta bir siren"): return 0
		"B":
			if txt.contains("Yardım et"): return 1
			if txt.contains("Caddenin ağzında"): return 1
			if txt.contains("Uzakta bir siren"): return 1
		"C":
			if txt.contains("Caddenin ağzında"): return 2
			if txt.contains("Uzakta bir siren"): return 0
	return 0


func note(s): print("[", f, "] ", s)


func _process(_d):
	f += 1
	for s in shots.duplicate():
		if f >= int(s[0]):
			_snap(s[1])
			shots.erase(s)
	var cs = get_tree().current_scene
	if cs == null: return
	if stage == "menu" and cs.name == "Boot" and f > 20: cs._show_name_entry(); stage = "isim"; wait = f
	if stage == "isim" and f == wait + 10: cs._name_edit.text = "kerem"; cs._start(); stage = "yukle"
	if stage == "yukle" and cs.name == "Onsoz": level = cs; _hook(cs); stage = "giris"; note("yüklendi")
	if stage == "bitis" and cs.name == "Binis":
		_hook(cs)
		note("BÖLÜM 2")
		var drv = load("res://tests_tmp/ship_chaos.gd").new()
		drv.noload = true
		add_child(drv)
		stage = "bolum2"; level = null
		return
	if stage == "bolum2":
		if cs.name == "Binis": _hook(cs)
		if cs.name == "Boot" or f > 40000: note("BİTTİ olay=%d" % n); get_tree().quit()
		return
	if level == null or not is_instance_valid(level) or not level.is_inside_tree():
		return
	var d = level.get_node("DialogUI"); var p = level.get_node("Player"); var txt: String = d._text_label.text
	if d.active and d._in_qte and d._qte.active:
		if d._qte._kind == "vur":
			if f % 3 == 0: d._qte._hit()
		elif d._qte._left < d._qte._time - 0.6: d._qte._end(true)
	elif d.active and not d._in_qte and not d._waiting and not d._typing and f % 40 == 0:
		d._block_input = 0
		if d._choosing: d._pick(_pick(txt, d.runner.current_node))
		else: d._advance()
	var engaged: bool = d.active or level.busy > 0 or not p.input_enabled
	match stage:
		"giris":
			if level._phase == "sokak" and not engaged: stage = "araba"; wait = f
		"araba":
			if f == wait + 3: p.global_position = Vector3(2.0, 0.1, 7.0)
			if f == wait + 15: level._start_dialog(level.get_node("Hotspots/Araba"))
			if f > wait + 30 and not engaged: level.use_item("enerji_bari"); stage = "ye"; wait = f
		"ye":
			if f > wait + 150 and not level._using_item: stage = "arman"; wait = f
		"arman":
			if f == wait + 3: p.global_position = Vector3(2.2, 0.1, 30.2)
			if f == wait + 15: level._start_dialog(level._arman)
			if f > wait + 30 and not engaged: level.use_item("su_sisesi"); stage = "ic"; wait = f
		"ic":
			if f > wait + 150 and not level._using_item: stage = "muhafiz"; wait = f
		"muhafiz":
			if f == wait + 3: p.global_position = Vector3(0.2, 0.1, 56.9)
			if f == wait + 15: level._start_dialog(level._guard)
			if f > wait + 30 and not engaged: stage = "kacis"; wait = f
		"kacis":
			if f == wait + 60: p.global_position = Vector3(13.0, 0.1, 10.5)
			if level._phase == "sokak_sonu": stage = "sokak"
		"sokak":
			if level._phase == "sokak_sonu" and not engaged and f % 40 == 0 and level._arman.interactable:
				p.global_position = level._arman.global_position + Vector3(-2.0, 0.1, 0.4)
				level._start_dialog(level._arman)
			if level._phase == "kart": stage = "kart"; wait = f
		"kart":
			if f == wait + 40: p.global_position = level._card.global_position + Vector3(-1.5, 0.1, 0.6)
			if f == wait + 55: level._start_dialog(level._card)
			if level._phase == "final": stage = "bitis"
	if f > 30000: note("ZAMAN AŞIMI " + stage); get_tree().quit()
