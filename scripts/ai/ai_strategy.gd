class_name AiStrategy
extends RefCounted
## Explicit local evaluation only. Every job owns its copy of the request and
## visible table. The candidate receives neither the job nor its caller's state.

const LEGACY_VERSION := "c8ab037"
const BOARD_SIZE := {"preflop": 0, "flop": 3, "turn": 4, "river": 5}
const HISTORY_INTS := [
	"hand", "actor", "pot_before", "to_call_before", "stack_before", "bet_before",
	"actor_bet_before", "actor_total_before", "big_blind", "button", "active_count",
	"paid", "raise_to", "pot_after"
]

var _spec: Dictionary
var _script: GDScript
var _stats := {}

static func legacy(level: String, decision_seed: int, time_ms: int = -1) -> AiStrategy:
	var request := AiStrategy.new()
	var defaults := PersonalityProfiles.difficulty_defaults(level)
	request._spec = {
		"id": "legacy_" + level, "version": LEGACY_VERSION, "legacy": level,
		"sample_seed": 0, "action_seed": decision_seed, "time_ms": time_ms,
		"max_samples": 16 if level == "hell" else maxi(1, defaults.simulation_count),
		"max_depth": 8 if level == "hell" else 1
	}
	return request

static func candidate(id: String, version: String, implementation: GDScript, sample_seed: int,
		action_seed: int, max_samples: int, max_depth: int, time_ms: int = -1) -> AiStrategy:
	var request := AiStrategy.new()
	request._script = implementation
	request._spec = {
		"id": id, "version": version, "sample_seed": sample_seed, "action_seed": action_seed,
		"time_ms": time_ms, "max_samples": max_samples, "max_depth": max_depth
	}
	return request

## Only counts and real opportunity totals from earlier public play at this table.
## Copy scalar values now, then isolate each submitted job from every other job.
func with_public_counts(counts: Dictionary) -> AiStrategy:
	_stats = {}
	for seat in counts:
		if not seat is int or seat < 0 or seat >= 6 or not counts[seat] is Dictionary:
			continue
		var row := {}
		for metric in ["vpip", "fold_to_raise", "call", "reraise", "continuation_bet"]:
			var pair: Variant = counts[seat].get(metric)
			if not pair is Dictionary or not pair.get("hits") is int or not pair.get("opportunities") is int:
				continue
			if pair.hits >= 0 and pair.hits <= pair.opportunities:
				row[metric] = {"hits": pair.hits, "opportunities": pair.opportunities}
		if not row.is_empty():
			_stats[seat] = row
	return self

## Called by AiDecision.prepare_offline with a fresh snapshot on the owner thread.
func prepare(snapshot: PokerRound, seat: int, menu: String, token: CoachCancellation) -> Callable:
	if _spec.is_empty():
		return Callable()
	var spec := _spec.duplicate()
	spec["menu_difficulty"] = menu
	spec["stats"] = {}
	for index in _stats:
		if index < snapshot.players.size():
			spec.stats[index] = _stats[index].duplicate(true)
	var actor: Dictionary = snapshot.players[seat]
	if spec.has("legacy"):
		actor.difficulty = spec.legacy
	if not actor.personality.is_empty():
		actor.personality = PersonalityProfiles.normalize_profile(actor.personality)
	snapshot.public_action_history = _public_history(snapshot.public_action_history, snapshot.community_cards)
	# Do not expose a real shuffle state, or incidental wall-clock entropy.
	snapshot.shuffle_rng.seed = 0
	snapshot.deck.rng.seed = 0
	return _run.bind(snapshot, seat, spec, _script, token)

static func _public_history(history: Array, board: Array) -> Array:
	var result := []
	for item in history:
		if not item.get("street") is String or not BOARD_SIZE.has(item.street):
			continue
		if not item.get("action") is String or item.action not in ["check", "call", "raise", "fold", "all_in"]:
			continue
		var board_size: int = BOARD_SIZE[item.street]
		if board_size > board.size():
			continue
		# A prior street can only show a prefix of this public board. Ignore
		# any injected cards, object references or metadata in the history.
		var public := {
			"street": item.street, "action": item.action,
			"board_before": CardUtil.clone_cards(board.slice(0, board_size))
		}
		for key in HISTORY_INTS:
			if item.get(key) is int:
				public[key] = item[key]
		for key in ["increased_current_bet", "all_in", "is_all_in_call"]:
			if item.get(key) is bool:
				public[key] = item[key]
		result.append(public)
	return result

static func _run(game: PokerRound, seat: int, spec: Dictionary, implementation: GDScript, token: CoachCancellation) -> Dictionary:
	var style := AiDecision._profile_for(game.players[seat])
	var budget := AiStrategyBudget.new(game.get_legal_actions(seat), spec, token)
	if spec.id.is_empty() or spec.version.is_empty() or spec.time_ms < -1 or spec.max_depth < 0 or spec.max_samples < 0:
		budget._reason = "invalid_request"
	elif not budget.should_stop():
		if spec.has("legacy"):
			_legacy(game, seat, spec, token, budget)
		else:
			_candidate(game, seat, implementation, budget)
	return budget._finish(spec, style)

static func _candidate(game: PokerRound, seat: int, implementation: GDScript, budget: AiStrategyBudget) -> void:
	if implementation == null or not implementation.can_instantiate() or implementation.get_instance_base_type() != &"RefCounted":
		budget._reason = "invalid_strategy"
		return
	var policy: RefCounted = implementation.new()
	if policy == null or not policy.has_method("decide") or Callable(policy, "decide").get_argument_count() != 3:
		budget._reason = "invalid_strategy"
		return
	var result: Variant = policy.call("decide", game, seat, budget)
	# Search policies publish only checkpoints. Direct rules return one choice.
	if not budget.should_stop() and budget._last.is_empty() and not (result is Dictionary and result.is_empty()):
		budget._accept(result, 0, 0)

static func _legacy(game: PokerRound, seat: int, spec: Dictionary, token: CoachCancellation, budget: AiStrategyBudget) -> void:
	if not PersonalityProfiles.DIFFICULTIES.has(spec.legacy):
		budget._reason = "invalid_strategy"
		return
	# Preserve the original single RNG sequence, including Simple's first draw.
	var choice: Dictionary
	if spec.legacy == "hell":
		choice = AiDecision._decide(game, seat, budget.action_rng, {
			"fixed_work": spec.time_ms == -1, "time_budget_ms": mini(600, spec.time_ms), "cancellation": token
		})
	else:
		choice = AiDecision.decide(game, seat, budget.action_rng)
	var analysis: Dictionary = choice.analysis
	var search: Dictionary = analysis.get("finite_search", analysis.get("action_ev", {}))
	var samples := int(search.get("world_count", 0))
	var depth := int(search.get("depth_reached", 0))
	budget.should_stop()
	if budget._reason == "cancelled":
		return
	# FiniteSearch has already discarded partial worlds at its own deadline.
	if budget._reason == "time_budget" and not analysis.has("finite_search"):
		return
	if search.get("timed_out", false):
		budget._reason = "time_budget"
	if not search.is_empty() and (samples == 0 or search.candidates.is_empty()):
		choice["fallback_strategy"] = "check_fold"
		budget._reason = search.get("reason", "no_worlds") if budget._reason.is_empty() else budget._reason
	budget._accept(choice, samples, depth)
