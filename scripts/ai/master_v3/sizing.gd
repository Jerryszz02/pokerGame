extends RefCounted
## In a pot with one caller, repeating the fraction f grows the pot by
## (1+2f) per street. Use the opposing stack cap after the current call.
const Model := preload("res://scripts/ai/hard/table_model.gd")

static func geometric(behind: int, called_pot: int, streets: int) -> float:
	if behind<=0 or called_pot<=0 or streets<=0:
		return 0.0
	return 0.5*(pow(1.0+2.0*behind/called_pot,1.0/streets)-1.0)

static func menu(g: PokerRound, variant: String) -> Array:
	if variant=="adjacent":
		return [0.0,0.33,0.55,0.75,1.0,1.5]
	var risk := Model.contestable(g,g.current_player_index)
	var streets := 6-g.community_cards.size()
	var level := geometric(risk.cap-g.current_bet,g.total_pot()+risk.cost,streets)
	var sizes := [0.0,0.55,1.0]
	# A one-street geometric raise is already represented by a shove when
	# the other player covers our stack. Otherwise respect the live cap.
	if level>0:
		sizes.append(level)
		if variant=="replace" and streets>1:
			sizes.erase(0.55)
	return sizes
