extends SceneTree

var failures := 0
var host
var scratch := OS.get_cache_dir().path_join("wardrobe-ui-" + Crypto.new().generate_random_bytes(8).hex_encode())

func _init() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func _layout() -> void:
	for i in 4: await process_frame

func _press(id: String) -> void:
	var button := host.find_child(id, true, false) as Button
	check(button != null and not button.disabled, "available " + id)
	if button == null or button.disabled: return
	button.pressed.emit()
	await _layout()

func _series(slug: String) -> void:
	if host.compact:
		var picker := host.find_child("SeriesPicker", true, false) as OptionButton
		var index := WardrobeCatalog.titles.keys().find(slug) if slug != "pair" else picker.item_count - 1
		picker.select(index)
		picker.item_selected.emit(index)
		await _layout()
	else:
		await _press("Series_" + slug)
	check(host.midnight.fitting_room.series == slug, "switch series " + slug)
	var page := host.find_child("CollectionPage", true, false) as Control
	for button in page.find_children("*", "Button", true, false):
		var r: Rect2 = button.get_global_rect()
		check(r.position.x >= 0 and r.end.x <= host.size.x + 1, "fit %s %s" % [button.name,r])
		if host.compact:
			check(r.size.y >= 44 and r.size.x >= 44, "touch target " + button.name)

func _buy(id: String) -> void:
	await _press("Preview_" + id)
	var before: int = host.practice_store.state.progress.balance
	await _press("BuyItem")
	check(host.practice_store.state.progress.balance == before, "no spend before confirmation")
	var popup := host.find_child("ConfirmUnlock", true, false) as PopupPanel
	check(popup.visible and Rect2i(Vector2i.ZERO, root.size).encloses(Rect2i(popup.position, popup.size)), "confirmation fits")
	await _press("CancelBuy")
	check(host.practice_store.state.progress.balance == before and id not in host.practice_store.state.progress.owned, "no spend after cancel")
	await _press("BuyItem")
	await _press("ConfirmBuy")
	check(id in host.practice_store.state.progress.owned, "owned " + id)

func _run() -> void:
	root.gui_embed_subwindows = true
	root.mode = Window.MODE_WINDOWED
	DirAccess.make_dir_recursive_absolute(scratch)
	for dimensions in [Vector2i(1280,720),Vector2i(360,640)]:
		root.size = dimensions
		await _layout()
		for locale in ["en","zh_CN"]:
			var profile := LocalProfile.default_profile()
			profile.settings.language = locale
			profile.settings.music_volume = 0
			profile.settings.sound_enabled = false
			host = load("res://scenes/main.tscn").instantiate()
			host.deepseek_review.service_url = ""
			host.profile_path = scratch.path_join(locale+str(dimensions.x)+".cfg")
			LocalProfile.save_profile(profile,host.profile_path)
			root.add_child(host)
			await _layout()
			host.set_process(false)
			host.practice_store.state.progress.balance = 500
			var browse := host.find_child("BrowseCollections", true, false) as Button
			check(browse != null and browse.text.contains(ProjectSettings.get_setting("application/config/version")), "show release version")
			check(browse.get_global_rect().size.y >= (44 if host.compact else 36), "collection shortcut height")
			await _press("BrowseCollections")
			await _press("RewardsBack")
			await _press("HomeCollection")
			for slug in WardrobeCatalog.titles:
				await _series(slug)
				var items: Dictionary = WardrobeCatalog.sets[slug]
				for slot in WardrobeCatalog.SLOTS:
					for id in items[slot]:
						check(host.find_child("Preview_"+id,true,false) != null,"visible thumbnail "+id)
			await _series("pair")
			await _press("Preview_zodiac_dragon")
			await _press("Preview_stars_pisces")
			check(host.find_child("EquipItem",true,false) == null, "locked pair")
			await _press("GetPairPart")
			await _press("SetGoal")
			check(host.practice_store.state.progress.target == "zodiac_dragon", "track chosen back")
			await _buy("zodiac_dragon")
			await _series("stars")
			await _buy("stars_pisces")
			await _series("pair")
			await _press("EquipItem")
			await _series("heist")
			await _buy("heist_vault")
			await _press("EquipItem")
			await _series("lunar")
			await _buy("lunar_astronaut")
			await _press("NextPose")
			check(host.midnight.fitting_room.pose == 1, "preview second pose")
			await _press("ToggleMix")
			await _press("EquipItem")
			var reopened := PracticeStore.new(host.practice_store.base_path)
			var p: Dictionary = reopened.state.progress
			check(p.balance == 0 and p.tables == "heist_vault" and p.skins == "lunar_astronaut" and p.backs == "zodiac_dragon+stars_pisces", "mixed loadout, persisted exact debit")
			await _press("RewardsBack")
			var art := host.find_child("MenuTablePreviewTexture", true, false) as TextureRect
			check(art.texture == MidnightViews.texture(p.tables,null), "home previews equipped table")
			await _press("HomeFreePlayButton")
			await _press("ConfigStartButton")
			check(host._character_texture(0) == MidnightViews.texture(p.skins,null) and host._character_texture(1) == host.CHARACTER_TEXTURES[1], "only player changes")
			var first := host._card_view(host.game.players[0].hole_cards[0], false) as Control
			var second := host._card_view(host.game.players[1].hole_cards[0], false) as Control
			check(first.get_child(0) is CollectionBack and second.get_child(0) is CollectionBack, "both concealed")
			check(first.get_child(0).base == second.get_child(0).base and first.get_child(0).sign == second.get_child(0).sign, "same pair for all cards")
			first.free()
			second.free()
			# Use the actual rules to award the pot without requiring favorable cards.
			for i in 10:
				if host.game.stage == TableState.STAGE_HAND_OVER: break
				var actor: int = host.game.current_player_index
				var legal: Array = host.game.get_legal_actions(actor).actions
				var move := "fold" if actor != 0 else ("check" if "check" in legal else "call")
				check(host.game.apply_action(move), "legal action in victory probe")
			check(host.game.stage == TableState.STAGE_HAND_OVER, "uncontested win")
			host._render_table()
			await _layout()
			check(host.find_child("OrbitChip0", true, false) != null, "astronaut celebrates the win")
			host._render_table()
			check(host.find_child("OrbitChip0", true, false) == null, "single celebration across redraws")
			host.queue_free()
			await _layout()
	if failures == 0: print("Wardrobe UI probes passed.")
	quit(failures)
