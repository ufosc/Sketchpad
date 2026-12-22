class_name Project
extends Resource

signal new_current_page(page: Page)
signal new_current_layer(idx: int)
signal frames_update
signal finish_pending_edit

@export var title: String = "New Animation"
@export var framerate: float = 1.0

@export var width: int = 256
@export var height: int = 192

@export var frames: Array[Page]

@export var audio: AudioStream
@export var audio_origin_framerate: float = 1.0
@export var audio_clips: Dictionary[int, AudioStream]

@export var thumbnail: Image

@export var last_saved: String = "No Date"

var undo_redo: UndoRedo

var current_layer: int = 1
var current_frame: int = 0

func _init() -> void:
	undo_redo = UndoRedo.new()
	undo_redo.max_steps = 20

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if is_instance_valid(undo_redo):
			undo_redo.free()

## Initializes a new project. [br]
## Used instead of [code]_init[/code] to avoid overwriting loaded data.
func new_project(w: int, h: int) -> void:
	finish_pending_edit.emit()
	undo_redo.clear_history()
	for old in frames:
		_disconnect_page(old)
	width = w
	height = h
	frames.clear()
	current_frame = 0
	current_layer = 1

	new_page()
	print("[Project] New project created")


## Returns the current focused page in the project.
func get_current_page() -> Page:
	if frames.is_empty():
		return null
	_bound_selection()
	return frames[current_frame]


## Sets the current frame to a specific index. [br]
## Returns [code]null[/code] if the page does not exist. [br]
## [param index]: The index of the page.
func get_page_by_index(index: int = 0) -> Page:
	if index >= 0 and index < len(frames):
		current_frame = index
		_bound_selection()
		new_current_page.emit(frames[current_frame])
		return frames[current_frame]
	return null


## Returns a page some distance removed from the focused page in the project. [br]
## Returns [code]null[/code] if the page does not exist. [br]
## [param distance]: Determines how far to grab the page.
func get_distant_page(distance: int = 1) -> Page:
	if _is_valid_frame(current_frame + distance):
		return frames[current_frame + distance]
	return null


## Changes the current project page to the next page. [br]
## [param is_loop]: Goes back to page 0 if at the end. Adds a new page otherwise.
func next_page(is_loop: bool) -> Page:
	if frames.is_empty():
		new_page()
		current_frame = 0
		new_current_page.emit(frames[current_frame])
		return frames[current_frame]

	if current_frame + 1 == frames.size() and not is_loop:
		_change_frame(Page.new(width, height), frames.size(), true, frames.size())
		return frames[current_frame]
	current_frame = (current_frame + 1) % frames.size()
	_bound_selection()
	new_current_page.emit(frames[current_frame])
	return frames[current_frame]


## Changes the current project page to the previous page. Stops at frame 0.
func prev_page() -> Page:
	if frames.is_empty():
		return null
	if current_frame > 0:
		current_frame -= 1
	_bound_selection()
	new_current_page.emit(frames[current_frame])
	return frames[current_frame]


## Triggers project saving elements.
func on_project_save() -> void:
	finish_pending_edit.emit()
	last_saved = Time.get_datetime_string_from_system(false, true)

	var current_page := get_current_page()
	if current_page == null:
		return

	var tn = current_page.flatten()
	if tn:
		tn.resize(128, 96, Image.INTERPOLATE_NEAREST)
		thumbnail = tn


## Obtains the project's thumbnail as a Texture2D.
func get_thumbnail() -> Texture2D:
	var img = thumbnail
	if img != null:
		return ImageTexture.create_from_image(img)
	return load("res://system/project/placeholder_thumbnail.png")


## Emit signal when page updates
func _on_page_update() -> void:
	frames_update.emit()


## Edits the active layer with a new image.
func edit_current_layer(idx: int, image: Image, old_image: Image = null) -> void:
	var current_page := get_current_page()
	if current_page == null or not _is_valid_layer(idx) or image == null:
		return

	edit_layer(current_page, current_page.layer_id(idx), image, old_image)


func edit_layer(page: Page, id: int, image: Image, old_image: Image = null) -> void:
	if not frames.has(page) or not image:
		return
	var idx := page.find_layer(id)
	if idx < 0:
		return
	var original := old_image if old_image else page.layers[idx]
	_record_edit(page, idx, original.duplicate(), image.duplicate(), Rect2i(), true)


