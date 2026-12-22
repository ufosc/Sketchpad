extends GutTest

var project: Project
var width: int = 200
var height: int = 300


func before_each():
	project = Project.new()
	project.new_project(width, height)


func test_project_creation():
	assert_not_null(project, "Project existence")


func test_new_project_resets_existing_frames():
	project.new_page()
	project.new_project(100, 150)

	assert_eq(project.frames.size(), 1, "Reinitializing removes old frames")
	assert_eq(project.current_frame, 0, "Reinitializing selects the first frame")
	assert_eq(project.frames[0].layers[0].get_width(), 100, "New width is applied")
	assert_eq(project.frames[0].layers[0].get_height(), 150, "New height is applied")


func test_invalid_frame_selection_is_ignored():
	watch_signals(project)
	project.set_frame(-1)
	project.set_frame(project.frames.size())

	assert_eq(project.current_frame, 0, "Invalid frame selection leaves the frame unchanged")
	assert_signal_not_emitted(project, "new_current_page", "Invalid frame selection emits no signal")


func test_invalid_layer_selection_is_ignored():
	watch_signals(project)
	project.set_layer(-1)
	project.set_layer(project.get_current_page().layers.size())

	assert_eq(project.current_layer, 1, "Invalid layer selection leaves the layer unchanged")
	assert_signal_not_emitted(project, "new_current_layer", "Invalid layer selection emits no signal")


func test_delete_last_frame_is_ignored():
	watch_signals(project)
	project.delete_frame(0)

	assert_eq(project.frames.size(), 1, "A project keeps one frame")
	assert_not_null(project.get_current_page(), "A current page remains available")
	assert_signal_not_emitted(project, "new_current_page", "Deleting the last frame emits no signal")


func test_current_layer_is_bounded_after_frame_change():
	project.set_layer(1)
	project.new_page()
	project.frames[1].delete_layer(1)
	project.set_frame(1)

	assert_eq(project.current_layer, 0, "Current layer is bounded to the new page")


func test_invalid_layer_edit_is_ignored():
	var original := project.get_current_page().layers[0].duplicate()
	project.edit_current_layer(-1, original)
	project.edit_current_layer(project.get_current_page().layers.size(), original)
	project.edit_current_layer(0, null)

	assert_eq(
		project.get_current_page().layers[0].get_data(),
		original.get_data(),
		"Invalid edits do not change the layer"
	)


func test_current_page():
	var page = project.get_current_page()
	assert_not_null(page, "Page existence")

	var img = page.get_content()
	assert_eq(img[0].get_width(), width, "Width equal")
	assert_eq(img[0].get_height(), height, "Height equal")


func test_distant_page_forward():
	project.next_page(false)
	project.prev_page()
	var page = project.get_distant_page(1)
	assert_not_null(page, "Distant page existance")

	var far_page = project.get_distant_page(2)
	assert_null(far_page)


func test_distant_page_backward():
	project.next_page(false)
	var page = project.get_distant_page(-1)
	assert_not_null(page, "Distant page existance")

	var far_page = project.get_distant_page(-2)
	assert_null(far_page)


func test_get_page_by_index_valid():
	project.new_page()
	watch_signals(project)
	var page = project.get_page_by_index(1)

	assert_not_null(page, "Valid index returns a page")
	assert_eq(page, project.frames[1], "Returned page matches the frame at that index")
	assert_eq(project.current_frame, 1, "Current frame updated to the requested index")
	assert_signal_emitted_with_parameters(project, "new_current_page", [project.frames[1]])


func test_get_page_by_index_negative():
	watch_signals(project)
	var page = project.get_page_by_index(-1)

	assert_null(page, "Negative index returns null")
	assert_eq(project.current_frame, 0, "Current frame unchanged by a negative index")
	assert_signal_not_emitted(project, "new_current_page", "No page change is reported")


func test_get_page_by_index_out_of_bounds():
	watch_signals(project)
	var page = project.get_page_by_index(len(project.frames))

	assert_null(page, "Out of bounds index returns null")
	assert_eq(project.current_frame, 0, "Current frame unchanged by an out of bounds index")
	assert_signal_not_emitted(project, "new_current_page", "No page change is reported")


