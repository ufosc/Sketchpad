class_name Page
extends Resource

signal page_update
signal structure_requested(page: Page, changes: Array[LayerChange], adding: bool)

static var _copy_patch: ShaderMaterial

@export var layers: Array[Image] = []
@export var names: Array[String] = []

var textures: Array[DrawableTexture2D] = []
var _stroke_buffer: Image
var _layer_ids: Array[int] = []


static func _upload_layer(target: DrawableTexture2D, image: Image) -> void:
	if target.get_size() != Vector2(image.get_size()):
		target.setup(image.get_width(), image.get_height(), DrawableTexture2D.DRAWABLE_FORMAT_RGBA8)
	# CPU commits replace every channel, including RGB under fully transparent pixels.
	var source := image
	if image.get_format() != Image.FORMAT_RGBA8 or image.has_mipmaps():
		source = image.duplicate()
		source.clear_mipmaps()
		source.convert(Image.FORMAT_RGBA8)
	RenderingServer.texture_2d_update(target.get_rid(), source, 0)


# Saved pages contain images and names only. Rebuild before indexed edits as well as display.
func _ensure_textures() -> void:
	while textures.size() < layers.size():
		var idx := textures.size()
		var target := DrawableTexture2D.new()
		_upload_layer(target, layers[idx])
		textures.append(target)
		_layer_ids.append(target.get_instance_id())
		if idx >= names.size():
			names.append("layer " + str(idx))


func _init(w: int = 0, h: int = 0) -> void:
	if w != 0 and h != 0:
		create_layer(w, h, Color.WHITE)
		create_layer(w, h)
		print("[Page] Page created")


## Creates a layer in the page. [br]
## [param w] - Width of layer. [br]
## [param h] - Height of layer. [br]
## [param c] - Color of background. Defaults to transparent.
func create_layer(w: int, h: int, c: Color = Color.TRANSPARENT, idx: int = -1) -> void:
	_ensure_textures()
	if idx == -1:
		idx = layers.size()
	if idx < 0 or idx > layers.size() or w <= 0 or h <= 0:
		return
	var image := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	image.fill(c)
	var changes: Array[LayerChange] = [LayerChange.new(idx, image, "layer " + str(layers.size()))]
	_request_change(changes, true)
	_stroke_buffer = image


## Return live targets. Publish CPU edits through set_layer(), including in-place edits.
func get_content() -> Array[DrawableTexture2D]:
	_ensure_textures()
	return textures


## Updates Page contents with live textures.
func set_content() -> void:
	for i in range(layers.size()):
		if i < textures.size():
			layers[i] = textures[i].get_image()
	page_update.emit()


## Updates layer content with provided image.[br]
## [param idx] - Index of layer. [br]
## [param image] - Image to replace layer with.
func set_layer(idx: int, image: Image) -> void:
	if idx < 0 or idx >= layers.size() or not image:
		return
	_ensure_textures()
	layers[idx] = image
	_upload_layer(textures[idx], image)
	page_update.emit()


## Two history patches should occupy less space than a full layer.
func can_use_patch(idx: int, rect: Rect2i) -> bool:
	var layer := layers[idx]
	return (
		layer.get_format() == Image.FORMAT_RGBA8 and not layer.has_mipmaps()
		and rect.get_area() * 2 < layer.get_width() * layer.get_height()
	)


## Only this page's live working image may be edited in place. History entries
## hold independent patches, never the working image itself.
func apply_patch(idx: int, rect: Rect2i, patch: Image, gpu_current: bool = false) -> void:
	_ensure_textures()
	if idx < 0 or idx >= layers.size() or not patch or patch.get_size() != rect.size:
		return
	if not Rect2i(Vector2i.ZERO, layers[idx].get_size()).encloses(rect):
		return
	var current := layers[idx]
	if _stroke_buffer != current or layers.count(current) > 1:
		# A detached buffer can be recycled only if no other layer or reader owns it.
		if not _stroke_buffer or _stroke_buffer.get_reference_count() > 1 \
				or _stroke_buffer.get_size() != current.get_size():
			_stroke_buffer = Image.create_empty(
				current.get_width(), current.get_height(), false, Image.FORMAT_RGBA8
			)
		_stroke_buffer.blit_rect(current, Rect2i(Vector2i.ZERO, current.get_size()), Vector2i.ZERO)
	_stroke_buffer.blit_rect(patch, Rect2i(Vector2i.ZERO, rect.size), rect.position)
	layers[idx] = _stroke_buffer
	if gpu_current:
		page_update.emit()
	else:
		_upload_patch(idx, rect, patch)