## Keep snapshots of the affected pixels, independent of the live layer.
func commit_stroke(page: Page, idx: int, rect: Rect2i, stroke: Image) -> void:
	if not _valid_patch(page, idx, rect, stroke):
		return
	var layer := page.layers[idx]
	if not page.can_use_patch(idx, rect):
		var before := layer.duplicate() as Image
		var after := before.duplicate() as Image
		after.blend_rect(stroke, Rect2i(Vector2i.ZERO, rect.size), rect.position)
		_record_edit(page, idx, before, after, Rect2i(), false)
		page.set_patched_layer(idx, after, rect)
		return

	var original := layer.get_region(rect)
	var blended := original.duplicate() as Image
	blended.blend_rect(stroke, Rect2i(Vector2i.ZERO, rect.size), Vector2i.ZERO)
	_commit_patch(page, idx, rect, original, blended, false)


## The eraser already wrote the final RGBA values to the live texture.
func commit_gpu_patch(page: Page, idx: int, rect: Rect2i, result: Image) -> void:
	if not _valid_patch(page, idx, rect, result):
		return
	_commit_patch(page, idx, rect, page.layers[idx].get_region(rect), result, true)


func _valid_patch(page: Page, idx: int, rect: Rect2i, image: Image) -> bool:
	return (
		page and frames.has(page) and idx >= 0 and idx < page.layers.size()
		and image and rect.has_area() and image.get_size() == rect.size
		and Rect2i(Vector2i.ZERO, page.layers[idx].get_size()).encloses(rect)
	)


func _commit_patch(
	page: Page, idx: int, rect: Rect2i, before: Image, after: Image, gpu_current: bool
) -> void:
	_record_edit(page, idx, before, after, rect, not gpu_current)
	if gpu_current:
		page.apply_patch(idx, rect, after, true)


## The live texture already contains the edit. Only undo/redo need a new upload.
func commit_gpu_layer(page: Page, idx: int, result: Image) -> void:
	if not page or not frames.has(page) or idx < 0 or idx >= page.layers.size() or not result:
		return
	_record_edit(page, idx, page.layers[idx].duplicate(), result, Rect2i(), false)
	page.layers[idx] = result
	page.page_update.emit()


# UndoRedo retains its callable target. Static callbacks keep the owning project weak.
static func _replay_edit(owner: WeakRef, page: Page, id: int, pixels: Image, rect: Rect2i) -> void:
	var project: Project = owner.get_ref()
	if project:
		project._restore_edit(page, id, pixels, rect)


static func _replay_layers(
		owner: WeakRef, page: Page, changes: Array[Page.LayerChange],
		adding: bool, selected: int
) -> void:
	var project: Project = owner.get_ref()
	if project:
		project._apply_layers(page, changes, adding, selected)


static func _replay_frame(
		owner: WeakRef, page: Page, idx: int,
		adding: bool, selected: int, layer: int
) -> void:
	var project: Project = owner.get_ref()
	if project:
		project._apply_frame(page, idx, adding, selected, layer)


# Resolve the layer at replay time. A deleted layer's index may now be occupied.
func _restore_edit(page: Page, id: int, pixels: Image, rect: Rect2i) -> void:
	if not frames.has(page):
		return
	var idx := page.find_layer(id)
	if idx < 0:
		return
	if rect.has_area():
		page.apply_patch(idx, rect, pixels)
	else:
		page.set_layer(idx, pixels.duplicate())


func _record_edit(
		page: Page, idx: int, before: Image, after: Image,
		rect: Rect2i, execute: bool
) -> void:
	var id := page.layer_id(idx)
	if id == 0 or not frames.has(page):
		return
	undo_redo.create_action("Edit Layer")
	undo_redo.add_do_method(Project._replay_edit.bind(weakref(self), page, id, after, rect))
	undo_redo.add_undo_method(Project._replay_edit.bind(weakref(self), page, id, before, rect))
	undo_redo.commit_action(execute)


func _connect_page(page: Page) -> void:
	if not page.page_update.is_connected(_on_page_update):
		page.page_update.connect(_on_page_update)
	if not page.structure_requested.is_connected(_change_layers):
		page.structure_requested.connect(_change_layers)


