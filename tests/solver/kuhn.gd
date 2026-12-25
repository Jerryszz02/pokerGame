extends RefCounted
## Three ranks, ante one each, one possible unit bet. No Hold'em rules here.
static func tree() -> Dictionary:
	var root := {"weights": [], "children": []}
	for a in 3:
		for b in 3:
			if a == b:
				continue
			var win := 1 if a > b else -1
			var reply := _node(0, a, "cb", [{"value": -1}, {"value": 2 * win}])
			var check := _node(1, b, "c", [{"value": win}, reply])
			var bet := _node(1, b, "b", [{"value": 1}, {"value": 2 * win}])
			root.weights.append(1)
			root.children.append(_node(0, a, "", [check, bet]))
	return root

static func _node(actor: int, rank: int, history: String, branches: Array) -> Dictionary:
	return {"seat": actor, "key": str(rank) + history,
		"actions": ["fold", "call"] if history.ends_with("b") else ["check", "bet"],
		"children": branches}
