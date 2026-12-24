class_name Progression
extends RefCounted
## Operations mutate a candidate profile only. PracticeStore commits it together
## with the hand index, so a failed write cannot spend or grant points.

const Catalog := preload("res://scripts/game/wardrobe_catalog.gd")
const DAILY := [[2], [500], [1500], [120]]
const WEEKLY := [[2,3,4], [500,1500,3000], [3000,6000,10000], [120,150,200]]

static func fresh() -> Dictionary:
	return {"version":1, "day":0, "balance":0, "wins":0, "target":"lantern",
		"owned":[], "backs":"", "tables":"", "skins":"", "periods":{}, "events":{}, "active":""}

static func restore_rewards(p: Dictionary) -> bool:
	var changed := false
	if not p.has("skins"):
		p.skins = ""
		changed = true
	for id in Catalog.TROPHIES:
		if p.wins >= Catalog.TROPHIES[id] and id not in p.owned:
			p.owned.append(id)
			changed = true
	return changed

static func valid(p: Variant) -> bool:
	if not p is Dictionary or p.get("version") != 1: return false
	for key in ["balance", "wins", "day"]:
		if not p.get(key) is int or p[key] < 0: return false
	if not p.get("periods") is Dictionary or not p.get("events") is Dictionary or not p.get("owned") is Array: return false
	if not p.get("active") is String or not Catalog.for_sale(p.get("target")): return false
	for item in p.owned:
		if not Catalog.names.has(item): return false
	for kind in Catalog.SLOTS:
		if kind == "skins" and not p.has(kind): continue # First edition save.
		if p.get(kind) != "" and not Catalog.can_equip(p, p.get(kind), kind): return false
	for key in p.periods:
		var row: Variant = p.periods[key]
		if not row is Dictionary or not row.get("paid") is Dictionary: return false
		for field in ["days","hands","reviews","rank","best","total","peak","entries","score","stack"]:
			if not row.get(field) is int or row[field] < 0: return false
		if row.rank > HandEvaluator.STRAIGHT_FLUSH or row.stack not in MatchConfig.STACKS: return false
		if row.entries > 3 or row.score > row.entries * 3: return false
		for value in row.paid.values():
			if not value is int or value < 0: return false
	for id in p.events:
		var event: Variant = p.events[id]
		if not event is Dictionary or not event.get("week") is int or not p.periods.has("w%d" % event.week): return false
		if event.get("status") not in ["open","win","tie","loss","refund"]: return false
		if (event.status == "open") != (p.active == id): return false
	return p.active == "" or p.events.has(p.active)

static func today() -> int:
	# Local civil date as a day ordinal. No timezone offset or DST math.
	return int(Time.get_unix_time_from_datetime_string(Time.get_date_string_from_system()) / 86400)

static func week(day: int) -> int:
	return day - posmod(day + 3, 7)

static func theme(day: int, weekly: bool) -> int:
	return posmod(int((week(day) + 3) / 7) if weekly else day, 4)

static func period(p: Dictionary, day: int, weekly: bool) -> Dictionary:
	var key := "w%d" % week(day) if weekly else "d%d" % day
	if not p.periods.has(key):
		p.periods[key] = {"days":0,"hands":0,"reviews":0,"rank":0,"best":0,"total":0,
			"peak":0,"stack":1000,"entries":0,"score":0,"paid":{}}
	return p.periods[key]

static func check_in(p: Dictionary, day: int) -> void:
	if day <= p.day: return
	p.day = day
	period(p, day, false).days = 1
	period(p, day, true).days += 1
	_award(p, day, false)
	_award(p, day, true)

static func on_hand(p: Dictionary, entry: Dictionary) -> void:
	if not entry.has("settled_day") or entry.config.mode not in ["free","practice"]: return
	var day: int = entry.settled_day
	if not entry.get("reward_eligible", day >= p.day): return
	# All supported blinds divide 100 exactly. Never round partial BB up.
	var profit := int(maxi(0, entry.net_change) * 100 / int(entry.config.big_blind))
	var peak := int((entry.hand_start_stack + entry.net_change) * 100 / entry.config.initial_stack)
	for weekly in [false, true]:
		var row := period(p, day, weekly)
		row.hands += 1
		row.rank = maxi(row.rank, entry.rank_value)
		row.best = maxi(row.best, profit)
		row.total += profit
		row.peak = maxi(row.peak, peak)
		row.stack = entry.config.initial_stack
		_award(p, day, weekly)

static func review(p: Dictionary, entry: Dictionary, day: int) -> void:
	if not entry.has("settled_day") or entry.config.mode not in ["free","practice"] or entry.get("reviewed", false): return
	if not entry.get("reward_eligible", true): return
	if day < p.day or week(day) != week(entry.settled_day): return
	entry.reviewed = true
	for weekly in [false, true]:
		if not weekly and day != entry.settled_day: continue
		period(p, day, weekly).reviews += 1
		_award(p, day, weekly)

static func tasks(day: int, weekly: bool) -> Dictionary:
	var key: String = ["rank","best","total","peak"][theme(day, weekly)]
	if weekly:
		return {"days":[[3,5],[10,10]], "hands":[[25,60],[20,25]], "reviews":[[3],[15]],
			key:[WEEKLY[theme(day, true)], [5,5,10], [4,6,9]]}
	return {"days":[[1],[5]], "hands":[[3,6,10],[5,5,5]], "reviews":[[1],[5]],
		key:[DAILY[theme(day, false)], [5], [2]]}

static func _award(p: Dictionary, day: int, weekly: bool) -> void:
	var row := period(p, day, weekly)
	var rules := tasks(day, weekly)
	for key in rules:
		var rule: Array = rules[key]
		for i in range(rule[0].size()):
			var token := "%s%d" % [key,i]
			if row.paid.has(token): continue
			if row[key] >= rule[0][i] or (rule.size() == 3 and row.reviews >= rule[2][i]):
				row.paid[token] = rule[1][i]
				p.balance += rule[1][i]

static func shop(p: Dictionary, action: String, item: String) -> bool:
	match action:
		"buy":
			var cost := Catalog.price(p, item)
			if cost < 0 or item in p.owned or p.balance < cost: return false
			p.balance -= cost
			p.owned.append(item)
		"target":
			if not Catalog.for_sale(item) or item in p.owned: return false
			p.target = item
		"equip":
			var slot: String = Catalog.slots.get(item, "backs")
			if not Catalog.can_equip(p, item, slot): return false
			p[slot] = item
		"reset":
			if item not in Catalog.SLOTS: return false
			p[item] = ""
		_: return false
	return true

static func enter(p: Dictionary, id: String, day: int) -> bool:
	if p.active != "" or p.events.has(id) or day < p.day: return false
	check_in(p, day)
	var row := period(p, day, true)
	if row.entries >= 3 or p.balance < 10: return false
	row.entries += 1
	p.balance -= 10
	p.events[id] = {"week":week(day), "status":"open"}
	p.active = id
	return true

static func close(p: Dictionary, id: String, outcome: String) -> bool:
	if id.is_empty() or id != p.active or outcome not in ["win","tie","loss","refund"]: return false
	var event: Dictionary = p.events[id]
	var row := period(p, event.week, true)
	event.status = outcome
	p.active = ""
	match outcome:
		"refund":
			row.entries -= 1
			p.balance += 10
		"win":
			row.score += 3
			p.balance += 25
			p.wins += 1
			restore_rewards(p)
		"tie":
			row.score += 1
			p.balance += 10
	return true
