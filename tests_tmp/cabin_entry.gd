extends Node
## Kamaraya giriş: tabela incelemesi -> kapı 412 -> içeri gir; faz 'kamara' olmalı. Oyuncu konumu izlenir.
var level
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
		if not d._waiting and not d._typing and i % 20 == 0:
			d._block_input = 0
			if d._choosing: d._pick(0)
			else: d._advance()
func _run():
	var d = level._dialog
	while level._phase == "baslangic":
		await get_tree().process_frame
		if d.active and not d._waiting and Engine.get_process_frames() % 4 == 0:
			d._block_input = 0; d._finish_typing(); d._advance()
	level._arrive_deck8()
	await t(2.0)
	print("faz=", level._phase, " p=", level._player.global_position)
	for id in ["tabela", "kapi412"]:
		level._start_dialog(level._hot[id])
		await play_out(d)
		print("bitti ", id, " p=", level._player.global_position, " busy=", level.busy, " input=", level._player.input_enabled, " phys=", level._player.is_physics_processing())
	level._player.global_position = level.Z2 + Vector3(3.2, 0.1, 7.0)
	for k in 90:
		await get_tree().process_frame
	print("SONUÇ faz=", level._phase, " p=", level._player.global_position)
	get_tree().quit()
