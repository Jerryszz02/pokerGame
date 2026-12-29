extends RefCounted
## Pure visible-state abstraction. Menus carry an explicit slot signature
## so a clipped min-raise cannot inherit a different size or an illegal move.
const Policy := preload("res://scripts/ai/master/policy.gd")
const ActionTree := Policy.ActionTree
const State := preload("res://scripts/ai/master_v2/state.gd")
const Storage := Policy.Table
const FORMAT := "m4-fine-coarse-1"
const MENU := "fold/passive/min/55/pot/jam-v1"
const FRACTIONS := [0.0,0.55,1.0]
var rows := {}
var shard := ""
var version := 1

static func options(g: PokerRound) -> Dictionary:
	var actions := ActionTree.actions(g,FRACTIONS)
	var slots := ""
	var s := g.current_player_index
	var legal := g.get_legal_actions(s)
	for a in actions:
		match a.action_type:
			"fold": slots += "f"
			"call","check": slots += "c" if a.action_type=="call" else "x"
			"all_in": slots += "j"
			"raise":
				var pot := g.total_pot()+g.get_to_call(s)
				if a.amount==legal.min_raise_to:
					slots += "m"
				elif a.amount==g.current_bet+roundi(pot*0.55):
					slots += "h"
				else:
					slots += "p"
	return {"actions":actions,"slots":slots}

static func prior(g: PokerRound, opts: Dictionary) -> Array:
	var raw := Policy.prior(g,g.current_player_index)
	var p := []
	for slot in opts.slots:
		match slot:
			"f": p.append(raw[0])
			"x","c": p.append(raw[1])
			"m": p.append(raw[2])
			"h": p.append(raw[3])
			"p": p.append(raw[4])
			"j": p.append(raw[6])
	return Policy.normalize(p)

static func keys(g: PokerRound, opts: Dictionary) -> Array:
	var s := g.current_player_index
	var hand: Array = g.players[s].hole_cards
	var desc := State.describe(g,s)
	var pre := g.community_cards.is_empty()
	var ranks := {}
	var ace := false
	for card in hand:
		ace = ace or card.rank==14
	for card in hand+g.community_cards:
		ranks[card.rank] = true
	if ranks.has(14):
		ranks[1] = true
	var straight := 0
	if not pre:
		for lo in range(1,11):
			var count := 0
			for rank in range(lo,lo+5):
				count += int(ranks.has(rank))
			straight = maxi(straight,count)
	var price := mini(g.get_to_call(s),g.players[s].stack)
	var odds := float(price)/maxi(1,g.total_pot()+price)
	var strength := Policy.hand_strength(hand,g.community_cards)
	var context := "%s|%s|%s|" % [State.shard(g,s),opts.slots,g.stage]
	var coarse := "%d:%d:%d" % [int(strength*8.0),int(odds*6.0),int(price>=g.players[s].stack)]
	var fine := "%s:%s:%d:%d" % [desc.key,coarse,int(ace),straight]
	return [context+"F"+fine,context+"C"+coarse]

static func nearest(opts: Dictionary, a: Dictionary) -> int:
	var best := -1
	var gap := 2147483647
	for i in opts.actions.size():
		var move: Dictionary = opts.actions[i]
		if move.action_type == a.action_type:
			var d := absi(move.amount-a.amount)
			if d<gap:
				best = i
				gap = d
	return best

# Prior precision is constant for exposure at or below a pot. For a
# larger commitment its variance scale grows quadratically. Carry the
# prior's surviving mass per action through both normalization steps.
static func exposure(g: PokerRound, a: Dictionary) -> float:
	var s := g.current_player_index
	var player: Dictionary = g.players[s]
	var cost := 0
	match a.action_type:
		"call": cost = mini(player.stack,g.get_to_call(s))
		"raise": cost = a.amount-player.current_bet
		"all_in": cost = player.stack
	return maxf(1.0,float(cost)/maxi(1,g.total_pot()+g.get_to_call(s)))

static func blend(g: PokerRound, opts: Dictionary, current: Array, retained: Array,
		row: Array, cap: float, adjusted: bool) -> void:
	var ess: float = row[1]
	var total := 0.0
	for j in current.size():
		var scale := exposure(g,opts.actions[j]) if adjusted else 1.0
		var w := cap*ess/(ess+10.0*scale*scale)
		current[j] = lerpf(current[j],row[0][j],w)
		retained[j] *= 1.0-w
		total += current[j]
	if adjusted:
		for j in current.size():
			current[j] /= total
			retained[j] /= total

func distribution(g: PokerRound, opts: Dictionary, enabled: bool) -> Dictionary:
	var initial := prior(g,opts)
	var p := initial.duplicate()
	var retained := initial.duplicate()
	var source := "prior"
	var effective := 0.0
	if enabled and State.shard(g,g.current_player_index)==shard:
		var names := keys(g,opts)
		for i in [1,0]:
			var row: Array = rows.get(names[i],[])
			if row.is_empty():
				continue
			var ess: float = row[1]
			blend(g,opts,p,retained,row,0.70 if i==0 else 0.45,version>=2)
			source = "fine" if i==0 else "coarse"
			effective = maxf(effective,ess)
	var distance := 0.0
	var learned := 0.0
	for i in p.size():
		learned += p[i]-retained[i]
		distance += absf(p[i]-initial[i])
	return {"p":p,"prior":initial,"weight":learned,"source":source,"ess":effective,"tv":distance/2.0}

func load_table(path: String, expected: String) -> bool:
	var payload := Storage.read(path,"checkpoint","m4-average")
	if not payload.has("data"):
		return false
	var data: Dictionary = payload.data
	if data.get("format")!=FORMAT or data.get("menu")!=MENU or data.get("shard")!=expected:
		return false
	if not data.get("rows") is Dictionary or data.rows.is_empty():
		return false
	for key in data.rows:
		var row = data.rows[key]
		if not key is String or not key.begins_with(expected+"|") or not row is Array or row.size()!=2:
			return false
		var fields: PackedStringArray = key.split("|")
		if fields.size()!=4 or not row[0] is Array or row[0].size()!=fields[1].length() or row[0].is_empty():
			return false
		if not is_finite(row[1]) or row[1]<1.0-1e-8:
			return false
		var total := 0.0
		for x in row[0]:
			if not is_finite(x) or x<0:
				return false
			total += x
		if absf(total-1.0)>1e-8:
			return false
	shard = expected
	rows = data.rows
	version = data.version
	return true
