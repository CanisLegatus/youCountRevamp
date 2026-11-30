# SPDX-License-Identifier: AGPL-3.0-or-later
extends "res://ui/layout.gd"

signal finished(score: int)

const Run = preload("res://game/classic_run.gd")
const Record = preload("res://services/local_record.gd")

var run := Run.new()
var answer := ""
var time_label: Label
var time_panel: ColorRect
var task_label: Label
var answer_label: Label
var score_label: Label
var level_label: Label
var feedback_label: Label
var level_banner: Label
var ready_button: Button
var submit_button: Button
var skip_button: Button
var quit_button: Button
var progress: ProgressBar
var hearts: Array[TextureRect] = []
var feedback_tween: Tween
var level_tween: Tween
var progress_tween: Tween
var ending := false
var shown_seconds := -1

const HEART := preload("res://assets/heart.png")
const GRAY_HEART := preload("res://assets/heart_gray.png")


func _ready() -> void:
	background()
	task_label = strip("", 0.8, 0.15, EXAMPLE_BACKGROUND, 50)
	time_label = strip("60", 0.95, 0.15, BACKGROUND, 40)
	time_panel = time_label.get_child(0)
	answer_label = strip("", 0.6, 0.15, ANSWER_BACKGROUND, 50)
	score_label = label("0", Vector2(0.1, 0.95), Vector2(0.2, 0.15), 40)
	level_label = label("0", Vector2(0.9, 0.95), Vector2(0.2, 0.15), 40)
	label("score", Vector2(0.1, 0.9), Vector2(0.2, 0.07), 30)
	label("level", Vector2(0.9, 0.9), Vector2(0.2, 0.07), 30)
	for i in Run.SKIPS:
		hearts.append(picture("heart.png", Vector2(0.4 + i * 0.1, 0.9), Vector2(0.08, 0.08)))
	feedback_label = label("", Vector2(0.68, 0.95), Vector2(0.2, 0.1), 40)
	ready_button = button("Я готов!!!", Vector2(0.5, 0.05), Vector2(0.7, 0.05), _start)
	submit_button = button("Ответ", Vector2(0.5, 0.05), Vector2(0.9, 0.09), _submit)
	skip_button = button("Пропустить", Vector2(0.3, 0.485), Vector2(0.4, 0.05), _skip, 20)
	quit_button = button("Сдаюсь", Vector2(0.7, 0.485), Vector2(0.4, 0.05), _give_up, 20)
	progress = bar(0.7, 0.7)
	level_banner = strip("LEVEL UP!!!", 0.7, 0.05, Color(0.2, 1, 0.2), 25)
	keypad(_key)
	submit_button.hide()
	skip_button.hide()
	quit_button.hide()
	level_banner.hide()
	set_process(false)


func _start() -> void:
	run.start(Time.get_ticks_msec(), randi())
	ready_button.hide()
	_slide_in(submit_button, size.x)
	_slide_in(skip_button, -size.x)
	_slide_in(quit_button, size.x)
	Audio.music("classic")
	_render()
	set_process(true)


func _process(_delta: float) -> void:
	run.advance(Time.get_ticks_msec())
	if run.seconds != shown_seconds:
		_render()
	if run.state == Run.State.FINISHED:
		_end()


func _key(key: String) -> void:
	if run.state == Run.State.PLAYING:
		answer = switch_key(answer, key)
		answer_label.text = answer


func _submit() -> void:
	var previous_level := run.level
	var feedback := run.submit(answer, Time.get_ticks_msec())
	if feedback != Run.Feedback.NONE:
		answer = ""
		_flash(feedback == Run.Feedback.CORRECT)
		Audio.effect("correct" if feedback == Run.Feedback.CORRECT else "wrong")
		if run.level != previous_level:
			_level_up()
	_render()


func _skip() -> void:
	if run.skip(Time.get_ticks_msec()) != Run.Feedback.NONE:
		answer = ""
		_flash(false)
	_render()


func _give_up() -> void:
	run.give_up()
	_render()
	_end()


func _render() -> void:
	shown_seconds = run.seconds
	time_label.text = str(run.seconds)
	task_label.text = str(run.question.get("text", ""))
	answer_label.text = answer
	score_label.text = str(run.score)
	level_label.text = str(run.level)
	skip_button.disabled = run.skips == 0
	for i in hearts.size():
		hearts[i].texture = HEART if i < run.skips else GRAY_HEART
	progress.max_value = Run.BAR_LIMITS[run.level]
	if progress_tween != null:
		progress_tween.kill()
	progress_tween = create_tween()
	progress_tween.tween_property(progress, "value", minf(run.seconds, progress.max_value), 0.2)


func _flash(correct: bool) -> void:
	if feedback_tween != null:
		feedback_tween.kill()
	feedback_label.text = "+25" if correct else "-10"
	feedback_label.modulate = Color("#00ff56") if correct else Color("#ff3333")
	time_panel.color = Color(0.2, 1, 0.2) if correct else Color(1, 0.2, 0.2)
	feedback_tween = create_tween().set_parallel()
	feedback_tween.tween_property(time_panel, "color", BACKGROUND, 0.38)
	feedback_tween.tween_property(feedback_label, "modulate:a", 0.0, 1.0)


func _level_up() -> void:
	if level_tween != null:
		level_tween.kill()
	Audio.effect("level")
	level_banner.show()
	level_banner.position.x = -size.x
	level_tween = create_tween()
	level_tween.tween_property(level_banner, "position:x", 0.0, 0.25)
	level_tween.tween_interval(1.75)
	level_tween.tween_property(level_banner, "position:x", size.x, 0.25)
	level_tween.tween_callback(level_banner.hide)


func _slide_in(control: Control, delta: float) -> void:
	var final_x := control.position.x
	control.position.x += delta
	control.show()
	create_tween().tween_property(control, "position:x", final_x, 0.25)


func _end() -> void:
	if ending:
		return
	ending = true
	set_process(false)
	submit_button.disabled = true
	skip_button.disabled = true
	quit_button.disabled = true
	Audio.music("")
	Audio.effect("end")
	var result := Record.save_if_best(run.score)
	if result != OK:
		push_warning("Could not save the local record: %s" % error_string(result))
	await get_tree().create_timer(2.0).timeout
	finished.emit(run.score)
