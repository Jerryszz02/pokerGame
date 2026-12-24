extends SceneTree
const Catalog := preload("res://scripts/game/wardrobe_catalog.gd")

var failures := 0
var path := OS.get_cache_dir().path_join("wardrobe-" + Crypto.new().generate_random_bytes(8).hex_encode())

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _init() -> void:
	_inventory()
	_old_profile()
	_unlocks()
	_variants()
	if failures == 0: print("Wardrobe tests passed.")
	quit(failures)

func _inventory() -> void:
	var expected := {"backs":Vector2(256,384), "tables":Vector2(1619,971), "skins":Vector2(1672,941)}
	check(Catalog.sets.size() == 9 and Catalog.names.size() == 79, "all nine collections")
	for slug in Catalog.PACKS:
		check(Catalog.sets.has(slug), "missing collection " + slug)
		if not Catalog.sets.has(slug): continue
		var group: Dictionary = Catalog.sets[slug]
		var sizes := [group.backs.size(), group.tables.size(), group.skins.size()]
		check(sizes == ([12,4,3] if slug in ["zodiac","stars"] else [3,1,1]), "item counts " + slug)
		for slot in Catalog.SLOTS:
			for item in group[slot]:
				check(item.begins_with(slug+"_") and Catalog.slots[item] == slot, "unique item " + item)
				check(Catalog.names[item].size() == 2 and "" not in Catalog.names[item], "localized " + item)
				var texture := MidnightViews.texture(item, null)
				check(texture != null and texture.get_size() == expected[slot], "texture size " + item)
	check(MidnightViews.texture("../invalid", null) == null, "never load arbitrary paths")

func _old_profile() -> void:
	var store := PracticeStore.new(path)
	var old := store.state.duplicate(true)
	old.progress.erase("skins")
	old.progress.wins = 6
	old.progress.balance = 700
	old.progress.owned = ["lantern","watch","fan"]
	old.progress.backs = "lantern"
	old.progress.tables = "fan"
	check(store._commit_state(old), "seed first edition")
	store = PracticeStore.new(path)
	check(store.can_spend() and store.state.progress.get("skins") == "", "old save migrated")
	check(store.state.progress.owned.count("watchman") == 1, "retroactive five-win prize")
	check(not store.shop("buy","watchman") and not store.shop("target","watchman"), "reward not for sale")
	check(store.shop("equip","watchman"), "equip old reward")
	store = PracticeStore.new(path)
	var p: Dictionary = store.state.progress
	check(p.owned.count("watchman") == 1 and p.balance == 700 and p.wins == 6, "reopen idempotent")
	check([p.backs,p.tables,p.skins] == ["lantern","fan","watchman"], "independent equipment")
	check(store.shop("reset","skins") and store.state.progress.skins == "", "default skin")
	var fresh := Progression.fresh()
	fresh.balance = 100
	for i in 5:
		var id := "win"+str(i)
		check(Progression.enter(fresh, id, 100 + i*7) and Progression.close(fresh,id,"win"), "ranked win")
		check(("watchman" in fresh.owned) == (i == 4), "five-win boundary")

class NoWrites extends PracticeStore:
	func _atomic_write(_file_path: String, _value: Dictionary) -> bool:
		return false

func _unlocks() -> void:
	var store := PracticeStore.new(path+"-shop")
	var p: Dictionary = store.state.progress
	p.balance = 39
	check(not store.shop("buy","zodiac_dragon") and p.balance == 39, "below threshold")
	p.balance = 600
	check(store.shop("target","zodiac_dragon") and store.shop("buy","zodiac_tiger"), "choose any first back")
	p = store.state.progress
	check(p.balance == 560 and Catalog.price(p,p.target) == 80, "reprice once per collection")
	check(Catalog.price(p,"stars_pisces") == 40, "a second series gets its own discount")
	check(not store.shop("buy","zodiac_tiger") and not store.shop("equip","stars_pisces"), "cannot rebuy or wear locked piece")
	check(store.shop("buy","zodiac_noon") and store.shop("buy","whale_diver"), "table and costume")
	check(store.state.progress.balance == 140, "table and costume prices")
	check(store.shop("equip","zodiac_tiger") and store.shop("equip","zodiac_noon") and store.shop("equip","whale_diver"), "mix across collections")
	store = PracticeStore.new(store.base_path)
	p = store.state.progress
	check([p.backs,p.tables,p.skins,p.target] == ["zodiac_tiger","zodiac_noon","whale_diver","zodiac_dragon"], "persist loadout and goal")
	var blocked := NoWrites.new(store.base_path)
	check(not blocked.shop("buy","stars_pisces") and not blocked.shop("reset","tables"), "failed writes")
	check(blocked.state.progress == p, "no debit or equipment change after failed write")
	store.persistent = false
	check(not store.shop("buy","stars_pisces") and not store.shop("equip","whale_diver"), "temporary profile")
	for slot in Catalog.SLOTS:
		var invalid := p.duplicate(true)
		invalid[slot] = "whale_diver" if slot != "skins" else "zodiac_tiger"
		check(not Progression.valid(invalid), "wrong slot " + slot)

func _variants() -> void:
	var store := PracticeStore.new(path+"-variants")
	var p: Dictionary = store.state.progress
	p.balance = 10000
	check(not Progression.shop(p,"equip","zodiac_dragon+stars_pisces"), "two locked")
	for id in Catalog.sets.zodiac.backs:
		check(Progression.shop(p,"buy",id), "buy animal")
	check(not Progression.shop(p,"equip","zodiac_dragon+stars_pisces"), "one locked")
	check(not Progression.shop(p,"equip","zodiac_dragon+gold"), "incomplete set")
	for id in Catalog.sets.stars.backs:
		check(Progression.shop(p,"buy",id), "buy sign")
	var balance: int = p.balance
	for animal in Catalog.sets.zodiac.backs:
		for sign in Catalog.sets.stars.backs:
			var pair: String = animal+"+"+sign
			check(Progression.shop(p,"equip",pair) and p.backs == pair and Progression.valid(p), pair)
	check(p.balance == balance and p.owned.size() == 24, "144 free combinations")
	for id in ["stars_pisces+zodiac_dragon","zodiac_tiger+zodiac_rat","zodiac_tiger+stars_aries+","zodiac_tiger+stars_seer","gold+gold",""]:
		check(not Progression.shop(p,"equip",id), "invalid pair " + id)
	check(store.shop("equip","zodiac_dragon+stars_pisces"), "save pair")
	store = PracticeStore.new(store.base_path)
	check(store.state.progress.backs == "zodiac_dragon+stars_pisces", "restore pair")
	for item in Catalog.sets.zodiac.tables + Catalog.sets.zodiac.skins:
		check(store.shop("buy",item), "complete set " + item)
	check(store.shop("equip","zodiac_tiger+gold"), "gilded edition")
	store = PracticeStore.new(store.base_path)
	check(store.state.progress.backs == "zodiac_tiger+gold" and store.shop("reset","backs"), "restore and reset gilding")
