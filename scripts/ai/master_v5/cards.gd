extends RefCounted

static func category(h: Array) -> String:
	var lo := mini(h[0].rank, h[1].rank)
	var hi := maxi(h[0].rank, h[1].rank)
	return CardUtil.RANK_LABELS[hi] + CardUtil.RANK_LABELS[lo] + (
		"" if lo == hi else ("s" if h[0].suit == h[1].suit else "o"))

static func holdings() -> Dictionary:
	var out := {}
	var cards := CardUtil.full_deck()
	for i in cards.size():
		for j in i:
			var pair := [cards[i], cards[j]]
			var key := category(pair)
			if not out.has(key):
				out[key] = []
			out[key].append(pair)
	return out

static func canonical(h: Array, board: Array) -> String:
	# Suit signatures are independent of list order, including paired ranks.
	var suits := []
	for s in CardUtil.SUITS:
		var sig := []
		for group in [h, board.slice(0,3), board.slice(3,4), board.slice(4)]:
			var ranks := []
			for c in group:
				if c.suit == s:
					ranks.append(CardUtil.RANK_LABELS[c.rank])
			ranks.sort()
			sig.append("".join(ranks))
		suits.append(".".join(sig))
	suits.sort()
	return "-".join(suits)

static func rank_mask(cards: Array) -> int:
	var mask := 0
	for c in cards:
		mask |= 1 << int(c.rank)
		if c.rank == 14:
			mask |= 2
	return mask

static func runs(mask: int) -> int:
	# Distinct straight and draw flags. A wheel has no low extension.
	var flags := 0
	for start in range(1,11):
		var missing := 31 & ~(mask >> start)
		if missing == 0:
			flags |= 1
		elif missing in [2,4,8]:
			flags |= 2
		elif missing == 1 or missing == 16:
			flags |= 4
			if (missing == 1 and start < 10) or (missing == 16 and start > 1):
				flags |= 8
	return flags

static func counts(cards: Array, field: String) -> Dictionary:
	var out := {}
	for c in cards:
		out[c[field]] = out.get(c[field],0) + 1
	return out

static func texture(h: Array, board: Array) -> Array:
	var full := h + board
	var result := HandEvaluator.evaluate(full)
	var public_ranks := counts(board,"rank")
	var suits := counts(board,"suit")
	var private_suits := counts(full,"suit")
	var flush := 0
	var block := 0
	for suit in suits:
		if private_suits[suit] == 4:
			flush = 1
		if suits[suit] < 2:
			continue
		var high := 14
		while CardUtil.make_card(high,suit) in board:
			high -= 1
		if CardUtil.make_card(high,suit) in h:
			block = 1
	var made: int = result.rank_value
	var key: Array = result.tiebreakers
	# Minimal number of private cards needed to reproduce the best hand.
	var used := 2
	if board.size() == 5 and HandEvaluator.compare_results(HandEvaluator.evaluate(board),result) == 0:
		used = 0
	elif board.size() >= 4:
		for c in h:
			if HandEvaluator.compare_results(HandEvaluator.evaluate(board+[c]),result) == 0:
				used = 1
	var draw := 0 if board.size() == 5 else (runs(rank_mask(full)) & 14) + 16 * flush
	var dense := "%d.%d.%d.%d.%d.%d.%d" % [made,int(key[0]/3),used,
		public_ranks.values().max(),suits.values().max(),draw,block]
	if board.size() == 4:
		var improved := HandEvaluator.compare_results(result,HandEvaluator.evaluate(full.slice(0,5))) > 0
		var outs := 0
		for c in CardUtil.without_known(CardUtil.full_deck(),full):
			# Category improvement, never an equity estimate.
			if HandEvaluator.evaluate(full+[c]).rank_value > made:
				outs += 1
		dense += ".%d%d%d%d.%d" % [int(public_ranks[board.back().rank]>1),
			int((runs(rank_mask(board)) & 14) != 0), int(suits[board.back().suit]>=3),
			int(improved),int(outs/4)]
	elif board.size() == 5:
		dense += ".%d.%d" % [int(key.back()/3),int(used == 0)]
	return [dense,"%d.%d.%d.%d" % [made,used,draw,block]]
