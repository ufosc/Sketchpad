extends Node


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	print("ENVIRONMENT ", Engine.get_version_info().string, " | ", OS.get_name(),
			" | ", OS.get_processor_name(), " | ", RenderingServer.get_video_adapter_name(),
			" | ", RenderingServer.get_current_rendering_method())
	for size: int in [1024, 4096]:
		var canvas: Canvas = preload("res://system/canvas/canvas.tscn").instantiate()
		add_child(canvas)
		var project := Project.new()
		project.new_project(size, size)
		canvas.attach_project(project)
		var brush := Brush.new()
		brush.original_stamp = preload("res://assets/brush_templates/big_circle.png")
		brush.width = 32
		brush.stamp_tex = brush.generate_stamp()
		var eraser := Eraser.new()
		eraser.original_stamp = brush.original_stamp
		eraser.width = brush.width
		eraser.filter = eraser.generate_filter()
		EditorState.color = Color.WHITE
		var page := project.get_current_page()
		for trial in 6:
			for tool: Tool in [brush, eraser]:
				project.undo_redo.clear_history()
				var point := Vector2(size / 2.0, size / 2.0)
				var before := page.layers[1].get_pixelv(Vector2i(point))
				tool.on_pointer_down(point, canvas)
				for step in 16:
					point.x += 4
					tool.on_pointer_move(point, canvas)
					await get_tree().process_frame
				var start := Time.get_ticks_usec()
				tool.on_pointer_up(point, canvas)
				for frame in 10:
					if project.undo_redo.has_undo():
						break
					await get_tree().process_frame
				var elapsed := Time.get_ticks_usec() - start
				var after := page.layers[1].get_pixel(size >> 1, size >> 1)
				if before == after or not project.undo_redo.has_undo():
					push_error("Stroke did not change the layer and create an undo action")
					get_tree().quit(1)
					return
				if trial > 0:
					var label := "Brush" if tool is Brush else "Eraser"
					print("SAMPLE ", size, " ", label, " ", elapsed)
		canvas.free()
	print("STROKES PASS")
	get_tree().quit()
