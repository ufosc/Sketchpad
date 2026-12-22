extends GutTest

var width: int = 100
var height: int = 200
var page: Page


func before_each():
	page = Page.new(width, height)


func test_page_creation():
	assert_not_null(page, "Page existence")


func test_page_image():
	var images = page.layers

	assert_not_null(images[0], "Background image existence")
	assert_eq(images[0].get_width(), width, "Background width check")
	assert_eq(images[0].get_height(), height, "Background height check")

	assert_not_null(images[1], "Foreground image existence")
	assert_eq(images[1].get_width(), width, "Foreground width check")
	assert_eq(images[1].get_height(), height, "Foreground height check")

	page.create_layer(width, height)
	images = page.layers
	assert_not_null(images[2], "New image existence")
	assert_eq(images[2].get_width(), width, "New width check")
	assert_eq(images[2].get_height(), height, "New height check")


func test_page_texture():
	var textures = page.get_content()

	assert_not_null(textures[0], "Background texture existence")
	assert_eq(textures[0].get_width(), width, "Background width check")
	assert_eq(textures[0].get_height(), height, "Background height check")

	assert_not_null(textures[1], "Foreground texture existence")
	assert_eq(textures[1].get_width(), width, "Foreground width check")
	assert_eq(textures[1].get_height(), height, "Foreground height check")

	page.create_layer(width, height)
	textures = page.get_content()
	assert_not_null(textures[2], "New texture existence")
	assert_eq(textures[2].get_width(), width, "New width check")
	assert_eq(textures[2].get_height(), height, "New height check")
	assert_is(textures[2], DrawableTexture2D)


func test_loaded_layers_keep_names_and_indices_before_first_render() -> void:
	var loaded := Page.new()
	loaded.layers.assign(page.layers)
	loaded.names.assign(["Paper", "Ink"])
	loaded.insert_layer(1, page.layers[0].duplicate(), "Copy")
	var ink := loaded.get_content()[2]
	loaded.delete_layer(1)
	assert_eq(loaded.names, ["Paper", "Ink"])
	assert_eq(loaded.get_content()[1], ink)


func test_gpu_overwrite_and_layer_isolation() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var foreground := page.get_content()[1]
	var image := page.layers[1]
	image.fill(Color8(42, 97, 123, 0))
	image.set_pixel(1, 2, Color8(9, 51, 180, 91))
	page.set_layer(1, image)
	page.set_layer(0, page.layers[0])
	assert_eq(foreground.get_image().get_data(), image.get_data())
	assert_eq(page.get_content()[0].get_image().get_data(), page.layers[0].get_data())
	image.fill(Color.TRANSPARENT)
	page.set_layer(1, image)
	assert_eq(foreground.get_image().get_data(), image.get_data())


func test_reading_content_preserves_uncommitted_gpu_edits() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var target := page.get_content()[1]
	page.set_layer(1, page.layers[1])
	target.blit_rect(Rect2i(0, 0, width, height), page.get_content()[0])
	page.set_layer(0, page.layers[0])
	assert_eq(page.get_content()[1], target)
	assert_eq(target.get_image().get_data(), page.layers[0].get_data())
	page.set_content()
	assert_eq(page.layers[1].get_data(), page.layers[0].get_data())


func test_saved_page_restores_gpu_pixels() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var path := "user://page_test_%d.res" % Time.get_ticks_usec()
	page.rename(1, "Ink")
	page.layers[1].set_pixel(3, 5, Color8(35, 44, 87, 127))
	page.set_layer(1, page.layers[1])
	assert_eq(ResourceSaver.save(page, path, ResourceSaver.FLAG_COMPRESS), OK)
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Page
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_true(loaded.textures.is_empty())
	var targets := loaded.get_content()
	assert_eq(loaded.names, page.names)
	for i in targets.size():
		assert_eq(targets[i].get_image().get_data(), page.layers[i].get_data())


func test_history_refreshes_existing_texture() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var project := Project.new()
	project.new_project(width, height)
	var current := project.get_current_page()
	var target := current.get_content()[1]
	var before := current.layers[1].get_data()
	var edited := current.layers[1].duplicate() as Image
	edited.set_pixel(5, 6, Color8(1, 2, 3, 127))
	project.edit_current_layer(1, edited)
	assert_eq(target.get_image().get_data(), edited.get_data())
	project.undo_redo.undo()
	assert_eq(target.get_image().get_data(), before)
	project.undo_redo.redo()
	assert_eq(target.get_image().get_data(), edited.get_data())


