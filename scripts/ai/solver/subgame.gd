extends RefCounted
## Build one weighted two-player game, with private deals sampled/enumerated
## before play. Future public cards enter information sets only when dealt.
const ActionTree = preload("res://scripts/ai/solver/action_tree.gd")
var nodes := 0
var leaves := 0
var cutoffs := 0
var depth := 0
var stopped := ""
var _root: PokerRound
var _seats: Array
var _options: Dictionary
var _stop: Callable

## Ranges in seat order. Entries have cards and weight. Runouts are equally
## weighted, with illegal deals removed before normalizing joint chance mass.
func build(game: PokerRound, seats: Array, ranges: Array, runouts: Array,
		options: Dictionary = {}, stop: Callable = Callable()) -> Dictionary:
	_root = game
	_seats = seats
	_options = options
	_stop = stop
	nodes = 1
	leaves = 0
	cutoffs = 0
	depth = 0
	stopped = ""
	var root := {"weights": [], "children": []}
	for left in ranges[0]:
		for right in ranges[1]:
			var mass := float(left.weight) * float(right.weight)
			if mass <= 0.0 or not is_finite(mass):
				continue
			for board in runouts:
				if _cancelled():
					return {}
				var holes := {seats[0]: left.cards, seats[1]: right.cards}
				var world := ActionTree.world(game, holes, board)
				if world == null:
					continue
				var branch := _visit(world, 0, 0)
				if branch.is_empty():
					return {}
				root.weights.append(mass)
				root.children.append(branch)
	if root.children.is_empty():
		stopped = "no_deals"
		return {}
	return root

func _cancelled() -> bool:
	if _stop.is_valid() and _stop.call():
		stopped = "budget"
	elif nodes >= int(_options.get("max_nodes", 4096)):
		stopped = "node_limit"
	return not stopped.is_empty()

func _visit(game: PokerRound, level: int, raises: int) -> Dictionary:
	if _cancelled():
		return {}
	nodes += 1
	depth = maxi(depth, level)
	if game.stage == "hand_over":
		leaves += 1
		return {"value": ActionTree.payoffs(_root, game)[_seats[0]]}
	if level >= int(_options.get("depth", 8)):
		var estimate: Callable = _options.get("estimate", Callable())
		if not estimate.is_valid():
			stopped = "depth_limit"
			return {}
		leaves += 1
		cutoffs += 1
		var value: float = estimate.call(_root, game, _seats[0])
		if not is_finite(value):
			stopped = "estimate_failed"
			return {}
		return {"value": value}
	var seat := game.current_player_index
	var can_raise := raises < int(_options.get("raises", 1))
	var sizes: Array = _options.get("sizes", [0.5]) if can_raise else []
	var moves := ActionTree.actions(game, sizes, can_raise and bool(_options.get("shove", false)))
	var node := {"seat": _seats.find(seat), "key": ActionTree.info_key(game, seat),
		"actions": moves, "children": []}
	for move in moves:
		var child := ActionTree.child(game, move)
		if child == null:
			stopped = "illegal"
			return {}
		var count := raises + int(move.action_type in ["raise", "all_in"])
		var branch := _visit(child, level + 1, count if child.stage == game.stage else 0)
		if branch.is_empty():
			return {}
		node.children.append(branch)
	return node
