class_name CollectionBack
extends Control
## Renders a single player-selected back for every hidden card. No card data.
const GOLD := Color("#d6a453")
const IVORY := Color("#fff0b4")
const INK := Color("#090f16")

var base: Texture2D
var sign: Texture2D
var gilded := false

func _init(item: String) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var parts := item.split("+")
	base = MidnightViews.texture(parts[0], null)
	if parts.size() == 2:
		gilded = parts[1] == "gold"
		if not gilded: sign = MidnightViews.texture(parts[1], null)

func _draw() -> void:
	if base == null: return
	var scale_factor := minf(size.x / 128.0, size.y / 192.0)
	if scale_factor <= 0: return
	draw_set_transform((size - Vector2(128, 192) * scale_factor) / 2, 0, Vector2.ONE * scale_factor)
	draw_texture_rect(base, Rect2(0, 0, 128, 192), false)
	if gilded:
		draw_rect(Rect2(6, 6, 116, 180), INK, false, 6)
		draw_rect(Rect2(6, 6, 116, 180), GOLD, false, 4)
		draw_rect(Rect2(9, 9, 110, 174), IVORY, false, 1)
		for p in [Vector2(11,11),Vector2(117,11),Vector2(11,181),Vector2(117,181)]:
			_diamond(p, 8)
	elif sign != null:
		# The large upper emblem and the lower inlay both come from owned backs.
		# Keep the native corner ornaments and skip the frames in the two insets.
		draw_rect(Rect2(11, 11, 106, 170), INK)
		_inlay(base, Rect2(13, 13, 102, 100))
		_inlay(sign, Rect2(29, 115, 70, 64))
		for cx in [20,108]:
			_diamond(Vector2(cx,147), 6)
		_diamond(Vector2(64,114), 5)

func _inlay(tex: Texture2D, box: Rect2) -> void:
	draw_rect(box.grow(2), GOLD)
	draw_rect(box.grow(1), INK)
	draw_texture_rect_region(tex, box, Rect2(12, 22, 232, 340))

func _diamond(center: Vector2, radius: float) -> void:
	var points := PackedVector2Array()
	for v in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		points.append(center + v * radius)
	draw_colored_polygon(points, GOLD)
	draw_rect(Rect2(center - Vector2(2, 2), Vector2(4, 4)), IVORY)
