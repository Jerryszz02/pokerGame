class_name SharePanel
extends ColorRect
## Only the allowlisted poster is attached to the export viewport.
const LINK := "https://jerryszz02.itch.io/poker-game"
var include_link := false
var host: Control
var record: Dictionary
var steps: Array
var cursor: int
var reveal := false
var poster: SubViewport
var plain: TextEdit
var preview: TextureRect
var status: Label
var toggle: Button
var selector: Label
var save: Button
var current_text := ""
var revision := 0

func open(owner: Control, hand: Dictionary) -> void:
	host = owner
	if not host.practice_store.saved(hand.id) or host.has_node("SharePanel"): return
	record = hand
	steps = HandShare.choices(record)
	cursor = steps.size()-1
	reveal = steps.is_empty()
	name = "SharePanel"
	color = Color("061b19")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(self)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+edge,10)
	add_child(margin)
	var box := VBoxContainer.new()
	margin.add_child(box)
	if not steps.is_empty():
		var row := _row(box)
		_button(row,"‹","Earlier",func(): _move(-1))
		selector = Label.new()
		selector.custom_minimum_size.x = 60
		selector.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(selector)
		_button(row,"›","Later",func(): _move(1))
		toggle = _button(row, "", "Reveal",func(): reveal = not reveal; _refresh())
	poster = SubViewport.new()
	poster.size = Vector2i(960,1200)
	poster.disable_3d = true
	add_child(poster)
	preview = host._texture_rect(poster.get_texture(),TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(preview)
	plain = TextEdit.new()
	plain.name = "ShareText"
	plain.editable = false
	plain.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	plain.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plain.visible = false
	box.add_child(plain)
	status = host.practice_views._label("",14,host.COLOR_BRASS)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(status)
	var link := CheckBox.new()
	link.text = MidnightViews.t("附上免费试玩链接","Include free play link")
	link.name = "IncludeLink"
	link.custom_minimum_size.y = 44
	link.toggled.connect(func(value): include_link = value; _refresh())
	box.add_child(link)
	var actions := _row(box)
	save = _button(actions,MidnightViews.t("保存 PNG","Save PNG"),"SavePNG",_save)
	_button(actions,MidnightViews.t("复制","Copy"),"CopyShare",_copy)
	_button(actions,MidnightViews.t("图文","Text"),"ShowText",func(): _text_mode(not plain.visible))
	_button(actions,MidnightViews.t("返回","Back"),"CloseShare",func(): queue_free())
	_refresh()

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(row)
	return row

func _button(row: Control, title: String, id: String, callback: Callable) -> Button:
	var button: Button = host.practice_views._button(title,id,callback)
	button.custom_minimum_size = Vector2(46,46)
	row.add_child(button)
	return button

func _move(direction: int) -> void:
	cursor = posmod(cursor+direction,steps.size())
	reveal = false
	_refresh()

func _text_mode(enabled: bool) -> void:
	plain.visible = enabled
	preview.visible = not enabled

func _refresh() -> void:
	if cursor >= 0:
		selector.text = "%d / %d" % [cursor+1,steps.size()]
		toggle.text = MidnightViews.t("提问图","Question") if reveal else MidnightViews.t("揭晓结果","Reveal")
	var index: int = steps[cursor] if cursor >= 0 else -1
	var lines := HandShare.result(record,index) if reveal else HandShare.question(record,index)
	current_text = "\n".join(lines) + "\nPokerGame"
	if include_link: current_text += "\n"+LINK
	plain.text = current_text
	status.text = MidnightViews.t("只在本机生成，不会自动发布。","Created locally. Nothing is posted.")
	for child in poster.get_children():
		poster.remove_child(child)
		child.queue_free()
	var canvas := host._background(host.MENU_BACKGROUND_TEXTURE,Color(0.01,0.07,0.06,0.87)) as Control
	canvas.theme = host.theme
	poster.add_child(canvas)
	var border := Panel.new()
	border.position = Vector2(30,30)
	border.size = Vector2(900,1140)
	border.add_theme_stylebox_override("panel",host._panel_style(Color(0.01,0.13,0.11,0.78),host.COLOR_BRASS,4,5,Vector2.ZERO))
	canvas.add_child(border)
	var gap := mini(130, int(690/maxi(1,lines.size()-2)))
	_line(canvas,lines[0],70,62,host.COLOR_BRASS)
	_line(canvas,lines[1],195,98,host.COLOR_CARD)
	for i in range(2,lines.size()):
		_line(canvas,lines[i],365+(i-2)*gap,mini(49,int(gap*0.68)),host.COLOR_CARD if i == 2 else Color.WHITE)
	_line(canvas,"◆   PokerGame   ◆",1046 if include_link else 1072,36,host.COLOR_BRASS)
	if include_link: _line(canvas,LINK,1100,28,host.COLOR_CARD)
	save.disabled = true
	revision += 1
	var version := revision
	poster.render_target_update_mode = SubViewport.UPDATE_ONCE
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		if version == revision and is_inside_tree(): save.disabled = false

func _line(canvas: Control, value: String, y: int, font_size: int, tint: Color) -> void:
	while font_size > 16 and host.UI_FONT.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x > 840:
		font_size -= 1
	var line := Label.new()
	line.text = value
	line.position = Vector2(50,y)
	line.size.x = 860
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_theme_font_size_override("font_size",font_size)
	line.add_theme_color_override("font_color",tint)
	canvas.add_child(line)

func _copy() -> void:
	DisplayServer.clipboard_set(current_text)
	_text_mode(true)
	plain.select_all()
	status.text = MidnightViews.t("若复制受限，可手动选择文字。","If blocked, select the text and copy manually.")

func _save() -> void:
	var image := poster.get_texture().get_image()
	if image != null and not image.is_empty():
		var filename := "PokerGame-%s.png" % ("result" if reveal else "question")
		if OS.has_feature("web"):
			JavaScriptBridge.download_buffer(image.save_png_to_buffer(),filename,"image/png")
			status.text = MidnightViews.t("若下载受限，请切换文字复制。","Download requested. Use Text if blocked.")
			return
		var folder := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
		if folder.is_empty(): folder = OS.get_user_data_dir()
		var path := folder.path_join(filename)
		var i := 1
		while FileAccess.file_exists(path):
			path = folder.path_join(filename.get_basename()+"-%d.png" % i)
			i += 1
		if image.save_png(path) == OK:
			status.text = path
			return
	_text_mode(true)
	status.text = MidnightViews.t("未能保存，请复制文字。","Save failed. Copy the text instead.")
