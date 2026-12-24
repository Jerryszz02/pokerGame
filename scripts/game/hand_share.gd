class_name HandShare
extends RefCounted
## Build from an allowlist. Never render a replay screen, labels, player names,
## public history notes or AI contexts into an export.
const ACTIONS := {"call":"跟注","raise":"加注","check":"让牌","fold":"弃牌","all_in":"全下"}
const STAGES := {"preflop":"翻前","flop":"翻牌","turn":"转牌","river":"河牌"}

static func _t(zh: String, en: String) -> String:
	return zh if TranslationServer.get_locale().begins_with("zh") else en

static func choices(record: Dictionary) -> Array:
	var result := []
	for i in range(1,record.frames.size()):
		var frame: Dictionary = record.frames[i]
		if not _hero_action(frame): continue
		var ctx: Variant = frame.get("decision_context")
		if not ctx is Dictionary or ctx.get("hero") != 0 or ctx.get("current_player_index") != 0: continue
		if frame.current_player_index != 0 or ctx.get("stage") != frame.stage or frame.stage not in STAGES: continue
		var round_before: PokerRound = DecisionSnapshot.restore(ctx)
		if round_before == null or not round_before.is_human_turn(): continue
		if round_before.players[0].hole_cards.size() != 2 or round_before.players[0].hole_cards != record.frames[0].players[0].hole_cards: continue
		if round_before.community_cards != frame.community_cards or round_before.hand_number != record.hand_number: continue
		if not _matches_before_action(ctx,record.frames[i-1]): continue
		if frame.action.type not in ctx.legal_actions: continue
		result.append(i)
	return result

static func _matches_before_action(ctx: Dictionary, before: Dictionary) -> bool:
	# A raise can bring action back to the same seat on an unchanged board.
	# Match the preceding replay frame using only public information.
	for key in ["stage","community_cards","current_player_index","pot","current_bet","min_raise",
			"button_index","small_blind_player_index","big_blind_player_index"]:
		if ctx[key] != before[key]: return false
	if ctx.players.size() != before.players.size(): return false
	for i in range(ctx.players.size()):
		for key in ["stack","current_bet","total_bet","status"]:
			if ctx.players[i][key] != before.players[i][key]: return false
	return true

static func _hero_action(frame: Dictionary) -> bool:
	var action: Variant = frame.get("action")
	return frame.type == "action" and action is Dictionary and action.get("actor") == 0 and ACTIONS.has(action.get("type"))

static func question(record: Dictionary, index: int) -> Array:
	if index not in choices(record): return []
	var ctx: Dictionary = record.frames[index].decision_context
	var hero: Dictionary = ctx.players[0]
	var largest := 0
	var all_in := []
	for i in range(1,ctx.players.size()):
		var other: Dictionary = ctx.players[i]
		if other.status in ["folded","out"]: continue
		largest = maxi(largest, other.stack + other.current_bet - hero.current_bet)
		if other.status == "all_in":
			# Street bets reset on the next board card, but the chips stay in the pot.
			if other.current_bet > 0:
				all_in.append("%s %s %d" % [_seat(i),GameLocalization.present("全下"),other.current_bet])
			else:
				all_in.append(_t("%s 已全下 · 累计 %d","%s all-in · %d total") % [_seat(i),other.total_bet])
	var position := "BTN+%d" % posmod(-int(ctx.button_index),ctx.players.size())
	if ctx.small_blind_player_index == 0: position = "SB"
	if ctx.big_blind_player_index == 0: position = "BB"
	if ctx.button_index == 0: position = "BTN / SB" if ctx.small_blind_player_index == 0 else "BTN"
	var options := []
	for action in ctx.legal_actions:
		options.append(GameLocalization.present(ACTIONS[action]))
	var lines := [_t("你会怎么打？","Your move?"), CardUtil.labels(hero.hole_cards),
		GameLocalization.present(STAGES[ctx.stage]) + "   " + CardUtil.labels(ctx.community_cards),
		_t("%s · 有效筹码 %d","%s · Effective stack %d") % [position,mini(hero.stack,largest)],
		_t("底池 %d · 跟注 %d","Pot %d · Call %d") % [ctx.pot,mini(ctx.to_call,hero.stack)]]
	lines.append_array(all_in)
	lines.append("  /  ".join(options))
	return lines

static func _seat(index: int) -> String:
	return _t("你","You") if index == 0 else _t("对手 %d","Seat %d") % index

static func result(record: Dictionary, index: int) -> Array:
	var final: Dictionary = record.frames.back()
	var lines := [_t("本手结果","Hand result"),CardUtil.labels(final.players[0].hole_cards),
		_t("公共牌  ","Board  ") + (CardUtil.labels(final.community_cards) if not final.community_cards.is_empty() else "—"),
		_t("净变化 %+d","Net %+d") % record.net_change]
	if index < 0:
		for i in range(record.frames.size()):
			if _hero_action(record.frames[i]): index = i
	if index >= 0 and _hero_action(record.frames[index]):
		var action: Dictionary = record.frames[index].action
		var value := int(action.get("raise_to",0)) if action.type == "raise" else int(action.get("paid",0))
		var parts := GameLocalization.present(ACTIONS[action.type]) + (" %d" % value if value else "")
		lines.append(_t("你的选择  ","You played  ") + parts)
	for frame in record.frames:
		if frame.type != "showdown": continue
		for i in range(1,frame.players.size()):
			var player: Dictionary = frame.players[i]
			if player.status in ["active","all_in"] and not player.hand_result.is_empty():
				lines.append(_seat(i) + "   " + CardUtil.labels(player.hole_cards))
		break
	for refund in record.refunds:
		lines.append(_t("退回 ","Refund ") + _seat(refund.player_index) + " +%d" % refund.amount)
	for i in range(record.pots.size()):
		var payouts := []
		for payout in record.pots[i].payouts:
			payouts.append("%s +%d" % [_seat(payout.player_index),payout.amount])
		lines.append(_t("池 %d  ","Pot %d  ") % (i+1) + " · ".join(payouts))
	return lines