func test_next_page_creates_frame_when_not_looping():
	var starting_count = len(project.frames)
	var page = project.next_page(false)

	assert_eq(len(project.frames), starting_count + 1, "A frame was appended")
	assert_eq(project.current_frame, 1, "Current frame advanced")
	assert_eq(page, project.frames[1], "Returned page is the new frame")


func test_next_page_loops_to_first_frame():
	var starting_count = len(project.frames)
	var page = project.next_page(true)

	assert_eq(len(project.frames), starting_count, "Looping does not append a frame")
	assert_eq(project.current_frame, 0, "Current frame wrapped to the start")
	assert_eq(page, project.frames[0], "Returned page is the first frame")


func test_next_page_advances_without_creating():
	project.new_page()
	project.new_page()
	watch_signals(project)
	var page = project.next_page(true)

	assert_eq(len(project.frames), 3, "No frame appended while advancing mid timeline")
	assert_eq(project.current_frame, 1, "Current frame advanced by one")
	assert_eq(page, project.frames[1], "Returned page is the next frame")
	assert_signal_emitted_with_parameters(project, "new_current_page", [project.frames[1]])


func test_prev_page_returns_previous_frame():
	project.new_page()
	project.set_frame(1)
	watch_signals(project)
	var page = project.prev_page()

	assert_eq(project.current_frame, 0, "Current frame moved back by one")
	assert_eq(page, project.frames[0], "Returned page is the previous frame")
	assert_signal_emitted_with_parameters(project, "new_current_page", [project.frames[0]])


func test_prev_page_stops_at_first_frame():
	var page = project.prev_page()

	assert_eq(project.current_frame, 0, "Current frame stays at zero")
	assert_eq(page, project.frames[0], "Returned page is still the first frame")


func test_get_thumbnail_returns_placeholder_before_save():
	var texture = project.get_thumbnail()

	assert_not_null(texture, "A texture is returned before the project has been saved")
	assert_true(texture is Texture2D, "Placeholder is a Texture2D")


func test_get_thumbnail_after_save():
	project.on_project_save()
	var texture = project.get_thumbnail()

	assert_not_null(texture, "A texture is returned after saving")
	assert_true(texture is Texture2D, "Thumbnail is a Texture2D")
	assert_eq(texture.get_width(), 128, "Thumbnail width is resized")
	assert_eq(texture.get_height(), 96, "Thumbnail height is resized")


func test_new_page_appends_to_end():
	var starting_count = len(project.frames)
	watch_signals(project)
	project.new_page()
	var added_page = project.frames[starting_count]

	assert_eq(len(project.frames), starting_count + 1, "Frame count increased by one")
	assert_not_null(added_page, "New page sits at the end of the timeline")
	assert_eq(added_page.layers[0].get_width(), width, "New page width matches the project")
	assert_eq(added_page.layers[0].get_height(), height, "New page height matches the project")
	assert_signal_emitted(project, "frames_update", "Adding a page reports a timeline change")


func test_set_frame_updates_current_frame():
	project.new_page()
	watch_signals(project)
	project.set_frame(1)

	assert_eq(project.current_frame, 1, "Current frame set to the requested index")
	assert_signal_emitted_with_parameters(project, "new_current_page", [project.frames[1]])


func test_set_layer_updates_current_layer():
	project.set_layer(0)
	assert_eq(project.current_layer, 0, "Current layer switched to the requested index")

	project.set_layer(1)
	assert_eq(project.current_layer, 1, "Current layer switched back")


func test_delete_frame_removes_requested_frame():
	project.new_page()
	project.new_page()
	var surviving_page = project.frames[2]
	project.delete_frame(1)

	assert_eq(len(project.frames), 2, "Frame count decreased by one")
	assert_eq(project.frames[1], surviving_page, "Later frames shifted down into the gap")


