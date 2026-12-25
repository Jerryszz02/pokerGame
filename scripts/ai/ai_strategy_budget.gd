class_name AiStrategyBudget
extends RefCounted
## Per-decision cooperative budget. Only the cancellation token crosses threads.
## A checkpoint represents all root actions evaluated on the same complete batch.

const VERSION := "p0-v1"

var sample_rng := RandomNumberGenerator.new()
var action_rng := RandomNumberGenerator.new()
var stats_by_seat: Dictionary
var max_samples: int
var max_depth: int
var _started := Time.get_ticks_usec()
var _time_ms: int
var _token: CoachCancellation
var _legal: Dictionary
var _last := {}
var _samples := 0
var _depth := 0
var _reason := ""

func _init(legal: Dictionary, spec: Dictionary, token: CoachCancellation) -> void:
	_legal = legal
	_token = token
	_time_ms = spec.time_ms
	stats_by_seat = spec.stats
	max_samples = spec.max_samples
	max_depth = spec.max_depth
	sample_rng.seed = spec.sample_seed
	action_rng.seed = spec.action_seed

func should_stop() -> bool:
	if _token != null and _token.is_cancelled():
		_reason = "cancelled"
	elif _reason.is_empty():
		if _time_ms >= 0 and Time.get_ticks_usec() - _started >= _time_ms * 1000:
			_reason = "time_budget"
		elif _samples >= max_samples:
			_reason = "sample_budget"
	return not _reason.is_empty()

## Cumulative counts only. A rejected or late update cannot replace a valid one.
func checkpoint(choice: Dictionary, samples: int, depth: int) -> bool:
	if should_stop():
		return false
	if samples <= _samples or samples > max_samples or depth < 0 or depth > max_depth:
		_reason = "invalid_progress"
		return false
	return _accept(choice, samples, depth)

func _accept(raw: Variant, samples: int, depth: int) -> bool:
	if not raw is Dictionary or not _valid_choice(raw):
		_reason = "invalid_decision"
		return false
	_last = {
		"action_type": raw.action_type, "amount": raw.amount, "decision_label": raw.decision_label,
		"analysis": raw.get("analysis", {}).duplicate(true),
		"fallback_strategy": raw.get("fallback_strategy", "")
	}
	_samples = samples
	_depth = depth
	return true

func _valid_choice(raw: Dictionary) -> bool:
	if not raw.get("action_type") is String or not _legal.actions.has(raw.action_type):
		return false
	if not raw.get("amount") is int or not raw.get("decision_label") is String or raw.decision_label.is_empty():
		return false
	if not raw.get("analysis", {}) is Dictionary or not raw.get("fallback_strategy", "") is String:
		return false
	if raw.action_type == TableState.ACTION_RAISE:
		return raw.amount >= _legal.min_raise_to and raw.amount <= _legal.max_raise_to
	# Legacy Hell represents an all-in with its reachable total. Other paths use zero.
	return raw.amount == 0 or (raw.action_type == TableState.ACTION_ALL_IN and raw.amount == _legal.max_raise_to)

func _finish(spec: Dictionary, style: Dictionary) -> Dictionary:
	if _last.is_empty() or _reason == "cancelled":
		_last = AiDecision._conservative_fallback(_legal)
		_last["fallback_strategy"] = "check_fold"
		if _reason.is_empty():
			_reason = "no_result"
	var fallback: String = _last.fallback_strategy
	_last.erase("fallback_strategy")
	_last["diagnostics"] = {
		"menu_difficulty": spec.menu_difficulty, "strategy_id": spec.id,
		"strategy_version": spec.version, "style": style, "budget_version": VERSION,
		"max_samples": max_samples, "max_depth": max_depth, "time_ms": _time_ms,
		"samples": _samples, "depth": _depth, "elapsed_us": Time.get_ticks_usec() - _started,
		"stop_reason": _reason if not _reason.is_empty() else "complete",
		"fallback_strategy": fallback,
		"sample_rng_state": sample_rng.state, "action_rng_state": action_rng.state
	}
	return _last
