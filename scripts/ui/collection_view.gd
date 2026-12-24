class_name CollectionView
extends RefCounted
## Local fitting room. Only PracticeStore.shop commits an unlock or equipment change.
const Catalog := preload("res://scripts/game/wardrobe_catalog.gd")
const MATCH := "pair"
const SLOT_LABELS := {"backs":["卡背","Backs"], "tables":["牌桌","Tables"], "skins":["服装","Outfits"]}

var host: Control
var views: PracticeViews
var store: PracticeStore
var series := "midnight"
var focus := "backs"
var look := {}
var signs := {}
var mix := false
var gilded := false
var pose := 0

func _init(owner: Control) -> void:
	host = owner
	views = owner.practice_views
	store = owner.practice_store

static func _t(zh: String, en: String) -> String:
	return MidnightViews.t(zh, en)

static func _label(name: Array) -> String:
	return MidnightViews.label(name)

func open() -> void:
	var p: Dictionary = store.state.progress
	for slug in ["zodiac", "stars"]:
		if not Catalog.sets.has(slug): continue
		var backs: Array = Catalog.sets[slug].backs
		signs[slug] = backs.front()
		for id in backs:
			if id in p.owned:
				signs[slug] = id
				break
	if "+" in p.backs and not p.backs.ends_with("+gold"):
		var saved: PackedStringArray = p.backs.split("+")
		signs = {"zodiac":saved[0], "stars":saved[1]}
		_pick_series(MATCH)
		return
	var active: String = p.backs.get_slice("+", 0)
	if active == "": active = p.tables
	if active == "": active = p.get("skins", "")
	_pick_series(Catalog.series.get(active, "midnight"), active)

func _pick_series(slug: String, item: String = "") -> void:
	series = slug
	gilded = false
	pose = 0
	if series == MATCH:
		focus = "backs"
	else:
		var p: Dictionary = store.state.progress
		for slot in Catalog.SLOTS:
			var ids: Array = Catalog.sets[series][slot]
			var equipped: String = p.get(slot, "").get_slice("+", 0)
			look[slot] = equipped if equipped in ids else ids.front()
		focus = Catalog.slots.get(item, "backs")
		if item != "": look[focus] = item
		gilded = p.backs == look.backs + "+gold"
	_render()

func _pick_item(item: String) -> void:
	if series == MATCH:
		signs[Catalog.series[item]] = item
	else:
		pose = (pose + 1) % 4 if focus == "skins" and look.skins == item else 0
		focus = Catalog.slots[item]
		look[focus] = item
		gilded = store.state.progress.backs == look.backs + "+gold"
	_render()

func _selection() -> String:
	if series == MATCH: return signs.zodiac + "+" + signs.stars
	return look[focus] + ("+gold" if focus == "backs" and gilded else "")

func _action(op: String, item: String) -> void:
	store.shop(op, item)
	_render()

func _toggle_mix() -> void:
	mix = not mix
	_render()

func _toggle_gold() -> void:
	gilded = not gilded
	_render()

