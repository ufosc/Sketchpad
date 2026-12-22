extends GutTest

var project: Project
var page: Page
var canvas: Canvas
var drag: Dragger
var source: Image
var moved: Image


func before_each() -> void:
	project = Project.new()
	project.new_project(16, 16)
	page = project.get_current_page()
	canvas = load("res://system/canvas/canvas.tscn").instantiate()
	add_child_autofree(canvas)
	canvas.attach_project(project)
	canvas.render_page(page)
	drag = Dragger.new()
	source = page.layers[1].duplicate()
	source.set_pixel(4, 5, Color8(198, 91, 30, 130))
	source.set_pixel(6, 5, Color8(70, 80, 90, 0))
	project.edit_current_layer(1, source)
	moved = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	moved.blit_rect(source, Rect2i(0, 0, 16, 16), Vector2i(2, -1))


func start_move() -> void:
	drag.on_pointer_down(Vector2(3, 4), canvas)
	drag.on_pointer_move(Vector2(5, 3), canvas)


func test_save_during_drag_and_history_replay() -> void:
	start_move()
	assert_eq(page.layers[1].get_data(), source.get_data())
	canvas.render_page(page)
	assert_eq(canvas.layers_node.get_child(1).position, Vector2(2, -1))
	project.on_project_save()
	var path := "user://drag_%d.res" % Time.get_ticks_usec()
	assert_eq(ResourceSaver.save(project, path), OK)
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Project
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_eq(loaded.frames[0].layers[1].get_data(), moved.get_data())
	drag.on_pointer_up(Vector2.ZERO, canvas)
	project.undo_redo.undo()
	assert_eq(page.layers[1].get_data(), source.get_data())
	project.undo_redo.undo()
	project.undo_redo.redo()
	assert_eq(page.layers[1].get_data(), source.get_data())
	project.undo_redo.redo()
	assert_eq(page.layers[1].get_data(), moved.get_data())


func test_layer_and_frame_switch_during_drag() -> void:
	project.new_page()
	var other := project.frames[1].layers[1].get_data()
	var background := page.layers[0].get_data()
	start_move()
	project.set_layer(0)
	assert_eq(page.layers[1].get_data(), moved.get_data())
	assert_eq(page.layers[0].get_data(), background)
	project.undo_redo.undo()
	project.set_layer(1)
	start_move()
	project.set_frame(1)
	drag.on_pointer_up(Vector2.ZERO, canvas)
	assert_eq(page.layers[1].get_data(), moved.get_data())
	assert_eq(project.frames[1].layers[1].get_data(), other)


func test_cancel_and_editor_undo_during_drag() -> void:
	var editor := Editor.new()
	autofree(editor)
	editor.project = project
	var count := project.undo_redo.get_history_count()
	start_move()
	drag.cancel_drag()
	assert_eq(project.undo_redo.get_history_count(), count)
	assert_eq(page.layers[1].get_data(), source.get_data())
	start_move()
	editor.undo()
	assert_eq(page.layers[1].get_data(), source.get_data())
	assert_false(drag.dragging)
	editor.redo()
	assert_eq(page.layers[1].get_data(), moved.get_data())


func test_dragging_one_paste_preserves_clipboard_and_other_layers() -> void:
	var copies: Array[Image] = [source.duplicate()]
	var labels: Array[String] = ["Copy"]
	page.insert_layers(2, copies, labels)
	page.insert_layers(3, copies, labels)
	project.set_layer(2)
	start_move()
	drag.on_pointer_up(Vector2(5, 3), canvas)
	assert_eq(page.layers[2].get_data(), moved.get_data())
	for image in [copies[0], page.layers[1], page.layers[3]]:
		assert_eq(image.get_data(), source.get_data())
	project.undo_redo.undo()
	assert_eq(page.layers[2].get_data(), source.get_data())
