extends SceneTree
## 把每一种卡的卡面排成一张总表，存成图片，用来看哪些卡长得太像。上半是露出整张的样子，下半是叠在摞里只露色条的样子。
## 运行：godot --path . -s tools/card_sheet.gd -- --out=总表.png

const Sheet = preload("res://tools/card_sheet_view.gd")


func _init() -> void:
	var out := "card_sheet.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var vp := SubViewport.new()      # 画在单独的画面里，不受窗口和显示器大小影响
	vp.size = Vector2i(1600, 2280)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	vp.add_child(Sheet.new())
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(out)
	quit()
