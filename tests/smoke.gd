# SPDX-License-Identifier: AGPL-3.0-or-later
extends Node

const Run = preload("res://game/classic_run.gd")
const Main = preload("res://ui/main.tscn")
const Network = preload("res://services/online.gd")

var failures := 0


func _ready() -> void:
	get_tree().create_timer(30.0).timeout.connect(_timed_out)
	_test_classic_rules()
	await _test_screens()
	if "--online" in OS.get_cmdline_user_args():
		await _test_online()
		await _test_duel_screens()
	await get_tree().process_frame
	print("youCount smoke tests: %d failure(s)" % failures)
	get_tree().quit.call_deferred(0 if failures == 0 else 1)


func _test_classic_rules() -> void:
	var run := Run.new()
	run.start(1000, 42)
	_check(run.seconds == 60 and run.skips == 3 and run.level == 0, "start state")
	_check(run.submit("-", 1200) == Run.Feedback.NONE, "invalid answer ignored")
	_check(run.submit(str(int(run.question.answer) + 1), 1200) == Run.Feedback.WRONG, "wrong answer")
	_check(run.seconds == 50, "wrong answer subtracts ten seconds")
	_check(run.skip(1200) == Run.Feedback.SKIP and run.seconds == 40, "skip penalty")
	_check(run.skip(1200) == Run.Feedback.SKIP and run.skip(1200) == Run.Feedback.SKIP, "three skips")
	_check(run.skip(1200) == Run.Feedback.NONE and run.skips == 0, "skip cannot exceed three")
	for i in 24:
		_check(run.submit(str(run.question.answer), 1200) == Run.Feedback.CORRECT, "correct answer")
	_check(run.score == 620 and run.level == 3, "level progression and score")
	run.advance(700000)
	_check(run.state == Run.State.FINISHED and run.seconds == 0 and run.score == 620, "timeout preserves score")
	var surrendered := Run.new()
	surrendered.start(0, 2)
	surrendered.give_up()
	_check(surrendered.state == Run.State.FINISHED, "give up")


func _test_screens() -> void:
	var game := Main.instantiate()
	add_child(game)
	_check(game._screen == "menu", "initial menu")
	game._classic()
	var page: Control = game._page
	_check(page.ready_button.visible and not page.submit_button.visible, "classic ready screen")
	page._start()
	var solution := str(page.run.question.answer)
	for digit in solution:
		page._key(digit)
	page._submit()
	_check(page.run.score >= 84 and page.answer_label.text.is_empty(), "keypad submits real answer")
	page._give_up()
	await get_tree().create_timer(2.15).timeout
	_check(game._screen == "results", "classic result")
	game._lobby()
	_check(game._screen == "lobby" and game._find_button.visible, "lobby opens")
	game._duel_result("Вы проиграли :(((")
	_check(game._screen == "duel_result", "duel result")
	game._menu()
	game.queue_free()


func _test_online() -> void:
	var initial := await Online.records()
	_check(initial.get("ok", false) and initial.get("data", {}).get("records") is Array, "retrieve records")
	var alias := "Smoke %d" % Time.get_ticks_msec()
	var saved := await Online.save_record(alias, 522)
	_check(saved.get("ok", false) and saved.get("data", {}).get("accepted", false), "save record")
	var records := await Online.records()
	var found := false
	for entry in records.get("data", {}).get("records", []):
		if entry.get("name") == alias and int(entry.get("score", -1)) == 522:
			found = true
	_check(found, "saved record appears in the ranking")
	var game := Main.instantiate()
	add_child(game)
	await game._records()
	_check(game._screen == "records", "records screen loads against live server")
	var rank: Array[Node] = game._page.get_children()
	_check(rank.any(func(child: Node) -> bool: return child is Label and alias in child.text), "ranking is rendered")
	game._menu()
	game.queue_free()


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)


func _test_duel_screens() -> void:
	var game := Main.instantiate()
	add_child(game)
	var opponent := Network.new()
	add_child(opponent)
	var invitation: Array[String] = []
	var opposing_state := {}
	opponent.duel_event.connect(func(message: Dictionary) -> void:
		match message.get("type"):
			"invite":
				invitation.append(message.peer.id)
			"duel":
				opposing_state.assign(message)
	)
	game._lobby()
	game._name_field.text = "Smoke Fox"
	game._find_players()
	opponent.join("Smoke Wolf")
	if await _wait_until(func() -> bool: return game._players.get_child_count() == 1, "opponent in lobby"):
		game._players.get_child(0).pressed.emit()
		if await _wait_until(func() -> bool: return not invitation.is_empty(), "duel invitation"):
			opponent.send({"type": "accept", "peer": invitation[0]})
			if await _wait_until(func() -> bool: return game._screen == "duel", "duel opens"):
				await _play_duel(game, opponent, opposing_state)
	opponent.leave()
	opponent.queue_free()
	game._menu()
	game.queue_free()


func _play_duel(game: Node, opponent: Node, opposing_state: Dictionary) -> void:
	var duel: Control = game._page
	duel.ready_button.pressed.emit()
	opponent.send({"type": "ready"})
	if not await _wait_until(func() -> bool: return duel.question > 0, "duel questions arrive"):
		return
	duel.sword.button_pressed = true
	for character in _solve(duel.task_label.text):
		duel._key(character)
	duel.submit_button.pressed.emit()
	if not await _wait_until(func() -> bool: return opposing_state.get("health", 100) == 85, "sword hits opponent"):
		return
	opponent.send({
		"type": "heal",
		"question": int(opposing_state.question),
		"answer": _solve(opposing_state.text),
	})
	await _wait_until(func() -> bool: return opposing_state.get("health", 0) == 100, "opponent heals")
	opponent.leave()
	await _wait_until(func() -> bool: return game._screen == "duel_result", "disconnect settles duel")


func _wait_until(condition: Callable, description: String) -> bool:
	var deadline := Time.get_ticks_msec() + 3500
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var passed: bool = condition.call()
	_check(passed, description)
	return passed


func _solve(task: String) -> String:
	var parser := RegEx.create_from_string("^(-?[0-9]+)([-+*])(-?[0-9]+)$")
	var match_result := parser.search(task)
	if match_result == null:
		return ""
	var left := match_result.get_string(1).to_int()
	var right := match_result.get_string(3).to_int()
	match match_result.get_string(2):
		"+":
			return str(left + right)
		"*":
			return str(left * right)
		_:
			return str(left - right)


func _timed_out() -> void:
	push_error("Smoke tests timed out")
	get_tree().quit(1)
