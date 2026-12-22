extends GutTest

var eraser: Eraser


func before_each():
	eraser = Eraser.new()
	eraser.original_stamp = load("res://assets/brush_templates/big_circle.png")


func test_default_width_is_int():
	assert_typeof(eraser.width, TYPE_INT, "Eraser width is an integer")


func test_width_truncates_float():
	eraser.width = 2.9
	assert_eq(eraser.width, 2, "Float assignment is stored as an integer")


func test_filter_size_is_whole_pixels():
	for w in [1, 3, 17]:
		eraser.width = w
		var tex = eraser.generate_filter()
		var expected = 8 * max(w * 2, 10)
		assert_eq(tex.get_width(), expected, "Filter width at %dpx" % w)
		assert_eq(tex.get_height(), expected, "Filter height at %dpx" % w)


func test_filter_reuse_and_settings_changes() -> void:
	var first := eraser.generate_filter()
	assert_eq(eraser.generate_filter(), first)
	eraser.hardness = 0.5
	var soft := eraser.generate_filter()
	assert_ne(soft, first)
	eraser.original_stamp = load("res://assets/brush_templates/big_square.png")
	assert_ne(eraser.generate_filter(), soft)


func test_live_erase_and_history() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var canvas: Canvas = load("res://system/canvas/canvas.tscn").instantiate()
	add_child_autofree(canvas)
	var project := Project.new()
	project.new_project(16, 16)
	canvas.attach_project(project)
	var page := project.get_current_page()
	var image := page.layers[1]
	image.fill(Color8(25, 56, 98, 127))
	page.set_layer(1, image)
	var target := page.get_content()[1]
	var before := image.get_data()
	eraser.filter = eraser.generate_filter()
	watch_signals(page)
	eraser.on_pointer_down(Vector2(8, 8), canvas)
	eraser.on_pointer_move(Vector2(11, 8), canvas)
	var preview := target.get_image()
	assert_eq(preview.get_pixel(7, 7), Color8(25, 56, 98, 0))
	assert_eq(page.layers[1].get_data(), before)
	assert_signal_not_emitted(page, "page_update")
	eraser.on_pointer_up(Vector2(11, 8), canvas)
	assert_signal_emit_count(page, "page_update", 1)
	assert_eq(page.layers[1].get_data(), preview.get_data())
	project.undo_redo.undo()
	assert_false(project.undo_redo.has_undo())
	assert_eq(target.get_image().get_data(), before)
	project.undo_redo.redo()
	assert_eq(target.get_image().get_data(), preview.get_data())
	# Canvas queues replaced layer sprites for deletion at the end of the frame.
	await get_tree().process_frame


func test_switching_frames_commits_to_original_page() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var canvas: Canvas = load("res://system/canvas/canvas.tscn").instantiate()
	add_child_autofree(canvas)
	var project := Project.new()
	project.new_project(16, 16)
	project.new_page()
	project.set_layer(0)
	canvas.attach_project(project)
	eraser.filter = eraser.generate_filter()
	eraser.on_pointer_down(Vector2(8, 8), canvas)
	project.set_frame(1)
	eraser.on_pointer_up(Vector2(8, 8), canvas)
	assert_eq(project.frames[0].layers[0].get_pixel(7, 7).a, 0.0)
	assert_eq(project.frames[1].layers[0].get_pixel(7, 7), Color.WHITE)
	await get_tree().process_frame


func test_brush_and_eraser_history_across_patch_and_full_layer() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var canvas: Canvas = load("res://system/canvas/canvas.tscn").instantiate()
	add_child_autofree(canvas)
	var project := Project.new()
	project.new_project(16, 16)
	canvas.attach_project(project)
	var page := project.get_current_page()
	var target := page.get_content()[1]
	var states := [page.layers[1].get_data()]
	var ink := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	ink.fill(Color8(55, 130, 222, 190))
	project.commit_stroke(page, 1, Rect2i(4, 4, 8, 8), ink)
	states.append(page.layers[1].get_data())
	var working_image := page.layers[1]
	for size in [3, 32]:
		eraser.width = size
		eraser.filter = eraser.generate_filter()
		eraser.on_pointer_down(Vector2(8, 8), canvas)
		var preview := target.get_image().get_data()
		assert_ne(preview, states.back())
		eraser.on_pointer_up(Vector2(8, 8), canvas)
		assert_eq(page.layers[1].get_data(), preview)
		if size == 3:
			assert_eq(page.layers[1], working_image)
		states.append(preview)

	for step in 6:
		if step < 3:
			project.undo_redo.undo()
		else:
			project.undo_redo.redo()
		var i := absi(step - 2)
		assert_eq(page.layers[1].get_data(), states[i])
		assert_eq(target.get_image().get_data(), states[i])
	await get_tree().process_frame
