class_name Brush
extends Tool

static var _alpha_table: ImageTexture

@export var title: String = "Brush"
@export var original_stamp: Texture2D = PlaceholderTexture2D.new()

var width: int = 3
var hardness: float = 1.0
var scaling_filter: Image.Interpolation
var stamp_tex: Texture2D
var _stamp_key: Array = []
var _stroke: DrawableTexture2D
var _dirty: Rect2i
var _preview: Sprite2D
var _last_pos: Vector2
var _canvas: Canvas
var _project: Project
var _page: Page
var _layer: DrawableTexture2D
var _unpremultiply := ShaderMaterial.new()
var _ink := ShaderMaterial.new()
var _clear := ShaderMaterial.new()
var _preview_material := CanvasItemMaterial.new()


func _init() -> void:
	_clear.shader = preload("res://tools/brush/clear_stroke.gdshader")
	_unpremultiply.shader = preload("res://tools/brush/unpremultiply.gdshader")
	_ink.shader = preload("res://tools/brush/stamp.gdshader")
	_preview_material.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA


func _ready() -> void:
	stamp_tex = generate_stamp()


func on_pointer_down(_position: Vector2, canvas: Canvas) -> void:
	_finish_stroke()
	if not canvas._project or not stamp_tex or width <= 0:
		return
	var page := canvas._project.get_current_page()
	if not page or page.layers.is_empty():
		return
	_canvas = canvas
	_project = canvas._project
	_page = page
	_layer = page.get_content()[_project.current_layer]
	# Reuse a single surface for consecutive strokes of the same canvas size.
	if not _stroke or _stroke.get_size() != Vector2(_project.width, _project.height):
		_stroke = DrawableTexture2D.new()
		_stroke.setup(
			_project.width, _project.height, DrawableTexture2D.DRAWABLE_FORMAT_RGBA8,
			Color(0, 0, 0, 0)
		)
	elif _dirty.has_area():
		_stroke.blit_rect(_dirty, stamp_tex, Color.WHITE, 0, _clear)
	_dirty = Rect2i()
	_preview = Sprite2D.new()
	_preview.centered = false
	_preview.texture = _stroke
	_preview.material = _preview_material
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	canvas.dynamic_node.add_child(_preview)
	_project.finish_pending_edit.connect(_finish_stroke)
	_project.new_current_page.connect(_on_selection_changed)
	_project.new_current_layer.connect(_on_selection_changed)
	_last_pos = _position
	_place_stamp(_last_pos)


func _on_selection_changed(_value: Variant) -> void:
	if _project.get_current_page() != _page or _page.textures.find(_layer) != _project.current_layer:
		_finish_stroke()


func on_pointer_move(_position: Vector2, canvas: Canvas) -> void:
	if not _project or canvas != _canvas or canvas._project != _project or width <= 0:
		return
	var delta = _last_pos - _position
	var dist = delta.length()
	if dist == 0.0:
		return
	var dir = delta / dist
	var step := float(width) / stamp_tex.get_width() * 10
	var t = 0.0
	while t <= dist:
		if (dir * t).length() > step:
			_place_stamp(_last_pos + dir * t)
			_last_pos = _position
		t += step


func on_pointer_up(_position: Vector2, _canvas: Canvas) -> void:
	_finish_stroke()


func _finish_stroke() -> void:
	if not _project:
		return
	_project.finish_pending_edit.disconnect(_finish_stroke)
	_project.new_current_page.disconnect(_on_selection_changed)
	_project.new_current_layer.disconnect(_on_selection_changed)
	if is_instance_valid(_preview):
		_preview.free()
	var idx := _page.textures.find(_layer)
	if idx >= 0 and _project.frames.has(_page) and _dirty.has_area():
		var patch := _read_stroke()
		if patch:
			_project.commit_stroke(_page, idx, _dirty, patch)
		else:
			push_error("Unable to read brush stroke after retry")
			Toast.show_message("Brush stroke could not be saved. Please redraw it.")
	_preview = null
	_layer = null
	_page = null
	_project = null
	_canvas = null


# Cache Godot's exact RGBA8 rounding once. Shader division can differ at half steps.
static func _make_alpha_table() -> ImageTexture:
	var table := Image.create_empty(256, 256, false, Image.FORMAT_R8)
	for alpha in 256:
		for channel in 256:
			var color := Color8(channel, 0, 0, alpha)
			if alpha > 0:
				color.r /= color.a
			table.set_pixel(channel, alpha, color)
	return ImageTexture.create_from_image(table)