func _render() -> void:
	var p: Dictionary = store.state.progress
	var page := views._page(_t("牌室收藏    ·    %d 分","Collection    ·    %d pts") % p.balance,"CollectionPage")
	# Keep small captions and prices legible on the dark felt at phone scale.
	var face := FontVariation.new()
	face.base_font = host.UI_FONT
	face.variation_embolden = 0.45
	var text_theme := Theme.new()
	text_theme.default_font = face
	page.box.theme = text_theme
	page.footer.add_child(views._button(_t("返回首页","Home"),"RewardsBack",host._show_menu))
	for slot in Catalog.SLOTS:
		var restore := views._button(_label(SLOT_LABELS[slot]), "Reset"+slot, _action.bind("reset",slot))
		restore.text = _t("重置","Reset ") + restore.text
		restore.disabled = p.get(slot, "") == "" or not store.can_spend()
		restore.custom_minimum_size = Vector2(0,44)
		restore.add_theme_font_size_override("font_size", 13 if host.compact else 15)
		page.footer.add_child(restore)
	var content: BoxContainer = VBoxContainer.new() if host.compact else HBoxContainer.new()
	content.add_theme_constant_override("separation", 8 if host.compact else 22)
	page.body.add_child(content)
	_series_menu(content)
	var right := VBoxContainer.new()
	right.name = "Wardrobe"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation",6)
	content.add_child(right)
	_preview(right)
	_purchase(right)
	if series == MATCH:
		for slug in ["zodiac", "stars"]:
			_shelf(right, _label(Catalog.titles[slug]), Catalog.sets[slug].backs)
	else:
		var pack: Dictionary = Catalog.sets[series]
		var small_set: bool = not host.compact and pack.backs.size() == 3
		if not small_set: _shelf(right, _label(SLOT_LABELS.backs), pack.backs)
		var row: BoxContainer = VBoxContainer.new() if host.compact else HBoxContainer.new()
		row.add_theme_constant_override("separation", 8 if host.compact else 20)
		right.add_child(row)
		if small_set: _shelf(row, _label(SLOT_LABELS.backs), pack.backs, true)
		_shelf(row, _label(SLOT_LABELS.tables), pack.tables, small_set)
		_shelf(row, _label(SLOT_LABELS.skins), pack.skins, small_set)
		var status := _t("集齐本系列，免费解锁卡背金边","Collect the set to unlock gilded backs")
		if Catalog.complete(p,series): status = _t("已集齐 · 选中卡背可切换金边","Set complete · Select a back to toggle gilding")
		right.add_child(views._label(status,14,host._muted_color()))
	if not store.can_spend():
		right.add_child(views._label(_t("临时或只读存档，无法兑换或装备。","Temporary or read-only save. Unlocks and equipment are disabled."),14))
	elif OS.has_feature("web"):
		var note := views._label(_t("仅保存在此浏览器。清理站点数据会丢失进度。","Saved in this browser. Clearing site data erases progress."),14,host._muted_color())
		if host.compact:
			right.add_child(note)
		else:
			note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			page.footer.add_child(note)
	views._store_notice(right)

func _series_menu(parent: Control) -> void:
	var slugs := Catalog.titles.keys()
	if signs.size() == 2: slugs.append(MATCH)
	var labels := PackedStringArray()
	for slug in slugs:
		if slug == MATCH:
			labels.append(_t("本命卡背","Birth Pairs"))
		else:
			var count := Catalog.counts(store.state.progress,slug)
			labels.append("%s   %d/%d" % [_label(Catalog.titles[slug]), count.x, count.y])
	if host.compact:
		var picker := OptionButton.new()
		picker.name = "SeriesPicker"
		picker.custom_minimum_size.y = 46
		host._apply_command_button_style(picker,host.COLOR_ACTION)
		var menu := picker.get_popup()
		menu.add_theme_stylebox_override("panel",host._panel_style(host.COLOR_PANEL_DARK,host.COLOR_BRASS,2,1,Vector2(8,8)))
		menu.add_theme_stylebox_override("hover",host._panel_style(host.COLOR_ACTION,host.COLOR_BRASS,2,1,Vector2.ZERO))
		menu.add_theme_constant_override("v_separation",24)
		menu.add_theme_color_override("font_color",host.COLOR_CARD)
		for title in labels: picker.add_item(title)
		picker.select(slugs.find(series))
		picker.item_selected.connect(func(index: int): _pick_series(slugs[index]))
		parent.add_child(picker)
		return
	var nav := VBoxContainer.new()
	nav.add_theme_constant_override("separation",5)
	nav.custom_minimum_size.x = 221
	parent.add_child(nav)
	for i in slugs.size():
		var button := views._button(labels[i], "Series_"+slugs[i], _pick_series.bind(slugs[i]))
		button.add_theme_font_size_override("font_size",15)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 42
		var selected: bool = series == slugs[i]
		host._apply_command_button_style(button,host.COLOR_BRASS if selected else host.COLOR_SLOT)
		if selected:
			button.add_theme_color_override("font_color",host.COLOR_DEEP)
			button.add_theme_color_override("font_hover_color",host.COLOR_DEEP)
			button.add_theme_color_override("font_focus_color",host.COLOR_DEEP)
		nav.add_child(button)

