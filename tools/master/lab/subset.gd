extends RefCounted
## Fixed-work development accelerator. Inside HandEvaluator.evaluate only,
## eliminate subsets that cannot win. HandEvaluator still scores the five
## selected cards. For ties, retain the earliest subsequence of the input.

static func highest(bits: int) -> int:
	for i in range(14,1,-1):
		if bits & (1 << i):
			return 1 << i
	return 0

static func top(bits: int, n: int) -> int:
	var out := 0
	for i in range(14,1,-1):
		if bits & (1 << i):
			out |= 1 << i
			n -= 1
			if not n:
				break
	return out

static func run(bits: int) -> int:
	# Duplicate the ace in position 1 for a wheel.
	bits |= (bits >> 13) & 2
	var ends := bits & (bits << 1) & (bits << 2) & (bits << 3) & (bits << 4)
	if ends == 0:
		return 0
	var mask := (highest(ends) >> 4) * 31
	if mask & 2:
		mask = (mask ^ 2) | (1 << 14)
	return mask

static func select(cards: Array) -> Array:
	var ranks := 0
	var pairs := 0
	var trips := 0
	var quads := 0
	var suits := {}
	var flush := ""
	for c in cards:
		var bit := 1 << int(c.rank)
		quads |= trips & bit
		trips |= pairs & bit
		pairs |= ranks & bit
		ranks |= bit
		var count := int(suits.get(c.suit,0)) + 1
		if count == 5:
			flush = c.suit
		suits[c.suit] = count

	var one := 0
	var two := 0
	var three := 0
	var four := 0
	if not flush.is_empty():
		# At most two cards lie outside the flush. Neither quads nor a
		# full house can coexist with it in a valid six- or seven-card hand.
		var suited := 0
		for c in cards:
			if c.suit == flush:
				suited |= 1 << int(c.rank)
		one = run(suited)
		if not one:
			one = top(suited,5)
	elif quads:
		four = quads
		three = four
		two = four
		one = four | highest(ranks ^ four)
	elif trips and pairs != trips or (trips & (trips-1)) != 0:
		three = highest(trips)
		two = three | highest(pairs ^ three)
		one = two
	else:
		one = run(ranks)
		if not one:
			if trips:
				three = trips
				two = trips
				one = trips | top(ranks ^ trips,2)
			elif pairs:
				two = top(pairs,2)
				one = two | top(ranks ^ two,1 if two & (two-1) else 3)
			else:
				one = top(ranks,5)
	var chosen := []
	for c in cards:
		if not flush.is_empty() and c.suit != flush:
			continue
		var bit := 1 << int(c.rank)
		if one & bit:
			chosen.append(c)
			one = (one ^ bit) | (two & bit)
			two = (two & ~bit) | (three & bit)
			three = (three & ~bit) | (four & bit)
			four &= ~bit
	return chosen if chosen.size() == 5 else cards
