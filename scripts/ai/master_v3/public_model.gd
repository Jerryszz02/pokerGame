extends RefCounted
## Five outcomes on the legal menu. A call for the last chips is passive.
## Three nested specifications use identical prices and legal-action masks.
## No seat identities, seeds, revealed cards or outcomes are features.
const Model := preload("res://scripts/ai/hard/table_model.gd")
const CLASSES := 5
const FORMAT := "public-choice-1"
var weights := [{},{},{}]

static func outcome(e: Dictionary) -> int:
	if e.action == "fold":
		return 0
	if not e.increased_current_bet:
		return 1
	if e.all_in:
		return 4
	return 2 if 3*(e.paid-e.to_call_before) <= 2*(e.pot_before+e.to_call_before) else 3

static func legal_classes(g: PokerRound, s: int) -> Array:
	var legal := g.get_legal_actions(s)
	var call := g.get_to_call(s)
	var avail := [int(legal.actions.has("fold")),1,0,0,0]
	if legal.actions.has("all_in") and g.players[s].stack>call:
		avail[4] = 1
	if legal.actions.has("raise") and legal.min_raise_to<legal.max_raise_to:
		var edge := 2*(g.total_pot()+call)
		avail[2] = int(3*(legal.min_raise_to-g.current_bet)<=edge)
		avail[3] = int(3*(legal.max_raise_to-1-g.current_bet)>edge)
	return avail

static func texture(board: Array) -> String:
	var ranks := {}
	var suits := {}
	var suited := 0
	var highest := 0
	for c in board:
		ranks[c.rank] = true
		suits[c.suit] = int(suits.get(c.suit,0))+1
		suited = maxi(suited,suits[c.suit])
		highest = maxi(highest,c.rank)
	return "%d/%d/%d" % [int(ranks.size()<board.size()),mini(3,suited),int(highest>=12)]

static func features(g: PokerRound, s: int, counts: Dictionary) -> Array:
	var r := Model.contestable(g,s)
	var n := g.players.size()
	var pot := maxi(1,g.total_pot())
	var live := g.active_player_count()
	var pf := g.stage=="preflop"
	var pos := (s-g.button_index+n)%n
	var position := "button" if pos==0 else ("blind" if pos<=2 else "middle")
	var mask := legal_classes(g,s)
	var price := "free" if r.cost==0 else ("last" if r.cost==g.players[s].stack else
		("small" if r.price<=0.2 else ("middle" if r.price<0.33 else "large")))
	var group := ("p/" if pf else "b/")+price
	var spr := mini(5,int(log(1.0+float(g.players[s].stack)/pot)/log(2.0)))
	var depth := mini(5,int(log(1.0+float(r.cost)/g.big_blind)/log(2.0)))
	var base := ["bias","price/"+price,"street/"+g.stage,"g/"+group,"mask/"+str(mask),
		"size/"+group+"/"+str(depth),"spr/"+group+"/"+str(spr),"pos/"+group+"/"+position,
		"live/"+group+"/"+str(live),"n/"+group+"/"+str(n),"board/"+group+"/"+texture(g.community_cards)]
	var last := "first"
	var prior := "first"
	var attacks := 0
	var facing := 0
	var own := 0
	var previous_size := "none"
	for e in g.public_action_history:
		var kind := "attack" if e.increased_current_bet else ("stay" if e.paid else "check")
		if e.actor==s:
			own += 1
			attacks += int(e.increased_current_bet)
			if e.street==g.stage:
				last = kind
			else:
				prior = kind
		elif e.street==g.stage and e.increased_current_bet:
			facing += 1
			previous_size = "jam" if e.all_in else ("large" if e.paid>=e.pot_before else "small")
	var line := ["last/"+group+"/"+last,"past/"+group+"/"+prior,
		"self/"+group+"/"+str(mini(3,attacks)),"count/"+group+"/"+str(mini(3,own)),
		"facing/"+group+"/"+str(mini(3,facing)),"size_seen/"+group+"/"+previous_size,
		"joint/"+group+"/"+last+"/"+prior,"order/"+group+"/"+last+"/"+str(mini(2,facing))]
	var memory := []
	var seat: Dictionary = counts.get(s,{})
	for metric in Model.PRIORS:
		var item: Dictionary = seat.get(metric,{})
		var hits := int(item.get("hits",0))
		var chances := int(item.get("opportunities",0))
		if chances<2:
			continue
		var delta: float = (hits-chances*Model.PRIORS[metric])/(8+chances)
		var code := clampi(roundi(10*delta),-3,3)
		if code:
			memory.append("recent/"+metric+"/"+str(code))
			memory.append("specific/"+group+"/"+metric+"/"+str(code))
	return [mask,base,line,memory]

static func softmax(logits: Array, mask: Array) -> Array:
	var max_logit := -INF
	for j in CLASSES:
		if mask[j]:
			max_logit = maxf(max_logit,logits[j])
	var mass := 0.0
	var p := []
	for j in CLASSES:
		var x := exp(logits[j]-max_logit) if mask[j] else 0.0
		p.append(x)
		mass += x
	for j in CLASSES:
		p[j] /= mass
	return p

func predict(x: Array, level: int) -> Array:
	var w: Dictionary = weights[level]
	var logits := [0.0,0.0,0.0,0.0,0.0]
	for group in range(1,2+level):
		for key in x[group]:
			if w.has(key):
				var row: Array = w[key]
				for j in CLASSES:
					logits[j] += row[j]
	return softmax(logits,x[0])

func load_fit(path: String, checksum: String) -> bool:
	if checksum.length()!=64 or FileAccess.get_sha256(path)!=checksum:
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.get("format","")!=FORMAT or not data.get("weights") is Array:
		return false
	if data.weights.size()!=3:
		return false
	for level in data.weights:
		if not level is Dictionary or not level.has("bias"):
			return false
		for row in level.values():
			if not row is Array or row.size()!=CLASSES:
				return false
			for v in row:
				if typeof(v) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(v) or absf(v)>40.0:
					return false
	weights = data.weights
	return true
