# SPDX-License-Identifier: AGPL-3.0-or-later
extends "res://ui/layout.gd"

var task_label: Label
var answer_label: Label
var notice: Label
var health: ProgressBar
var ready_button: Button
var submit_button: Button
var shield: TextureButton
var sword: TextureButton
var answer := ""
var question := 0
var expecting_reply := false


func _ready() -> void:
	background()
	task_label = strip("", 0.93, 0.15, EXAMPLE_BACKGROUND, 50)
	answer_label = strip("", 0.73, 0.15, ANSWER_BACKGROUND, 50)
	var stances := ButtonGroup.new()
	shield = _stance("shield", Vector2(0.3, 0.55), Vector2(0.4, 0.2), stances)
	sword = _stance("sword", Vector2(0.7, 0.55), Vector2(0.36, 0.2), stances)
	shield.button_pressed = true
	health = bar(0.83, 1.0)
	health.value = 100
	keypad(_key)
	ready_button = button("Готов", Vector2(0.5, 0.05), Vector2(0.9, 0.09), _start)
	submit_button = button("Ответ", Vector2(0.5, 0.05), Vector2(0.9, 0.09), _submit)
	notice = label("", Vector2(0.5, 0.05), Vector2(0.9, 0.09), 17)
	submit_button.hide()


func update(message: Dictionary) -> void:
	health.value = clampi(int(message.get("health", 100)), 0, 100)
	if not message.get("ready", false):
		return
	question = int(message.get("question", 0))
	task_label.text = str(message.get("text", ""))
	ready_button.hide()
	notice.hide()
	submit_button.show()
	var feedback := str(message.get("feedback", ""))
	if not feedback.is_empty():
		if feedback == "wrong":
			Audio.effect("wrong")
		expecting_reply = false
	submit_button.disabled = expecting_reply


func _start() -> void:
	if Online.send({"type": "ready"}):
		ready_button.hide()
		notice.text = "Ждём готовности соперника…"


func _key(key: String) -> void:
	if question != 0 and not expecting_reply:
		answer = switch_key(answer, key)
		answer_label.text = answer


func _submit() -> void:
	if expecting_reply or question == 0 or not answer.is_valid_int():
		return
	var action := "heal" if shield.button_pressed else "attack"
	if Online.send({"type": action, "question": question, "answer": answer}):
		expecting_reply = true
		submit_button.disabled = true
		answer = ""
		answer_label.text = ""


func _stance(asset: String, center: Vector2, extent: Vector2, group: ButtonGroup) -> TextureButton:
	var item := TextureButton.new()
	item.texture_normal = load("res://assets/%s_button.png" % asset)
	item.texture_pressed = load("res://assets/%s_button_on.png" % asset)
	item.ignore_texture_size = true
	item.stretch_mode = TextureButton.STRETCH_SCALE
	item.toggle_mode = true
	item.button_group = group
	item.tooltip_text = "Щит" if asset == "shield" else "Меч"
	place(item, center, extent)
	return item
