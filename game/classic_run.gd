# SPDX-License-Identifier: AGPL-3.0-or-later
extends RefCounted

const Questions = preload("res://game/questions.gd")
const START_SECONDS := 60
const CORRECT_BONUS := 25
const WRONG_PENALTY := 10
const SKIPS := 3
const LEVEL_THRESHOLDS := [250, 400, 600]
const BAR_LIMITS := [250, 400, 600, 1000]

enum State { READY, PLAYING, FINISHED }
enum Feedback { NONE, CORRECT, WRONG, SKIP }

var state := State.READY
var question: Dictionary = {}
var seconds := START_SECONDS
var score := 0
var skips := SKIPS
var level := 0
var last_feedback := Feedback.NONE
var _deadline_ms := 0
var _rng := RandomNumberGenerator.new()


func start(now_ms: int, seed_value: int) -> void:
	if state != State.READY:
		return
	_rng.seed = seed_value
	_deadline_ms = now_ms + START_SECONDS * 1000
	state = State.PLAYING
	_next_question()


func advance(now_ms: int) -> void:
	if state != State.PLAYING:
		return
	seconds = maxi(0, ceili(float(_deadline_ms - now_ms) / 1000.0))
	if seconds == 0:
		state = State.FINISHED


func submit(answer: String, now_ms: int) -> Feedback:
	advance(now_ms)
	last_feedback = Feedback.NONE
	if state != State.PLAYING or not answer.is_valid_int():
		return last_feedback
	if answer.to_int() == int(question.answer):
		_deadline_ms += CORRECT_BONUS * 1000
		advance(now_ms)
		score = maxi(score, seconds)
		level = 0
		for threshold in LEVEL_THRESHOLDS:
			if score >= threshold:
				level += 1
		_next_question()
		last_feedback = Feedback.CORRECT
	else:
		_deadline_ms -= WRONG_PENALTY * 1000
		advance(now_ms)
		last_feedback = Feedback.WRONG
	return last_feedback


func skip(now_ms: int) -> Feedback:
	advance(now_ms)
	if state != State.PLAYING or skips == 0:
		return Feedback.NONE
	skips -= 1
	_deadline_ms -= WRONG_PENALTY * 1000
	advance(now_ms)
	if state == State.PLAYING:
		_next_question()
	return Feedback.SKIP


func give_up() -> void:
	if state == State.PLAYING:
		seconds = 0
		state = State.FINISHED


func _next_question() -> void:
	question = Questions.generate(level, _rng)