func _art(slot: String, item: String, frame: int = 0) -> Control:
	if slot == "backs" and item != "": return CollectionBack.new(item)
	var tex: Texture2D
	if slot == "skins":
		tex = MidnightViews.texture(item,host.CHARACTER_TEXTURES[0])
		tex = host._atlas_texture(tex,Rect2(frame * 418, 122, 418, 630))
	elif slot == "tables":
		tex = MidnightViews.texture(item,host.TABLE_TEXTURE)
	else:
		tex = host._atlas_texture(host.CARD_COMPONENTS_TEXTURE,Rect2(735,40,330,455))
	var art: TextureRect = host._texture_rect(tex,TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return art

func _preview(parent: Control) -> void:
	var gallery := HBoxContainer.new()
	gallery.custom_minimum_size.y = 118 if host.compact else 148
	gallery.add_theme_constant_override("separation",6)
	parent.add_child(gallery)
	for slot in Catalog.SLOTS:
		var item: String = look.get(slot, "")
		if slot == focus:
			item = _selection()
		elif mix or series == MATCH:
			item = store.state.progress.get(slot,"")
		var tile := PanelContainer.new()
		tile.name = "Fitting_"+slot
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.size_flags_stretch_ratio = 1.85 if slot == "tables" else 1.0
		var border: Color = host.COLOR_BRASS if focus == slot else host._edge_color()
		tile.add_theme_stylebox_override("panel",host._panel_style(host.COLOR_DEEP,border,2,1,Vector2(5,5)))
		gallery.add_child(tile)
		tile.add_child(_art(slot,item,pose if focus == "skins" else 0))

func _purchase(parent: Control) -> void:
	var item := _selection()
	var p: Dictionary = store.state.progress
	var title: String
	var locked := ""
	var cost := -1
	if series == MATCH:
		title = _label(Catalog.names[signs.zodiac]) + " × " + _label(Catalog.names[signs.stars])
		for id in [signs.zodiac, signs.stars]:
			if id not in p.owned:
				locked = id
				break
	else:
		var base: String = look[focus]
		title = _label(Catalog.names[base])
		if base in p.owned:
			if gilded and focus == "backs": title += _t(" · 金边", " · Gilded")
		elif base in Catalog.TROPHIES:
			title += _t(" · 夜场累计 %d 胜", " · %d Night Cup wins") % Catalog.TROPHIES[base]
		else:
			cost = Catalog.price(p, base)
			if cost == 40 and series != "midnight": title += _t(" · 系列首张"," · First back")
			title += _t(" · %d 分"," · %d pts") % cost
	parent.add_child(views._label(title,17 if host.compact else 20,host.COLOR_BRASS))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation",6)
	parent.add_child(row)
	if locked != "":
		row.add_child(views._button(_t("前往解锁","View unlock"),"GetPairPart",_pick_series.bind(Catalog.series[locked],locked)))
		parent.add_child(views._label(_t("拥有上面两张卡背后，即可免费组合。","Own both backs to equip this pair for free."),14))
	elif Catalog.can_equip(p,item,focus):
		var on: bool = p.get(focus,"") == item
		var equip := views._button(_t("已装备","Equipped") if on else _t("装备","Equip"),"EquipItem",_action.bind("equip",item))
		equip.disabled = on or not store.can_spend()
		row.add_child(equip)
	elif cost >= 0:
		var buy := views._button(_t("解锁","Unlock"),"BuyItem",_confirm.bind(item,cost))
		buy.disabled = p.balance < cost or not store.can_spend()
		row.add_child(buy)
		var goal := views._button(_t("已设目标","Goal set") if p.target == item else _t("设为目标","Set goal"),"SetGoal",_action.bind("target",item))
		goal.disabled = p.target == item or not store.can_spend()
		row.add_child(goal)
	if series != MATCH:
		var mode := _t("查看整套","Full set") if mix else _t("搭配已装备","Try with gear")
		row.add_child(views._button(mode,"ToggleMix",_toggle_mix))
		if focus == "backs" and Catalog.complete(p,series):
			row.add_child(views._button(_t("普通版","Original") if gilded else _t("金边版","Gilded"),"ToggleGold",_toggle_gold))
		if focus == "skins":
			row.add_child(views._button(_t("换个动作","Next pose"),"NextPose",_pick_item.bind(item)))

func _confirm(item: String, cost: int) -> void:
	var balance: int = store.state.progress.balance
	var popup := PopupPanel.new()
	popup.name = "ConfirmUnlock"
	popup.theme = host.theme
	popup.add_theme_stylebox_override("panel",host._panel_style(host.COLOR_PANEL_DARK,host.COLOR_BRASS,2,2,Vector2(16,16)))
	host.add_child(popup)
	popup.popup_hide.connect(popup.queue_free)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 284 if host.compact else 380
	box.add_theme_constant_override("separation",12)
	popup.add_child(box)
	var title := views._label(_label(Catalog.names[item]),20,host.COLOR_BRASS)
	title.size.x = box.custom_minimum_size.x
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var preview := _art(Catalog.slots[item],item,pose)
	preview.custom_minimum_size.y = 138 if host.compact else 180
	box.add_child(preview)
	var text := _t("余额  %d → %d 分","Balance  %d → %d pts") % [balance,balance-cost]
	var summary := views._label(text,17)
	summary.size.x = box.custom_minimum_size.x
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(summary)
	var confirm: Button = host._command_button(_t("确认兑换 · %d 分","Unlock for %d pts") % cost,host.COLOR_BRASS,host.COLOR_DEEP)
	confirm.name = "ConfirmBuy"
	confirm.pressed.connect(func():
		popup.hide()
		if Catalog.price(store.state.progress,item) == cost: _action("buy",item)
		else: _render())
	box.add_child(confirm)
	box.add_child(views._button(_t("取消","Cancel"),"CancelBuy",popup.hide))
	popup.popup_centered()

func _shelf(parent: Control, title: String, entries: Array, large := false) -> void:
	var group := VBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.add_theme_constant_override("separation",3)
	var kind: String = Catalog.slots[entries.front()]
	if large:
		group.size_flags_stretch_ratio = {"backs":3.0, "tables":2.3, "skins":1.2}[kind]
	elif not host.compact and kind == "tables":
		group.size_flags_stretch_ratio = 1.55
	parent.add_child(group)
	group.add_child(views._label(title,14,host.COLOR_CARD))
	var shelf := HFlowContainer.new()
	shelf.add_theme_constant_override("h_separation", 4 if host.compact else 6)
	group.add_child(shelf)
	var p: Dictionary = store.state.progress
	for item in entries:
		var slot: String = Catalog.slots[item]
		var selected: bool = item in signs.values() if series == MATCH else look[focus] == item
		var tile := Button.new()
		tile.name = "Preview_" + item
		tile.tooltip_text = _label(Catalog.names[item])
		tile.accessibility_name = tile.tooltip_text
		tile.pressed.connect(_pick_item.bind(item))
		var width: int = {"backs":48, "skins":61, "tables":76}[slot] if host.compact else {"backs":56,"skins":69,"tables":102}[slot]
		if large:
			tile.custom_minimum_size = Vector2({"backs":100, "tables":236, "skins":111}[slot], 143)
		else:
			tile.custom_minimum_size = Vector2(width, 66 if host.compact else 76)
		var border: Color = host.COLOR_BRASS if selected else host._edge_color()
		var style: StyleBoxFlat = host._panel_style(host.COLOR_DEEP,border,2,2 if selected else 1,Vector2.ZERO)
		tile.add_theme_stylebox_override("normal",style)
		for state in ["pressed","hover","focus"]:
			tile.add_theme_stylebox_override(state,host._panel_style(host.COLOR_SLOT,host.COLOR_CARD,2,2,Vector2.ZERO))
		shelf.add_child(tile)
		var art := _art(slot,item)
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		art.offset_left = 4
		art.offset_top = 4
		art.offset_right = -4
		art.offset_bottom = -4
		tile.add_child(art)
		if item in p.owned:
			var equipped: bool = item in p.get(slot,"").split("+")
			var badge := Label.new()
			badge.text = "◆" if equipped else "✓"
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge.add_theme_font_size_override("font_size",13)
			badge.add_theme_color_override("font_color", host.COLOR_DEEP)
			badge.add_theme_stylebox_override("normal",host._panel_style(host.COLOR_BRASS if equipped else host.COLOR_CARD,Color.TRANSPARENT,2,1,Vector2(3,0)))
			tile.add_child(badge)
			badge.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT,Control.PRESET_MODE_MINSIZE)
