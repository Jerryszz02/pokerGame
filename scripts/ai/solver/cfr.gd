extends RefCounted
## Exact traversals of a finite, two-player, zero-sum perfect-recall tree.
## Flatten in breadth-first order. All nodes in one information set share a
## depth, a legal menu and one strategy, including during regret updates.
var iterations := 0
var _variant: String
var _sets := {}
var _nodes := []

func _init(root: Dictionary, variant: String) -> void:
	assert(variant in ["cfr", "plus", "dcfr"])
	_variant = variant
	var layer := [root]
	var depth := 0
	while not layer.is_empty():
		var next := []
		for raw in layer:
			var node := {"v": raw.get("value", 0.0), "actor": -1, "children": [],
				"p": raw.get("weights", []), "reach": [1.0, 1.0], "chance": 1.0}
			_nodes.append(node)
			if raw.has("key"):
				node.actor = raw.seat
				node.key = raw.key
				if not _sets.has(raw.key):
					var zeros := []
					zeros.resize(raw.actions.size())
					zeros.fill(0.0)
					_sets[raw.key] = {"actor": raw.seat, "actions": raw.actions,
						"depth": depth, "regret": zeros, "sum": zeros.duplicate(),
						"members": [], "key": raw.key}
				var group: Dictionary = _sets[raw.key]
				assert(group.depth == depth and group.actor == raw.seat and group.actions == raw.actions)
				group.members.append(node)
			elif raw.has("weights"):
				node.p = _normalize(raw.weights)
			for branch in raw.get("children", []):
				node.children.append(null)
				next.append(branch)
		depth += 1
		layer = next
	# Breadth-first order puts the children of consecutive nodes side by side.
	var offset := 1
	for node in _nodes:
		for i in node.children.size():
			node.children[i] = _nodes[offset]
			offset += 1

static func _normalize(values: Array) -> Array:
	var result := []
	var total := 0.0
	for value in values:
		var mass := maxf(value, 0.0)
		total += mass
		result.append(mass)
	for i in result.size():
		result[i] = result[i] / total if total > 0 else 1.0 / result.size()
	return result

func policy(average: bool = true) -> Dictionary:
	var profile := {}
	for key in _sets:
		var group: Dictionary = _sets[key]
		profile[key] = _normalize(group.sum if average else group.regret)
	return profile

func _evaluate(profile: Dictionary) -> float:
	for key in _sets:
		for node in _sets[key].members:
			node.p = profile[key]
	for node in _nodes:
		for i in node.children.size():
			var child: Dictionary = node.children[i]
			child.chance = node.chance
			child.reach[0] = node.reach[0]
			child.reach[1] = node.reach[1]
			if node.actor == -1:
				child.chance *= node.p[i]
			else:
				child.reach[node.actor] *= node.p[i]
	for i in range(_nodes.size() - 1, -1, -1):
		_backup(_nodes[i])
	return _nodes[0].v

static func _backup(node: Dictionary) -> void:
	if node.children.is_empty():
		return
	var value := 0.0
	for i in node.children.size():
		value += node.p[i] * node.children[i].v
	node.v = value

func value(profile: Dictionary) -> float:
	return _evaluate(profile)

func step() -> void:
	iterations += 1
	if _variant == "plus":
		_update(0)
		_update(1)
	else:
		_update(-1)

## Train one seat against a frozen public-range solution. This lets an
## out-of-sample private hand respond without influencing opponent behavior.
func step_against(seat: int, fixed: Dictionary) -> bool:
	var profile := policy(false)
	for group in _sets.values():
		if group.actor != seat:
			if not fixed.has(group.key) or fixed[group.key].size() != group.actions.size():
				return false
			profile[group.key] = fixed[group.key]
	iterations += 1
	_update(seat, profile)
	return true

func _update(updating: int, profile: Dictionary = {}) -> void:
	_evaluate(policy(false) if profile.is_empty() else profile)
	var t := float(iterations)
	var positive := pow(t, 1.5) / (pow(t, 1.5) + 1.0)
	var discount := pow(t / (t + 1.0), 2.0)
	for group in _sets.values():
		var actor: int = group.actor
		if updating >= 0 and actor != updating:
			continue
		var first: Dictionary = group.members[0]
		# Perfect recall makes own reach identical across the set.
		var weight: float = first.reach[actor] * (t if _variant == "plus" else 1.0)
		for i in group.regret.size():
			var delta := 0.0
			for node in group.members:
				delta += node.chance * node.reach[1 - actor] * (node.children[i].v - node.v)
			var regret: float = group.regret[i] + (delta if actor == 0 else -delta)
			group.sum[i] += weight * first.p[i]
			if _variant == "plus":
				regret = maxf(regret, 0.0)
			elif _variant == "dcfr":
				regret *= positive if regret > 0.0 else 0.5
				group.sum[i] *= discount
			group.regret[i] = regret

## Optimize ONE action per observable set. Opponent and chance reach remain
## fixed, including at histories the responding player currently never visits.
func best_response(profile: Dictionary, seat: int) -> float:
	_evaluate(profile)
	var sign_value := 1.0 if seat == 0 else -1.0
	# Chance nodes can occur between decisions. Recompute every non-responder
	# in the reverse sweep, after any deeper best replies are fixed.
	var done := {}
	for index in range(_nodes.size() - 1, -1, -1):
		var node: Dictionary = _nodes[index]
		if node.actor != seat:
			_backup(node)
			continue
		var key: String = node.key
		if done.has(key):
			continue
		done[key] = true
		var group: Dictionary = _sets[key]
		var best := -INF
		var pick := 0
		for i in group.actions.size():
			var score := 0.0
			for member in group.members:
				score += sign_value * member.chance * member.reach[1 - seat] * member.children[i].v
			if score > best:
				best = score
				pick = i
		for member in group.members:
			member.v = member.children[pick].v
	return sign_value * _nodes[0].v

func gap(profile: Dictionary) -> float:
	return best_response(profile, 0) + best_response(profile, 1)
