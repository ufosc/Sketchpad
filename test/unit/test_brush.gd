extends GutTest

class RetryBrush extends Brush:
	var reads := 0

	func _read_region() -> Image:
		return null

	func _read_full() -> Image:
		reads += 1
		if reads == 1:
			return null
		return super()


var brush: Brush


func before_each():
	brush = Brush.new()
	brush.original_stamp = load("res://assets/brush_templates/big_circle.png")


func test_default_width_is_int():
	assert_typeof(brush.width, TYPE_INT, "Brush width is an integer")


func test_width_truncates_float():
	brush.width = 2.9
	assert_eq(brush.width, 2, "Float assignment is stored as an integer")


func test_stamp_size_is_whole_pixels():
	for w in [1, 3, 17]:
		brush.width = w
		var tex = brush.generate_stamp()
		var expected = 8 * max(w * 2, 10)
		assert_eq(tex.get_width(), expected, "Stamp width at %dpx" % w)
		assert_eq(tex.get_height(), expected, "Stamp height at %dpx" % w)


func test_stamp_reuse_and_settings_changes() -> void:
	var first := brush.generate_stamp()
	assert_eq(brush.generate_stamp(), first)
	brush.hardness = 0.5
	var soft := brush.generate_stamp()
	assert_ne(soft, first)
	brush.scaling_filter = Image.INTERPOLATE_BILINEAR
	var smooth := brush.generate_stamp()
	assert_ne(smooth, soft)
	brush.original_stamp = load("res://assets/brush_templates/big_square.png")
	assert_ne(brush.generate_stamp(), smooth)


func test_stroke_preview_and_frame_switch() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var canvas: Canvas = load("res://system/canvas/canvas.tscn").instantiate()
	add_child_autofree(canvas)
	var project := Project.new()
	project.new_project(32, 32)
	project.new_page()
	project.set_frame(0)
	canvas.attach_project(project)
	var previous_color := EditorState.color
	EditorState.color = Color.RED
	brush.stamp_tex = brush.generate_stamp()
	var page := project.get_current_page()
	var before := page.layers[1].get_data()
	watch_signals(page)
	brush.on_pointer_down(Vector2(8, 8), canvas)
	brush.on_pointer_move(Vector2(12, 8), canvas)
	assert_eq(canvas.dynamic_node.get_child_count(), 1)
	assert_eq(page.layers[1].get_data(), before)
	assert_signal_not_emitted(page, "page_update")
	project.set_frame(1)
	brush.on_pointer_up(Vector2(12, 8), canvas)
	assert_eq(canvas.dynamic_node.get_child_count(), 0)
	assert_signal_emit_count(page, "page_update", 1)
	assert_eq(page.layers[1].get_pixel(8, 8), Color.RED)
	assert_eq(project.get_current_page().layers[1].get_data(), before)
	project.undo_redo.undo()
	assert_eq(page.layers[1].get_data(), before)
	project.undo_redo.redo()
	assert_eq(page.layers[1].get_pixel(8, 8), Color.RED)
	# Reusing the preview on another frame must not carry over the old stroke.
	brush.on_pointer_down(Vector2(24, 24), canvas)
	project.finish_pending_edit.emit()
	brush.on_pointer_up(Vector2(24, 24), canvas)
	var second := project.get_current_page().layers[1]
	assert_eq(second.get_pixel(24, 24), Color.RED)
	assert_eq(second.get_pixel(8, 8).a, 0.0)
	EditorState.color = previous_color
	await get_tree().process_frame


func test_stroke_readback_matches_rgba8_rounding() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var source := Image.create_empty(6, 4, false, Image.FORMAT_RGBA8)
	source.set_pixel(2, 1, Color8(3, 5, 7, 10))
	source.set_pixel(3, 1, Color8(7, 2, 9, 14))
	source.set_pixel(4, 1, Color8(11, 20, 30, 0))
	brush._stroke = DrawableTexture2D.new()
	brush._stroke.setup(6, 4, DrawableTexture2D.DRAWABLE_FORMAT_RGBA8)
	RenderingServer.texture_2d_update(brush._stroke.get_rid(), source, 0)
	brush._dirty = Rect2i(2, 1, 3, 1)
	var expected := source.get_region(brush._dirty)
	for x in expected.get_width():
		var c := expected.get_pixel(x, 0)
		if c.a > 0.0:
			c.r /= c.a
			c.g /= c.a
			c.b /= c.a
		expected.set_pixel(x, 0, c)
	assert_eq(brush._read_stroke().get_data(), expected.get_data())
	var retry := RetryBrush.new()
	retry._stroke = brush._stroke
	retry._dirty = brush._dirty
	assert_eq(retry._read_stroke().get_data(), expected.get_data())
	assert_eq(retry.reads, 2)
