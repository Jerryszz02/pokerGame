extends SceneTree

var failures := 0
var path := OS.get_cache_dir().path_join("night-" + Crypto.new().generate_random_bytes(8).hex_encode())

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _init() -> void:
	var p := Progression.fresh()
	var monday := Progression.week(Progression.today())
	for day in range(monday, monday + 7):
		Progression.check_in(p, day)
		Progression.check_in(p, day)
		for i in range(10):
			var entry := {"config":MatchConfig.DEFAULTS,"settled_day":day,"net_change":-10,"hand_start_stack":1000,"rank_value":-1}
			Progression.on_hand(p, entry)
			Progression.review(p, entry, day)
			Progression.review(p, entry, day)
		check(Progression.period(p, day, false).reviews == 10, "unique reviews")
	check(p.balance == 310, "week cap via reviews despite losing all hands")
	Progression.check_in(p, monday)
	check(p.balance == 310, "rollback")
	for k in range(4):
		var day := monday + k * 7
		var test := Progression.fresh()
		var entry := {"config":MatchConfig.DEFAULTS,"settled_day":day,"net_change":599,"hand_start_stack":1400,"rank_value":3}
		var key: String = ["rank","best","total","peak"][Progression.theme(day,true)]
		if key == "total":
			entry.net_change = 1999
		Progression.on_hand(test, entry)
		var row := Progression.period(test,day,true)
		check(not row.paid.has(key+"2"), "one short: " + key)
		entry.net_change += 1
		entry.rank_value += 1
		Progression.on_hand(test, entry)
		check(row.paid.has(key+"2") and row.paid.has(key+"1") and row.paid.has(key+"0"), "all tiers: " + key)
	var delayed := PracticeStore.new(path+"-retry")
	var old := PokerRound.new()
	old.start_new_match(1,"simple")
	old.apply_action("fold")
	var record := old.completed_hand_record()
	record.settled_day = monday
	delayed.check_in(monday)
	delayed._disk_hand_count = PracticeStore.CAPACITY
	check(not delayed.commit_hand(record), "capacity holds submission")
	delayed.check_in(monday+8)
	delayed._disk_hand_count = 0
	check(delayed.commit_hand(record), "save old hand after midnight")
	for i in range(3):
		var rollback := record.duplicate(true)
		rollback.id = "rollback%d" % i
		check(delayed.commit_hand(rollback), "clock rollback still saves replay")
	delayed = PracticeStore.new(delayed.base_path)
	check(Progression.period(delayed.state.progress,monday,false).hands == 1 and delayed.state.progress.balance == 10,"only original retry counts after rollback")
	var store := PracticeStore.new(path)
	store.state.progress = p
	check(store.shop("buy","lantern") and not store.shop("buy","lantern"), "double purchase")
	check(store.shop("equip","lantern") and store.state.progress.balance == 270, "equip")
	check(store.enter_night("first", monday+6), "enter")
	check(not store.enter_night("second", monday+6), "no parallel entries")
	store = PracticeStore.new(path)
	check(store.recovered_entry and store.state.progress.balance == 270 and store.state.progress.backs == "lantern", "crash refund")
	check(not store.cancel_night("first", false), "no repeat refund")
	check(store.enter_night("second", monday+6), "retry")
	store.check_in(monday+7)
	check(store.cancel_night("second",false) and Progression.period(store.state.progress,monday+7,true).entries == 0, "cross-week refund")
	p = store.state.progress
	for i in range(3):
		var id := "win%d" % i
		check(Progression.enter(p,id,monday+7) and Progression.close(p,id,"win") and not Progression.close(p,id,"refund"), "unique terminal state")
	check(not Progression.enter(p,"fourth",monday+7) and p.balance == 320 and p.wins == 3 and p.owned.has("watch") and p.owned.has("fan"), "limit + trophies")
	check(Progression.enter(p,"tie",monday+14) and Progression.close(p,"tie","tie") and p.balance == 325 and Progression.period(p,monday+14,true).score == 1, "tie refund and score")
	check(PokerRound.night_result([{"stack":1000},{"stack":1000},{"stack":900}]) == "tie", "tied first")
	check(PokerRound.night_result([{"stack":900},{"stack":1000},{"stack":900}]) == "loss", "tied second")
	var game := PokerRound.new()
	game.start_new_match(1, "simple", {"mode":"night_practice", "show_hints":true})
	check(game.match_config == MatchConfig.night(false) and game.players.size() == 4, "fixed night config")
	for i in range(10):
		while game.stage != "hand_over":
			var legal := game.get_legal_actions(game.current_player_index)
			if not game.apply_action("check" if "check" in legal.actions else "call"): break
		check(store.commit_hand(game.completed_hand_record()), "saved night replay")
		game.start_next_hand()
	check(game.match_over and game.hands_completed == 10 and store.statistics().hands == 0, "ten hands only, separate stats")
	store.persistent = false
	check(not store.shop("buy","moon") and not store.enter_night("temp"), "ephemeral storage")
	if failures == 0: print("Progression tests passed.")
	quit(failures)
