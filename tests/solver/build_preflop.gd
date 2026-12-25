extends SceneTree
## Fixed-work showdown equities for 169 classes against one to five opponents.
## Reuse each board across five cyclic assignments of the possible aggressor.
const Rollout = preload("res://scripts/ai/hell/rollout.gd")
const COUNT := 256
const PATH := "res://scripts/ai/hell/preflop.json"
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	rng.seed = 180591
	var rows := {}
	for key in StartingHandTable.all_class_keys():
		rows[key] = equity(StartingHandTable.class_combos(key)[0])
	var payload := JSON.stringify({"version": "d2", "samples": COUNT, "rows": rows}) + "\n"
	if "--write" in OS.get_cmdline_user_args():
		var file := FileAccess.open(PATH, FileAccess.WRITE)
		file.store_string(payload)
		file.close()
	print("preflop ", payload.sha256_text(), " bytes=", payload.length())
	quit(int(FileAccess.get_file_as_string(PATH) != payload))

func equity(cards: Array) -> Array:
	var unseen := CardUtil.without_known(CardUtil.full_deck(), cards)
	var sums := []
	var weights := [0.0, 0.0, 0.0]
	for i in 5:
		sums.append([0.0, 0.0, 0.0])
	for sample in COUNT:
		var deck := unseen.duplicate()
		var board := []
		for i in 5:
			board.append(Rollout.draw(deck, rng))
		var hero := HandEvaluator.evaluate(cards + board)
		var results := []
		var ranges := []
		for i in 5:
			var pair := [Rollout.draw(deck, rng), Rollout.draw(deck, rng)]
			results.append(HandEvaluator.compare_results(hero, HandEvaluator.evaluate(pair + board)))
			var strength := StartingHandTable.class_strength(StartingHandTable.class_key(pair))
			# Uniform, single opener and repeat raiser with a small bluff component.
			ranges.append([1.0, 0.1 + pow(strength, 2), 0.01 + pow(strength, 5)])
		for start in 5:
			for r in 3:
				weights[r] += ranges[start][r]
			var split := 1
			for opponents in 5:
				var cmp: int = results[(start + opponents) % 5]
				if cmp < 0:
					break
				split += int(cmp == 0)
				for r in 3:
					sums[opponents][r] += ranges[start][r] / split
	for row in sums:
		for r in 3:
			row[r] = roundi(row[r] * 10000.0 / weights[r])
	return sums
