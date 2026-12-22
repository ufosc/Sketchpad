class_name Eraser
extends Tool

@export var title: String = "Eraser"
@export var original_stamp: Texture2D = PlaceholderTexture2D.new()
var width: int = 3
var hardness: float = 1.0
var scaling_filter: Image.Interpolation
var filter: Texture2D
var _filter_key: Array = []
var _mask: ImageTexture
var _mask_width: int
var _mask_source: Texture2D

var _target: DrawableTexture2D
var _project: Project
var _page: Page
var _last_pos: Vector2
var _material := ShaderMaterial.new()
var _read_region := ShaderMaterial.new()
var _dirty := Rect2i()


func _init() -> void:
	_material.shader = preload("res://tools/eraser/erase.gdshader")
	_read_region.shader = preload("res://tools/eraser/read_region.gdshader")


func _ready() -> void:
	filter = generate_filter()


func on_pointer_down(_position: Vector2, _canvas: Canvas) -> void:
	_finish_stroke()
	if filter == null or _canvas._project == null:
		return
	_project = _canvas._project
	_page = _project.get_current_page()
	if _page == null or _page.layers.is_empty():
		_project = null
		_page = null
		return
	_dirty = Rect2i()
	_target = _page.get_content()[_project.current_layer]
	_project.finish_pending_edit.connect(_finish_stroke)
	_project.new_current_page.connect(_on_selection_changed)
	_project.new_current_layer.connect(_on_selection_changed)
	_last_pos = _position
	_place_stamp(_last_pos)


func _on_selection_changed(_value: Variant) -> void:
	if _project.get_current_page() != _page or _page.textures.find(_target) != _project.current_layer:
		_finish_stroke()


func on_pointer_move(_position: Vector2, _canvas: Canvas) -> void:
	if filter == null or _target == null or _canvas._project != _project:
		return
	var delta = _last_pos - _position
	var dist = delta.length()
	if dist == 0.0 or width <= 0:
		return
	var dir = delta / dist
	var step = float(width) / filter.get_width() * 10
	var t = 0.0
	while t <= dist:
		if (dir * t).length() > step:
			_place_stamp(_last_pos + dir * t)
			_last_pos = _position
		t += step


func on_pointer_up(_position: Vector2, _canvas: Canvas) -> void:
	_finish_stroke()


func _finish_stroke() -> void:
	if _target == null:
		return
	_project.finish_pending_edit.disconnect(_finish_stroke)
	_project.new_current_page.disconnect(_on_selection_changed)
	_project.new_current_layer.disconnect(_on_selection_changed)
	var idx := _page.textures.find(_target)
	if idx >= 0 and _project.frames.has(_page) and _dirty.has_area():
		_commit_result(idx)
	_target = null
	_page = null
	_project = null


func _commit_result(idx: int) -> void:
	if _page.can_use_patch(idx, _dirty):
		var patch := _read_patch()
		if patch != null:
			_project.commit_gpu_patch(_page, idx, _dirty, patch)
			return

	# Wide strokes and failed partial reads use the full texture.
	var result := _target.get_image()
	if result != null:
		_project.commit_gpu_layer(_page, idx, result)
	else:
		_page.set_layer(idx, _page.layers[idx])


func _read_patch() -> Image:
	var region := DrawableTexture2D.new()
	region.setup(_dirty.size.x, _dirty.size.y, DrawableTexture2D.DRAWABLE_FORMAT_RGBA8)
	_read_region.set_shader_parameter("origin", _dirty.position)
	var rect := Rect2i(Vector2i.ZERO, _dirty.size)
	region.blit_rect(rect, _target, Color.WHITE, 0, _read_region)
	return region.get_image()


func generate_filter() -> Texture2D:
	var img := original_stamp.get_image() if original_stamp != null else null
	if img == null:
		return null
	var size_px := original_stamp.get_height() * maxi(width * 2, 10)
	var key := [img.get_size(), img.get_format(), img.get_data(), size_px, hardness]
	if filter != null and _filter_key == key:
		return filter
	# The headless renderer can return a shared template image.
	img = img.duplicate()
	img.resize(size_px, size_px)
	var center = Vector2(size_px * 0.5, size_px * 0.5)
	var radius = size_px * 0.5 * sqrt(2)
	var feather = 1.0 - hardness
	var inner = radius * (1 - feather)

	for y in size_px:
		for x in size_px:
			var distance = center.distance_to(Vector2(x + 0.5, y + 0.5))

			var falloff = 0.0
			if distance <= inner:
				falloff = 1.0
			elif distance < radius:
				falloff = pow(1.0 - (distance - inner) / (radius - inner), 3)
			else:
				falloff = 0

			var src = img.get_pixel(x, y)
			var final_alpha = src.a * falloff
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, final_alpha))

	_filter_key = key
	filter = ImageTexture.create_from_image(img)
	# The high-resolution texture still determines spacing. Resize its CPU copy once.
	_cache_mask(img)
	return filter


func _cache_mask(img: Image) -> void:
	var scale_factor := float(width) / filter.get_width()
	img.resize(
		maxi(1, int(filter.get_width() * scale_factor)),
		maxi(1, int(filter.get_height() * scale_factor)),
		Image.INTERPOLATE_LANCZOS
	)
	_mask = ImageTexture.create_from_image(img)
	_mask_width = width
	_mask_source = filter


func _place_stamp(_position: Vector2) -> void:
	# Width-only changes keep the existing texture and its original spacing.
	if _mask_width != width or _mask_source != filter:
		_cache_mask(filter.get_image())
	var size := Vector2i(_mask.get_size())
	var origin := Vector2i(_position - Vector2(size) * 0.5)
	var rect := Rect2i(origin, size)
	var clipped := rect.intersection(Rect2i(Vector2i.ZERO, Vector2i(_target.get_size())))
	if clipped.has_area():
		_dirty = _dirty.merge(clipped) if _dirty.has_area() else clipped
		_target.blit_rect(rect, _mask, Color.WHITE, 0, _material)
