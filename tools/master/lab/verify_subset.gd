extends SceneTree
## Compare the entire result dictionary, including which tied cards were used.
const Subset := preload("res://tools/master/lab/subset.gd")
var rng := RandomNumberGenerator.new()
var checked := 0
var failed := false

func compare(cards: Array) -> void:
	if failed:
		return
	var a := HandEvaluator.evaluate(cards)
	var subset := Subset.select(cards)
	var b := HandEvaluator.evaluate(subset)
	checked += 1
	if a != b or subset.size()!=5:
		printerr("ERROR: different representative ", cards, " ",a," ",b)
		failed = true

func rank_cases(cards: Array, r: int, left: int, count: int) -> void:
	if left == 0:
		compare(cards)
		return
	for k in range(r,15):
		var copies := count+1 if r==k else 1
		if copies>4:
			continue
		cards.append(CardUtil.make_card(k,CardUtil.SUITS[cards.size()%4]))
		rank_cases(cards,k,left-1,copies)
		cards.pop_back()

func flush_cases(cards: Array, r: int, left: int) -> void:
	if left == 0:
		var test := cards.duplicate()
		while test.size()<7:
			var x := test.size()-cards.size()
			test.insert(x,CardUtil.make_card(cards[x].rank,"H"))
		compare(test)
		if cards.size() <= 6:
			test.remove_at(0)
			compare(test)
		return
	for k in range(r,16-left):
		cards.append(CardUtil.make_card(k,"S"))
		flush_cases(cards,k+1,left-1)
		cards.pop_back()

func _initialize() -> void:
	rng.seed = 7375273
	for n in [6,7]:
		rank_cases([],2,n,0)
	print("Rank patterns: ",checked)
	for n in [5,6,7]:
		flush_cases([],2,n)
	print("Including flush patterns: ",checked)
	var deck := CardUtil.full_deck()
	for trial in 30000:
		for i in 7:
			var j := rng.randi_range(i,51)
			var c: Dictionary = deck[i]
			deck[i] = deck[j]
			deck[j] = c
		compare(deck.slice(0,6+trial%2))
	print("Checked ",checked)
	if not failed:
		print("PASS exact subset comparison")
	quit(int(failed))