# Crop and convert in one GPU pass before transferring pixels to the CPU.
func _read_stroke() -> Image:
	var patch := _read_region()
	if _valid_rgba(patch, _dirty.size):
		return patch

	# Reading the original surface bypasses the temporary target and conversion shader.
	for attempt in 2:
		var full := _read_full()
		if _valid_rgba(full, Vector2i(_stroke.get_size())):
			patch = full.get_region(_dirty)
			for y in patch.get_height():
				for x in patch.get_width():
					var color := patch.get_pixel(x, y)
					if color.a > 0.0:
						color.r /= color.a
						color.g /= color.a
						color.b /= color.a
						patch.set_pixel(x, y, color)
			return patch
	return null


static func _valid_rgba(image: Image, size: Vector2i) -> bool:
	return (
		image != null and not image.is_empty()
		and image.get_size() == size and image.get_format() == Image.FORMAT_RGBA8
	)


func _read_full() -> Image:
	return _stroke.get_image()


func _read_region() -> Image:
	var region := DrawableTexture2D.new()
	region.setup(_dirty.size.x, _dirty.size.y, DrawableTexture2D.DRAWABLE_FORMAT_RGBA8)
	if not _alpha_table:
		_alpha_table = _make_alpha_table()
	_unpremultiply.set_shader_parameter("alpha_table", _alpha_table)
	_unpremultiply.set_shader_parameter("origin", _dirty.position)
	region.blit_rect(Rect2i(Vector2i.ZERO, _dirty.size), _stroke, Color.WHITE, 0, _unpremultiply)
	return region.get_image()


func generate_stamp() -> Texture2D:
	var img := original_stamp.get_image() if original_stamp != null else null
	if img == null:
		return null
	var size_px := original_stamp.get_height() * maxi(width * 2, 10)
	# Compare the small template before resizing, including edits to the same resource.
	var key := [img.get_size(), img.get_format(), img.get_data(), size_px, hardness, scaling_filter]
	if stamp_tex != null and _stamp_key == key:
		return stamp_tex
	# The headless renderer can return a shared template image.
	img = img.duplicate()
	img.resize(size_px, size_px, scaling_filter)
	var center = Vector2(size_px * 0.5, size_px * 0.5)
	var radius = size_px * 0.5 * sqrt(2)
	var feather = 1.0 - hardness
	var inner = radius * (1 - feather)

	for y in size_px:
		for x in size_px:
			var distance = center.distance_to(Vector2(x + 0.5, y + 0.5))

			var transparency = 0.0
			if distance <= inner:
				transparency = 1.0
			elif distance < radius:
				transparency = pow(1.0 - (distance - inner) / (radius - inner), 3)
			else:
				transparency = 0

			var src := img.get_pixel(x, y)
			img.set_pixel(x, y, Color(src, src.a * transparency))

	_stamp_key = key
	stamp_tex = ImageTexture.create_from_image(img)
	return stamp_tex


# Match the Compatibility rasterizer's 8-bit subpixel grid, including ties to even.
static func _snap_subpixel(value: float) -> float:
	var scaled := value * 256.0
	var lower := floorf(scaled)
	if scaled - lower == 0.5:
		return (lower + absi(int(lower) % 2)) / 256.0
	return roundf(scaled) / 256.0


func _place_stamp(position: Vector2) -> void:
	var center := Vector2(_snap_subpixel(position.x), _snap_subpixel(position.y))
	var top_left := center - Vector2.ONE * (width * 0.5)
	# Blits take integer bounds. Preserve the fractional displacement for nearest sampling.
	var origin := Vector2i((top_left - Vector2.ONE * 0.5).ceil())
	var rect := Rect2i(origin, Vector2i(width, width))
	var visible := rect.intersection(Rect2i(0, 0, _project.width, _project.height))
	if not visible.has_area():
		return
	_dirty = _dirty.merge(visible) if _dirty.has_area() else visible
	_ink.set_shader_parameter("offset", (Vector2(origin) - top_left) / width)
	_stroke.blit_rect(rect, stamp_tex, EditorState.color, 0, _ink)
