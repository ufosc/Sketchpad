class_name Dragger
extends Tool

@export var title: String = "Dragger"

var dragging := false
var _start_mouse := Vector2.ZERO
var _offset := Vector2.ZERO
var _canvas: Canvas
var _project: Project
var _page: Page
var _layer_id: int
var _texture: Texture2D
var _source: Image


func _init() -> void:
	name = "Dragger"


func on_pointer_down(position: Vector2, canvas: Canvas) -> void:
	_finish_drag()
	if not canvas or not canvas._project:
		return
	var page := canvas._project.get_current_page()
	if not page or page.layers.is_empty():
		return
	_canvas = canvas
	_project = canvas._project
	_page = page
	var idx := _project.current_layer
	_layer_id = page.layer_id(idx)
	_texture = page.get_content()[idx]
	_source = page.layers[idx].duplicate()
	_start_mouse = position
	_offset = Vector2.ZERO
	dragging = true
	_project.finish_pending_edit.connect(_finish_drag)
	_project.new_current_page.connect(_selection_changed)
	_project.new_current_layer.connect(_selection_changed)
	_canvas.tree_exiting.connect(_finish_drag)


func _selection_changed(_selection: Variant) -> void:
	if _project.get_current_page() != _page or _page.find_layer(_layer_id) != _project.current_layer:
		_finish_drag()


func on_pointer_move(position: Vector2, canvas: Canvas) -> void:
	if dragging and canvas == _canvas:
		_offset = position - _start_mouse
		canvas.preview_layer_move(_texture, _offset)


func on_pointer_up(position: Vector2, canvas: Canvas) -> void:
	if dragging and canvas == _canvas:
		_offset = position - _start_mouse
		_finish_drag()


func cancel_drag() -> void:
	_offset = Vector2.ZERO
	_finish_drag()


func _finish_drag() -> void:
	if not dragging:
		return
	dragging = false
	_project.finish_pending_edit.disconnect(_finish_drag)
	_project.new_current_page.disconnect(_selection_changed)
	_project.new_current_layer.disconnect(_selection_changed)
	_canvas.tree_exiting.disconnect(_finish_drag)
	_canvas.preview_layer_move(null, Vector2.ZERO)
	var shift := Vector2i(_offset)
	if shift != Vector2i.ZERO and _project.frames.has(_page) and _page.find_layer(_layer_id) >= 0:
		var moved := Image.create_empty(
			_source.get_width(), _source.get_height(), false, Image.FORMAT_RGBA8
		)
		moved.blit_rect(_source, Rect2i(Vector2i.ZERO, _source.get_size()), shift)
		_project.edit_layer(_page, _layer_id, moved, _source)
	_source = null
	_texture = null
	_page = null
	_project = null
	_canvas = null