func _disconnect_page(page: Page) -> void:
	if page.page_update.is_connected(_on_page_update):
		page.page_update.disconnect(_on_page_update)
	if page.structure_requested.is_connected(_change_layers):
		page.structure_requested.disconnect(_change_layers)


# Deserialization restores exported data but not the runtime history connections.
func attach_history() -> void:
	if not frames.is_empty():
		_bound_selection()
	if not frames_update.is_connected(_on_frame_update):
		frames_update.connect(_on_frame_update)
	for page in frames:
		_connect_page(page)


func _change_layers(page: Page, changes: Array[Page.LayerChange], adding: bool) -> void:
	var frame := frames.find(page)
	if frame < 0:
		return
	if not adding and changes.size() == page.layers.size():
		delete_frame(frame)
		return
	finish_pending_edit.emit()
	var selected := current_layer
	var next := selected
	if frame == current_frame:
		for change in changes:
			if adding and change.index <= next:
				next += 1
			elif not adding and change.index < selected:
				next -= 1
	undo_redo.create_action("Insert Layers" if adding else "Delete Layers")
	undo_redo.add_do_method(Project._replay_layers.bind(weakref(self), page, changes, adding, next))
	undo_redo.add_undo_method(Project._replay_layers.bind(
		weakref(self), page, changes, not adding, selected
	))
	undo_redo.commit_action()


func _apply_layers(
		page: Page, changes: Array[Page.LayerChange],
		adding: bool, selected: int
) -> void:
	if not frames.has(page):
		return
	var active := frames[current_frame] == page
	if active:
		current_layer = selected
	page.apply_structure(changes, adding)
	if active:
		new_current_layer.emit(current_layer)


func new_page() -> void:
	if frames.is_empty():
		attach_history()
		_apply_frame(Page.new(width, height), 0, true, 0, current_layer)
		return
	_change_frame(Page.new(width, height), frames.size(), true, current_frame)


func _change_frame(page: Page, idx: int, adding: bool, next: int) -> void:
	finish_pending_edit.emit()
	undo_redo.create_action("Add Frame" if adding else "Delete Frame")
	undo_redo.add_do_method(Project._replay_frame.bind(
		weakref(self), page, idx, adding, next, current_layer
	))
	undo_redo.add_undo_method(Project._replay_frame.bind(
		weakref(self), page, idx, not adding, current_frame, current_layer
	))
	undo_redo.commit_action()


func _apply_frame(page: Page, idx: int, adding: bool, selected: int, layer: int) -> void:
	if adding:
		frames.insert(idx, page)
		_connect_page(page)
	else:
		_disconnect_page(page)
		frames.erase(page)
	current_frame = selected
	current_layer = layer
	_bound_selection()
	frames_update.emit()
	new_current_layer.emit(current_layer)


## Switch to new frame
func set_frame(idx: int) -> void:
	if not _is_valid_frame(idx):
		return
	current_frame = idx
	_bound_selection()
	new_current_page.emit(frames[current_frame])


## Switch to new layer
func set_layer(idx: int) -> void:
	if not _is_valid_layer(idx):
		return
	current_layer = idx
	new_current_layer.emit(idx)


## Deletes the frame at specified index
func delete_frame(idx: int) -> void:
	if not _is_valid_frame(idx) or frames.size() <= 1:
		return
	var next := current_frame - 1 if idx < current_frame else mini(current_frame, frames.size() - 2)
	_change_frame(frames[idx], idx, false, next)


func _on_frame_update() -> void:
	if frames.is_empty():
		return
	_bound_selection()
	new_current_page.emit(frames[current_frame])

func _is_valid_frame(idx: int) -> bool:
	return idx >= 0 and idx < frames.size()

func _is_valid_layer(idx: int) -> bool:
	if not _is_valid_frame(current_frame):
		return false
	return idx >= 0 and idx < frames[current_frame].layers.size()

func _bound_selection() -> void:
	if frames.is_empty():
		current_frame = 0
		current_layer = 0
		return

	current_frame = clampi(current_frame, 0, frames.size() - 1)
	var layer_count := frames[current_frame].layers.size()
	current_layer = clampi(current_layer, 0, maxi(layer_count - 1, 0))
