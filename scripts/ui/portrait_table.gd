class_name PortraitTable
extends RefCounted
## A single touch path via Godot buttons (mouse emulation on touchscreens).
## Game actions carry the rendered revision, including all-in confirmation.
var host: Control
var game: PokerRound
var revision: int
var views: PracticeViews

func _init(owner: Control) -> void:
	host = owner
	views = host.practice_views

func _button(text: String, id: String, callback: Callable, color := Color.TRANSPARENT) -> Button:
	var b := views._button(text,id,callback)
	b.custom_minimum_size = Vector2(44,46)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if color != Color.TRANSPARENT: host._apply_command_button_style(b,color)
	return b

func _label(text: String, font_size := 16, color := Color.WHITE) -> Label:
	var line := views._label(text,font_size,color)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return line

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation",5)
	parent.add_child(row)
	return row

func _column(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",5)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	return box

func _scroll(parent: Control) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	var box := _column(scroll)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	return box

func _shell(root: Control) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["top","bottom","left","right"]: margin.add_theme_constant_override("margin_"+edge,8)
	root.add_child(margin)
	return _column(margin)

func home() -> void:
	var shell := _shell(host)
	shell.name = "CompactHome"
	var box := _scroll(shell)
	box.add_theme_constant_override("separation",9)
	box.add_child(_label("♠  POKERGAME  ♦",30,host.COLOR_BRASS))
	var art: TextureRect = host._texture_rect(host.MENU_PREVIEW_TEXTURE,TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	art.custom_minimum_size.y = 95
	box.add_child(art)
	for entry in [["新手教程","HomeTutorialButton","tutorial"],["自由对战","HomeFreePlayButton","free"],["练习对局","HomePracticeButton","practice"]]:
		box.add_child(_button(tr(entry[0]),entry[1],host._open_mode.bind(entry[2])))
	var history := _row(box)
	history.add_child(_button(tr("牌局记录"),"HomeHistoryButton",host._show_history_view))
	history.add_child(_button(tr("统计与成就"),"HomeStatsButton",host._show_stats_view))
	host.midnight.home(box)
	var row := _row(box)
	row.add_child(_button(tr("玩法说明"),"MenuHelpButton",host._show_help))
	row.add_child(_button(tr("设置"),"SettingsButton",host._show_settings_popup))

func render(root: Control) -> void:
	game = host.game
	revision = host._table_revision
	var box := _shell(root)
	var top := _row(box)
	var number := "#%d%s · %d/%d" % [game.hand_number,"/10" if MatchConfig.is_night(host.current_mode) else "",game.small_blind,game.big_blind]
	var info := _label(number,14,host.COLOR_BRASS)
	info.custom_minimum_size.x = 102
	info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(info)
	top.add_child(_button(tr("记录"),"LogButton",host._toggle_log))
	top.add_child(_button(tr("设置"),"SettingsButton",host._show_settings_popup))
	top.add_child(_button(MidnightViews.t("暂停","Pause"),"PauseToggleButton",host._toggle_pause))
	var table := _scroll(box)
	var count := game.players.size()-1
	var upper := _row(table)
	for i in range(1,mini(3,count)+1): _opponent(upper,i)
	if count > 3:
		var sides := _row(table)
		_opponent(sides,4)
		if count == 5:
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sides.add_child(spacer)
			_opponent(sides,5)
	_board(table)
	var hero := _row(table)
	hero.add_child(_avatar(0,55))
	for card in game.players[0].hole_cards: hero.add_child(_face(card,false))
	var stack := _label(tr("你")+" "+_role(0)+"\n%d" % game.players[0].stack,17,host.COLOR_BRASS)
	stack.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hero.add_child(stack)
	if host._tutorial_active():
		var step: Dictionary = host.tutorial_controller.current_step()
		table.add_child(_label(step.title+" · "+step.text,15,host.COLOR_CARD))
		if step.can_continue:
			box.add_child(_button(tr("继续"),"TutorialContinueButton",host._continue_tutorial.bind(step.id,revision)))
			return
	if game.stage == "hand_over":
		_settlement(box,table)
		return
	if host.current_mode == "practice" and host.pending_match_config.show_hints:
		table.add_child(_button(tr("提示"),"PracticeHintsButton",host._show_analysis_unavailable))
	if game.is_human_turn():
		_actions(box)
	else:
		var waiting := _label(host._status_message(),16,host.COLOR_BRASS)
		waiting.custom_minimum_size.y = 46
		box.add_child(waiting)

func _role(index: int) -> String:
	var roles := []
	for role in host._role_markers(index): roles.append(role.text)
	return "/".join(roles)

func _avatar(index: int, height: int) -> Control:
	var sheet: Texture2D = host._character_texture(index)
	var width := sheet.get_width()/4.0
	var region := Rect2(width*host._avatar_state(index),0,width,sheet.get_height())
	var avatar: TextureRect = host._texture_rect(host._atlas_texture(sheet,region),TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	avatar.custom_minimum_size = Vector2(height*0.82,height)
	host._celebrate_lunar_win(index,avatar)
	return avatar

func _opponent(parent: Control, index: int) -> void:
	var player: Dictionary = game.players[index]
	var panel := PanelContainer.new()
	panel.name = "Seat%dInfo" % index
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var active := game.current_player_index == index
	panel.add_theme_stylebox_override("panel",host._panel_style(host.COLOR_PANEL_DARK,host.COLOR_BRASS if active else host._edge_color(),2,2,Vector2(2,3)))
	parent.add_child(panel)
	var column := _column(panel)
	column.add_theme_constant_override("separation",0)
	var row := _row(column)
	row.add_child(_avatar(index,34))
	for card in player.hole_cards:
		var exposed: bool = game.stage == "hand_over" and not player.hand_result.is_empty()
		var view: Control = host._card_view(card,exposed,true)
		view.custom_minimum_size = Vector2(29,39) if exposed else Vector2(23,34)
		row.add_child(view)
	var action: String = host._action_label(player.last_action)
	if player.status == "out": action = tr("已出局")
	# Blind and raise actions already include the original amount. A refund
	# can reduce current_bet after that action without changing its label.
	if game.stage != "hand_over" and player.current_bet > 0 and player.last_action in ["Call","All-in"]:
		action += " %d" % player.current_bet
	column.add_child(_label("AI%d %s · %d" % [index,_role(index),player.stack],13,host.COLOR_BRASS if active else host.COLOR_CARD))
	column.add_child(_label(action if action != "" else "—",13,host._muted_color()))
	if player.status in ["folded","out"]: panel.modulate.a = 0.62

func _face(card: Dictionary, small: bool) -> Control:
	var view: Control = host._card_view(card,true,small)
	if host._tutorial_active() and host.tutorial_controller.completed and card in host.tutorial_controller.best_five():
		view.add_theme_stylebox_override("panel",host._panel_style(host.COLOR_BRASS,host.COLOR_BRASS,3,2,Vector2(1,1)))
	return view

func _board(table: Control) -> void:
	var stage := PanelContainer.new()
	stage.custom_minimum_size.y = 122
	stage.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	table.add_child(stage)
	var art: TextureRect = host._texture_rect(MidnightViews.texture(host.practice_store.state.progress.tables,host.TABLE_TEXTURE),TextureRect.STRETCH_SCALE)
	stage.add_child(art)
	var center := _column(stage)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	var total := game.total_pot()
	if game.stage == "hand_over":
		total = 0
		for pot in game.side_pots: total += pot.amount
	var line := "%s  ·  %s %d" % [host._stage_label(game.stage),tr("底池"),total]
	if game.is_human_turn() and game.get_to_call(0) > 0:
		line += "  ·  %s %d" % [tr("跟注"),mini(game.get_to_call(0),game.players[0].stack)]
	var caption := _label(line,16,host.COLOR_CARD)
	table.add_child(caption)
	table.move_child(caption,stage.get_index())
	var cards := _row(center)
	cards.name = "CommunityCards"
	for i in range(5):
		if i < game.community_cards.size():
			cards.add_child(_face(game.community_cards[i],true))
		else:
			var slot := ColorRect.new()
			slot.color = Color(0.01,0.07,0.05,0.42)
			slot.custom_minimum_size = Vector2(40,52)
			cards.add_child(slot)

func _actions(box: Control) -> void:
	var legal := game.get_legal_actions(0)
	if host.raise_expanded and "raise" in legal.actions:
		var controls := _row(box)
		var slider := HSlider.new()
		host.raise_slider = slider
		slider.name = "RaiseAmountSlider"
		slider.min_value = legal.min_raise_to
		slider.max_value = legal.max_raise_to
		slider.step = 1
		slider.value = maxi(legal.min_raise_to,host.raise_target)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.custom_minimum_size.y = 46
		var down := _button("−","Down",func(): slider.value -= game.big_blind)
		down.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		controls.add_child(down)
		controls.add_child(slider)
		var up := _button("+","Up",func(): slider.value += game.big_blind)
		up.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		controls.add_child(up)
		var confirm := _button("","RaiseConfirmButton",func(): _submit("raise",int(slider.value),revision))
		box.add_child(confirm)
		slider.value_changed.connect(func(amount):
			host.raise_target = int(amount)
			confirm.text = MidnightViews.t("加注到 %d · 补 %d","Raise to %d · Pay %d") % [amount,amount-game.players[0].current_bet])
		slider.value_changed.emit(slider.value)
	var row := _row(box)
	for action in ["fold","check","call","raise","all_in"]:
		if action not in legal.actions: continue
		var text := tr(HandShare.ACTIONS[action])
		if action == "call": text += " %d" % mini(game.get_to_call(0),game.players[0].stack)
		var id := "Action_"+str(action)
		if action == "raise": id = "RaiseExpandButton"
		var button := _button(text,id,_submit.bind(action,0,revision),host.COLOR_DANGER if action == "fold" else host.COLOR_ACTION)
		if host._tutorial_active(): button.disabled = not host.tutorial_controller.allows_action(action,legal.min_raise_to)
		row.add_child(button)

func _submit(action: String, amount: int, stamp: int) -> void:
	if stamp != host._table_revision or not host._table_input_available(): return
	if action == "raise" and amount == 0:
		host.raise_expanded = not host.raise_expanded
		host._render_table()
		return
	var stack: int = game.players[0].stack
	if action == "all_in" or (action == "call" and game.get_to_call(0) >= stack) or (action == "raise" and amount >= stack+game.players[0].current_bet):
		var popup: PopupPanel = host._show_text_popup(tr("确认全下"),tr("这会投入你剩下的 %d 筹码。有人跟注后，就用剩余公共牌决定结果。") % stack,"AllInConfirm")
		popup.get_child(0).add_child(_button(tr("确认全下"),"ConfirmShove",func():
			popup.hide()
			if stamp != host._table_revision: return
			host._tutorial_all_in_explained = true
			host._on_action(action,amount,stamp),host.COLOR_DANGER))
		return
	host._on_action(action,amount,stamp)

func _settlement(box: Control, table: Control) -> void:
	if host._tutorial_active():
		box.add_child(host._tutorial_result_panel())
		return
	table.add_child(_label(host._status_message(),16,host.COLOR_CARD))
	for win in game.winners:
		table.add_child(_label("%s +%d · %s" % [host._seat_name(win.player_index),win.amount,tr(win.rank_name)],14))
	var delta := tr("本手筹码变化：%+d") % game.last_hand_human_delta
	if host._reward_delta > 0 and host.current_mode != "night": delta += MidnightViews.t(" · 积分 +%d"," · +%d points") % host._reward_delta
	box.add_child(_label(delta,16,host.COLOR_BRASS))
	var record := game.completed_hand_record()
	if not host._pending_records.is_empty() or not host._pending_matches.is_empty():
		box.add_child(_label(tr("牌谱未保存，可重试或清理旧牌谱"),14,host.COLOR_CARD))
		box.add_child(_button(tr("重试保存"),"PracticeSaveRetry",func(): host._retry_practice_saves(); host._render_table()))
	var row := _row(box)
	if not record.is_empty() and (not MatchConfig.is_night(host.current_mode) or game.match_over):
		row.add_child(_button(tr("复盘本手"),"ReplayCurrentHandButton",host._show_replay_view.bind(record)))
	if host.practice_store.saved(record.get("id","")): row.add_child(host._share_button(record))
	if game.match_over:
		row.add_child(_button(tr("返回首页"),"ReturnHome",host._confirm_leave.bind(false)))
	else:
		row.add_child(_button(tr("下一手"),"NextHand",host._next_hand))
