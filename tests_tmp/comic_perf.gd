extends Node
## Çizgi roman panellerinin çizim maliyeti: her panelde FPS ve _draw süresi.
func _ready():
	var cl := CanvasLayer.new(); add_child(cl)
	var c := ComicPanels.new(); cl.add_child(c)
	await get_tree().process_frame
	for id in ["kuraklik", "liste", "soru", "gunluk"]:
		c.show_panel(id)
		await get_tree().create_timer(1.0).timeout
		var f0 := Engine.get_frames_drawn(); var t0 := Time.get_ticks_usec()
		await get_tree().create_timer(3.0).timeout
		var fps := (Engine.get_frames_drawn() - f0) / ((Time.get_ticks_usec() - t0) / 1e6)
		var d0 := Time.get_ticks_usec()
		for k in 10: c._draw_panel(id, c._frame_rect(), c._frame_rect().size.x / 1000.0, 1.0, Vector2.ZERO, 0.0, 3.0)
		print("PANEL %s fps=%.1f draw=%.2f ms" % [id, fps, (Time.get_ticks_usec() - d0) / 10000.0])
	get_tree().quit()
