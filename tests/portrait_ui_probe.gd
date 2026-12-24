extends SceneTree

var failures := 0
var host
var scratch := OS.get_cache_dir().path_join("night-ui-" + Crypto.new().generate_random_bytes(8).hex_encode())

func _init() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _layout() -> void:
	await process_frame
	await process_frame
	await process_frame

func _button(id: String) -> Button:
	var button := host.find_child(id,true,false) as Button
	check(button != null, "Missing " + id)
	if button == null: return Button.new()
	var rect := button.get_global_rect()
	check(rect.size.y >= 44 and rect.size.x >= 44 and rect.position.x >= -1 and rect.end.x <= host.size.x + 1, "Touch area %s %s in %s" % [id,rect,host.size])
	return button

func _press(id: String) -> void:
	var button := _button(id)
	check(not button.disabled, "Disabled " + id)
	button.pressed.emit()
	await _layout()

func _run() -> void:
	root.mode = Window.MODE_WINDOWED
	DirAccess.make_dir_recursive_absolute(scratch)
	for viewport in [Vector2i(360,640),Vector2i(390,844),Vector2i(430,932)]:
		root.size = viewport
		await _layout()
		for locale in ["en","zh_CN"]:
			host = load("res://scenes/main.tscn").instantiate()
			host.deepseek_review.service_url = ""
			host.profile_path = scratch.path_join(locale+str(viewport.x)+".cfg")
			var profile := LocalProfile.default_profile()
			profile.settings.language = locale
			profile.settings.music_volume = 0
			LocalProfile.save_profile(profile,host.profile_path)
			root.add_child(host)
			await _layout()
			check(host.compact and host.practice_store.state.progress.balance == 5,"compact + check in")
			await _press("HomeTasks")
			await _press("RewardsBack")
			await _press("HomeCollection")
			for item in WardrobeCatalog.names:
				check(MidnightViews.texture(item,null) != null, "missing texture " + item)
			await _press("Preview_fan")
			await _press("RewardsBack")
			await _press("HomeFreePlayButton")
			await _press("FewerAI")
			await _press("FewerAI")
			await _press("ConfigStartButton")
			check(host.game.players.size() == 2,"heads up")
			await _press("RaiseExpandButton")
			await _press("Up")
			var selected: int = host.raise_target
			await _press("PauseToggleButton")
			await _press("PauseResumeButton")
			check(host.raise_slider.value == selected,"retain selected raise")
			var old_revision: int = host._table_revision
			await _press("Action_fold")
			host._on_action("call",0,old_revision)
			check(host.game.stage == "hand_over","stale action ignored")
			var seat := host.find_child("Seat1Info",true,false) as PanelContainer
			var action := seat.get_child(0).get_child(-1) as Label
			check(action.text == host._action_label(host.game.players[1].last_action), "refund must not change displayed blind")
			await _press("ShareHand")
			var share := host.get_node("SharePanel") as SharePanel
			check(not share.reveal and not share.current_text.contains(SharePanel.LINK),"default private question")
			host.find_child("IncludeLink",true,false).button_pressed = true
			check(share.current_text.contains(SharePanel.LINK),"optional link")
			await _press("Reveal")
			check(share.reveal,"result opt in")
			await _press("CloseShare")
			await _press("ReplayCurrentHandButton")
			for i in range(host.practice_views.replay.frames.size()): host.practice_views._seek(i)
			check(host.practice_store.state.progress.balance >= 10,"full replay reward")
			await _press("ShareHand")
			await _press("CloseShare")
			await _press("ReplayCloseButton")
			host._show_menu()
			await _layout()
			await _press("HomeNight")
			var before: int = host.practice_store.state.progress.balance
			await _press("EnterRanked")
			check(host.practice_store.state.progress.balance == before,"no debit before confirmation")
			await _press("ConfirmEntry")
			check(host.game.match_config == MatchConfig.night(true) and host.practice_store.state.progress.balance == before-10,"ranked debit")
			await _press("PauseToggleButton")
			await _press("PauseQuitButton")
			await _press("ConfirmLeaveButton")
			var reopened := PracticeStore.new(host.practice_store.base_path)
			check(reopened.state.progress.active == "" and reopened.state.progress.balance == before-10, "forfeit no refund")
			await _press("HomeNight")
			await _press("EnterNightPractice")
			check(host.game.match_config == MatchConfig.night(false),"free night practice")
			host.queue_free()
			await _layout()
	if failures == 0: print("Portrait UI probes passed.")
	quit(failures)
