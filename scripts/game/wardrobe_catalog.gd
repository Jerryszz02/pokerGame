class_name WardrobeCatalog
extends RefCounted
## The single inventory for pricing, save validation, presentation and exports.
## Texture loading stays lazy. A menu visit need only load one series.

const ROOT := "res://assets/art/generated/"
const PACKS := ["zodiac", "stars", "ferry", "noodles", "whale", "express", "lunar", "heist"]
const SLOTS := ["backs", "tables", "skins"]
const TROPHIES := {"watch": 1, "fan": 3, "watchman": 5}
const ORIGINAL_PRICES := {
	"lantern": 40, "moon": 80, "rose": 120, "crane": 160, "fox": 200, "raven": 240,
	"ivy": 180, "tide": 240,
}
const BASE_PRICES := {"backs": 80, "tables": 180, "skins": 240}
static var titles := {}
static var sets := {}
static var names := {}
static var series := {}
static var slots := {}

static func _static_init() -> void:
	_register("midnight", ["午夜牌室", "Midnight"], {
		"backs": {"lantern": ["窗边灯火", "Window Light"], "moon": ["月落长河", "Moon River"],
			"rose": ["酒红玫瑰", "Wine Rose"], "crane": ["青纸鹤", "Paper Crane"],
			"fox": ["狐面", "Fox Mask"], "raven": ["蚀日渡鸦", "Eclipse Raven"],
			"watch": ["午夜怀表", "Midnight Watch"]},
		"tables": {"ivy": ["常春藤绿", "Ivy Green"], "tide": ["深海潮汐", "Deep Tide"],
			"fan": ["绯红折扇", "Crimson Fan"]},
		"skins": {"watchman": ["黑金守夜人", "Night Watchman"]},
	})
	for slug in PACKS:
		var path: String = ROOT + "collections/" + slug + "/catalog.gd"
		var pack: Script = load(path)
		_register(slug, pack.TITLE, {"backs": pack.BACKS, "tables": pack.TABLES, "skins": pack.SKINS})

static func _register(slug: String, title: Array, groups: Dictionary) -> void:
	titles[slug] = title
	sets[slug] = {}
	for slot in SLOTS:
		sets[slug][slot] = groups[slot].keys()
		for id in groups[slot]:
			names[id] = groups[slot][id]
			series[id] = slug
			slots[id] = slot

static func path_for(item: String) -> String:
	if not names.has(item): return ""
	var folder: String = "midnight" if series[item] == "midnight" else "collections/" + series[item]
	return ROOT + folder + "/" + slots[item] + "/" + item + ".png"

static func for_sale(item: Variant) -> bool:
	return item is String and names.has(item) and not TROPHIES.has(item)

static func price(p: Dictionary, item: String) -> int:
	if not for_sale(item): return -1
	if ORIGINAL_PRICES.has(item): return ORIGINAL_PRICES[item]
	var slot: String = slots[item]
	if slot == "backs":
		for id in sets[series[item]].backs:
			if id in p.owned: return BASE_PRICES.backs
		return 40
	return BASE_PRICES[slot]

static func counts(p: Dictionary, slug: String) -> Vector2i:
	var result := Vector2i.ZERO
	for slot in SLOTS:
		for id in sets[slug][slot]:
			result.y += 1
			if id in p.owned: result.x += 1
	return result

static func complete(p: Dictionary, slug: String) -> bool:
	var count := counts(p, slug)
	return count.x == count.y

## Variants are derived entitlements. Only their components are ever purchased.
static func can_equip(p: Dictionary, item: Variant, slot: String) -> bool:
	if not item is String: return false
	if slots.get(item) == slot: return item in p.owned
	if slot != "backs": return false
	var parts: PackedStringArray = item.split("+")
	if parts.size() != 2 or slots.get(parts[0]) != "backs" or parts[0] not in p.owned:
		return false
	if parts[1] == "gold": return complete(p, series[parts[0]])
	return series[parts[0]] == "zodiac" and series.get(parts[1]) == "stars" \
		and slots.get(parts[1]) == "backs" and parts[1] in p.owned