func test_delete_frame_clamps_current_frame():
	project.new_page()
	project.set_frame(1)
	watch_signals(project)
	project.delete_frame(1)

	assert_eq(project.current_frame, 0, "Current frame clamped into the shortened timeline")
	assert_signal_emitted_with_parameters(project, "new_current_page", [project.frames[0]])


func test_layer_structure_and_pixels_replay_in_order() -> void:
	var page := project.get_current_page()
	var id := page.layer_id(1)
	var before := page.layers[1].get_data()
	var ink := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	ink.fill(Color.RED)
	project.commit_stroke(page, 1, Rect2i(2, 2, 2, 2), ink)
	page.create_layer(width, height, Color.BLUE, 1)
	assert_eq(page.find_layer(id), 2)
	page.delete_layers([2, 0])
	assert_eq(page.layers.size(), 1)
	assert_eq(page.layers[0].get_pixel(2, 2), Color.BLUE)
	project.undo_redo.undo()
	assert_eq(page.layers.size(), 3)
	assert_eq(page.layers[2].get_pixel(2, 2), Color.RED)
	project.undo_redo.undo()
	assert_eq(page.find_layer(id), 1)
	project.undo_redo.undo()
	assert_eq(page.layers[1].get_data(), before)
	for step in 3:
		project.undo_redo.redo()
	assert_eq(page.layers.size(), 1)
	assert_eq(page.layers[0].get_pixel(2, 2), Color.BLUE)


func test_delete_all_layers_restores_frame_before_undoing_edit() -> void:
	var page := project.next_page(false)
	var original := page.layers[1].get_data()
	var image := page.layers[1].duplicate() as Image
	image.fill(Color.BLUE)
	project.edit_current_layer(1, image)
	page.delete_layers([0, 1])
	assert_eq(project.frames.size(), 1)
	project.undo_redo.undo()
	assert_eq(project.get_current_page(), page)
	assert_eq(page.layers[1].get_pixel(0, 0), Color.BLUE)
	project.undo_redo.undo()
	assert_eq(page.layers[1].get_data(), original)
	project.undo_redo.redo()
	project.undo_redo.redo()
	assert_eq(project.frames.size(), 1)
	var remaining := project.get_current_page()
	var count := project.undo_redo.get_history_count()
	remaining.delete_layers([0, 1])
	assert_eq(remaining.layers.size(), 2)
	assert_eq(project.undo_redo.get_history_count(), count)


func test_history_releases_project_and_detached_frame() -> void:
	var other := Project.new()
	other.new_project(16, 16)
	var detached := other.next_page(false)
	detached.create_layer(16, 16)
	other.edit_current_layer(1, detached.layers[0])
	other.delete_frame(1)
	var owner_ref: WeakRef = weakref(other)
	var page_ref: WeakRef = weakref(detached)
	detached = null
	other = null
	assert_null(owner_ref.get_ref())
	assert_null(page_ref.get_ref())


func test_reopened_project_refreshes_canvas_after_layer_changes() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU textures")
		return
	project.new_page()
	var path := "user://reload_%d.res" % Time.get_ticks_usec()
	assert_eq(ResourceSaver.save(project, path), OK)
	var restored := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Project
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var editor: Editor = load("res://views/editor/editor.tscn").instantiate()
	add_child_autofree(editor)
	editor.load_project(restored)
	editor.load_project(restored)
	restored.set_frame(1)
	var page := restored.frames[1]
	assert_true(page.page_update.is_connected(restored._on_page_update))
	assert_true(restored.frames_update.is_connected(restored._on_frame_update))
	assert_eq(editor.canvas.layers_node.get_child_count(), page.layers.size())
	watch_signals(restored)
	page.create_layer(width, height, Color.RED)
	assert_signal_emit_count(restored, "frames_update", 1)
	assert_eq(editor.canvas.layers_node.get_child_count(), 3)
	var sprite := editor.canvas.layers_node.get_child(2) as Sprite2D
	assert_eq(sprite.texture, page.get_content()[2])
	assert_eq(sprite.texture.get_image().get_data(), page.layers[2].get_data())
	restored.undo_redo.undo()
	assert_eq(editor.canvas.layers_node.get_child_count(), 2)
	await get_tree().process_frame
