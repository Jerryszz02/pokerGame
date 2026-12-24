extends SceneTree

var failures := 0
var path := OS.get_cache_dir().path_join("night-" + Crypto.new().generate_random_bytes(8).hex_encode())

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _init() -> void:
	_recovery()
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

class InterruptedStore extends PracticeStore:
	var block_index := false

	func _atomic_write(file_path: String, value: Dictionary) -> bool:
		if block_index and file_path.ends_with("profile.json"): return false
		return super._atomic_write(file_path,value)

func _recovery() -> void:
	var interrupted := InterruptedStore.new(path+"-power")
	interrupted.check_in()
	var game := PokerRound.new()
	game.start_new_match(1,"simple")
	for i in range(3):
		game.apply_action("fold")
		interrupted.block_index = i == 2
		check(interrupted.commit_hand(game.completed_hand_record()) == (i < 2),"interrupt hand index")
		if i < 2: game.start_next_hand()
	var hand := game.completed_hand_record()
	var recovered := PracticeStore.new(interrupted.base_path)
	var balance: int = recovered.state.progress.balance
	check(Progression.period(recovered.state.progress,Progression.today(),false).hands == 3 and balance >= 10,"repair unindexed hand")
	check(recovered.delete_record(hand.id) and recovered.commit_hand(hand) and recovered.state.progress.balance == balance,"delete and retry")
	interrupted = InterruptedStore.new(recovered.base_path)
	check(interrupted.enter_night("power"), "ranked entry before interruption")
	game.start_new_match(3,"hard",MatchConfig.night(true),"power")
	while not game.match_over:
		while game.stage != "hand_over":
			var legal := game.get_legal_actions(game.current_player_index)
			if not game.apply_action("check" if "check" in legal.actions else "call"): break
		interrupted.block_index = game.match_over
		check(interrupted.commit_hand(game.completed_hand_record()) != game.match_over,"interrupt final index")
		if not game.match_over: game.start_next_hand()
	var result := PokerRound.night_result(game.players)
	for i in range(2):
		recovered = PracticeStore.new(interrupted.base_path)
		check(not recovered.recovered_entry and recovered.state.progress.events.power.status == result,"settle before refund")
		check(recovered.state.progress.balance == balance-10+{"win":25,"tie":10,"loss":0}[result],"pay once")
