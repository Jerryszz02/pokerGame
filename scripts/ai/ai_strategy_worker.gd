class_name AiStrategyWorker
extends RefCounted
## Offline only. Main-thread owners start, cancel, join and validate each job.

var _thread: Thread
var _token: CoachCancellation
var _turn: Array

func start(game: PokerRound, seat: int, strategy: AiStrategy, generation: int) -> Error:
	if _thread != null:
		return ERR_BUSY
	_token = CoachCancellation.new()
	var job := AiDecision.prepare_offline(game, seat, strategy, _token)
	if not job.is_valid():
		return ERR_INVALID_PARAMETER
	_turn = _stamp(game, generation)
	_thread = Thread.new()
	var error := _thread.start(job)
	if error != OK:
		_thread = null
	return error

func is_ready() -> bool:
	return _thread != null and not _thread.is_alive()

func cancel() -> void:
	if _thread != null:
		_token.cancel()

func take_result(game: PokerRound, generation: int) -> Dictionary:
	if not is_ready():
		return {}
	var result: Dictionary = _thread.wait_to_finish()
	_thread = null
	if _token.is_cancelled() or game == null or _stamp(game, generation) != _turn:
		return {}
	return result

func finish() -> void:
	if _thread != null:
		cancel()
		_thread.wait_to_finish()
		_thread = null

static func _stamp(game: PokerRound, generation: int) -> Array:
	return [game.get_instance_id(), generation, game.match_id, game.hand_number,
		game.current_player_index, game.stage, game.public_action_history.size(), game.current_bet]