func test_region_history_preserves_full_layer_and_live_texture() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var project := Project.new()
	project.new_project(16, 16)
	var current := project.get_current_page()
	var target := current.get_content()[1]
	var original := current.layers[1].get_data()
	var base := current.layers[1].duplicate() as Image
	base.fill(Color8(11, 27, 59, 0))
	base.set_pixel(8, 9, Color8(20, 50, 90, 170))
	project.edit_current_layer(1, base)
	var rect := Rect2i(7, 8, 3, 4)
	var stroke := Image.create_empty(3, 4, false, Image.FORMAT_RGBA8)
	stroke.fill(Color8(201, 55, 99, 127))
	stroke.set_pixel(0, 0, Color.WHITE)
	var expected := base.duplicate() as Image
	expected.blend_rect(stroke, Rect2i(Vector2i.ZERO, rect.size), rect.position)
	project.commit_stroke(current, 1, rect, stroke)
	assert_eq(target.get_image().get_data(), expected.get_data())
	assert_eq(current.layers[1].get_data(), expected.get_data())
	project.undo_redo.undo()
	assert_eq(target.get_image().get_data(), base.get_data())
	assert_eq(current.layers[1].get_data(), base.get_data())
	project.undo_redo.undo()
	assert_eq(target.get_image().get_data(), original)
	project.undo_redo.redo()
	assert_eq(target.get_image().get_data(), base.get_data())
	project.undo_redo.redo()
	assert_eq(target.get_image().get_data(), expected.get_data())
	assert_eq(current.layers[1].get_data(), expected.get_data())
	assert_eq(current.get_content()[1], target)


func test_full_canvas_stroke_keeps_live_texture() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var project := Project.new()
	project.new_project(8, 8)
	var current := project.get_current_page()
	var target := current.get_content()[1]
	var before := current.layers[1].get_data()
	var stroke := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	stroke.fill(Color.RED)
	project.commit_stroke(current, 1, Rect2i(0, 0, 8, 8), stroke)
	assert_eq(current.get_content()[1], target)
	assert_eq(target.get_image().get_data(), stroke.get_data())
	project.undo_redo.undo()
	assert_eq(target.get_image().get_data(), before)


func test_overlapping_patch_history_across_layers() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var project := Project.new()
	project.new_project(16, 16)
	var current := project.get_current_page()
	var targets := current.get_content()
	var background := current.layers[0].get_data()
	var blank := current.layers[1].get_data()
	var patch := Image.create_empty(3, 4, false, Image.FORMAT_RGBA8)
	patch.fill(Color8(123, 91, 55, 140))
	var first := Rect2i(2, 3, 3, 4)
	var second := Rect2i(3, 5, 3, 4)
	project.commit_stroke(current, 1, first, patch)
	var one := current.layers[1].get_data()
	project.commit_stroke(current, 1, second, patch)
	var two := current.layers[1].get_data()
	assert_ne(one, two)
	project.commit_stroke(current, 0, second, patch)
	var bottom := current.layers[0].get_data()
	assert_ne(bottom, background)
	assert_eq(targets[1].get_image().get_data(), two)
	for cycle in 2:
		project.undo_redo.undo()
		assert_eq(current.layers[0].get_data(), background)
		assert_eq(targets[0].get_image().get_data(), background)
		project.undo_redo.undo()
		assert_eq(current.layers[1].get_data(), one)
		assert_eq(targets[1].get_image().get_data(), one)
		project.undo_redo.undo()
		assert_eq(current.layers[1].get_data(), blank)
		assert_eq(targets[1].get_image().get_data(), blank)
		project.undo_redo.redo()
		project.undo_redo.redo()
		project.undo_redo.redo()
		assert_eq(current.layers[1].get_data(), two)
		assert_eq(targets[1].get_image().get_data(), two)
		assert_eq(current.layers[0].get_data(), bottom)
		assert_eq(targets[0].get_image().get_data(), bottom)


func test_detached_layer_is_not_reused_while_retained() -> void:
	if DisplayServer.get_name() == "headless":
		pending("Requires GPU readback")
		return
	var project := Project.new()
	project.new_project(16, 16)
	var current := project.get_current_page()
	var ink := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	ink.fill(Color.BLUE)
	project.commit_stroke(current, 1, Rect2i(3, 4, 2, 2), ink)
	var retained := current.layers[1]
	var saved := retained.get_data()
	var replacement := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	replacement.fill(Color.WHITE)
	current.set_layer(1, replacement)
	project.commit_stroke(current, 1, Rect2i(1, 1, 2, 2), ink)
	assert_eq(retained.get_data(), saved)
	assert_eq(current.layers[1].get_pixel(3, 4), Color.WHITE)
	assert_eq(current.layers[1].get_pixel(1, 1), Color.BLUE)