## Publish the updated CPU image, uploading only the pixels changed by the stroke.
func set_patched_layer(idx: int, image: Image, rect: Rect2i) -> void:
	_ensure_textures()
	if image.get_format() != Image.FORMAT_RGBA8 or rect.size == image.get_size():
		set_layer(idx, image)
		return
	layers[idx] = image
	_upload_patch(idx, rect, image.get_region(rect))


func _upload_patch(idx: int, rect: Rect2i, pixels: Image) -> void:
	if not _copy_patch:
		_copy_patch = ShaderMaterial.new()
		_copy_patch.shader = preload("res://system/page/copy_patch.gdshader")
	var patch := ImageTexture.create_from_image(pixels)
	textures[idx].blit_rect(rect, patch, Color.WHITE, 0, _copy_patch)
	page_update.emit()


## Flattens the page into a single page. [br]
## Useful for exports and thumbnails.
func flatten() -> Image:
	if not layers.is_empty():
		var out = layers[0].duplicate()
		for i in range(1, len(layers)):
			var img = layers[i]
			out.blend_rect(img, Rect2(Vector2.ZERO, img.get_size()), Vector2.ZERO)
		return out
	return null


## Updates the name of a layer
func rename(idx: int, new_name: String) -> void:
	names[idx] = new_name
	page_update.emit()


# Detached layers keep their pixels and runtime identity, not a GPU texture.
class LayerChange:
	var index: int
	var id: int = 0
	var image: Image
	var label: String

	func _init(at: int, pixels: Image = null, title: String = "") -> void:
		index = at
		image = pixels
		label = title


func delete_layer(idx: int) -> void:
	delete_layers([idx])


func delete_layers(indices: Array[int]) -> void:
	_ensure_textures()
	var changes: Array[LayerChange] = []
	var sorted := indices.duplicate()
	sorted.sort()
	for idx in sorted:
		if idx < 0 or idx >= layers.size() or (not changes.is_empty() and changes[-1].index == idx):
			return
		var change := LayerChange.new(idx)
		change.id = _layer_ids[idx]
		changes.append(change)
	_request_change(changes, false)


func insert_layer(idx: int, layer: Image, new_name: String) -> void:
	insert_layers(idx, [layer], [new_name])


func insert_layers(idx: int, images: Array[Image], labels: Array[String]) -> void:
	if idx < 0 or idx > layers.size():
		return
	_ensure_textures()
	var changes: Array[LayerChange] = []
	for i in images.size():
		if not images[i] or images[i].is_empty():
			return
		var title := (
			labels[i] if i < labels.size() and not labels[i].is_empty() else "layer " + str(idx + i)
		)
		changes.append(LayerChange.new(idx + i, images[i].duplicate(), title))
	_request_change(changes, true)


func _request_change(changes: Array[LayerChange], adding: bool) -> void:
	if changes.is_empty():
		return
	if structure_requested.has_connections():
		structure_requested.emit(self, changes, adding)
	else:
		apply_structure(changes, adding)


# Insert in ascending order and remove in reverse, notifying observers only once.
func apply_structure(changes: Array[LayerChange], adding: bool) -> void:
	for i in changes.size():
		var item := changes[i]
		if adding:
			if item.index > layers.size() + i or not item.image:
				return
		elif _layer_ids.find(item.id) != item.index:
			return
	for i in changes.size():
		var item := changes[i if adding else -1 - i]
		var idx := item.index
		if adding:
			var target := DrawableTexture2D.new()
			_upload_layer(target, item.image)
			if item.id == 0:
				item.id = target.get_instance_id()
			layers.insert(idx, item.image)
			textures.insert(idx, target)
			names.insert(idx, item.label)
			_layer_ids.insert(idx, item.id)
			item.image = null
		else:
			item.image = layers[idx]
			item.label = names[idx]
			if item.image == _stroke_buffer:
				_stroke_buffer = null
			layers.remove_at(idx)
			textures.remove_at(idx)
			names.remove_at(idx)
			_layer_ids.remove_at(idx)
	page_update.emit()


func layer_id(idx: int) -> int:
	_ensure_textures()
	return _layer_ids[idx] if idx >= 0 and idx < _layer_ids.size() else 0


func find_layer(id: int) -> int:
	return _layer_ids.find(id)
