# SPDX-License-Identifier: AGPL-3.0-or-later
extends Control

const Layout = preload("res://ui/layout.gd")
const Classic = preload("res://ui/classic.gd")
const Duel = preload("res://ui/duel.gd")
const Record = preload("res://services/local_record.gd")

var _page: Control
var _screen := ""
var _name_field: LineEdit
var _status: Label
var _players: VBoxContainer
var _find_button: Button
var _invite: ConfirmationDialog
var _inviter := ""


func _ready() -> void:
	theme = Theme.new()
	theme.default_font = load("res://assets/kivy/Roboto-Regular.ttf")
	get_tree().quit_on_go_back = false
	Online.duel_event.connect(_on_duel_event)
	_menu()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_back()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_back()
		get_viewport().set_input_as_handled()


func _back() -> void:
	if _invite != null and is_instance_valid(_invite):
		_close_invitation(true)
	elif _screen == "classic" and _page.run.state == Classic.Run.State.PLAYING:
		_page._give_up()
	elif _screen == "menu":
		get_tree().quit()
	else:
		_menu()


func _show_screen(name: String, next: Control) -> void:
	if _page != null:
		remove_child(_page)
		_page.queue_free()
	_invite = null
	_inviter = ""
	_page = next
	_screen = name
	_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_page)


func _menu() -> void:
	Online.leave()
	Audio.music("")
	_show_screen("menu", Layout.new())
	_page.picture("back.png", Vector2(0.5, 0.5), Vector2.ONE, true)
	_page.label(str(Record.best()), Vector2(0.2, 0.54), Vector2(0.4, 0.15), 60)
	_page.label("Alpha v2.0 - WildDog", Vector2(0.2, 0.02), Vector2(0.4, 0.15), 15)
	_page.label("Лучший счет:", Vector2(0.2, 0.6), Vector2(0.4, 0.15), 20)
	_page.button("Классический режим", Vector2(0.5, 0.4), Vector2(0.7, 0.1), _classic)
	_page.button("Дуэль", Vector2(0.5, 0.28), Vector2(0.7, 0.1), _lobby)
	_page.button("Рекорды", Vector2(0.5, 0.16), Vector2(0.7, 0.1), _records)


func _classic() -> void:
	var classic := Classic.new()
	classic.finished.connect(_results)
	_show_screen("classic", classic)


func _results(score: int) -> void:
	_show_screen("results", Layout.new())
	_page.background()
	_page.label("Игра окончена", Vector2(0.5, 0.95), Vector2(1.0, 0.15), 40)
	var tier := 200
	for threshold in [300, 400, 500]:
		if score >= threshold:
			tier = threshold
	_page.picture("%d_s.png" % tier, Vector2(0.5, 0.6), Vector2.ONE)
	_page.label("Ваш результат: %d" % score, Vector2(0.5, 0.3), Vector2(1.0, 0.15), 35)
	var nickname: LineEdit = _page.field("Ваше имя", Vector2(0.5, 0.23), Vector2(0.5, 0.05))
	var info: Label = _page.label("", Vector2(0.5, 0.18), Vector2(0.95, 0.04), 16)
	var save: Button = _page.button("Сохранить результат в сети", Vector2(0.5, 0.14), Vector2(0.7, 0.06))
	save.pressed.connect(_save_result.bind(nickname, info, save, score))
	_exit_button()


func _save_result(nickname: LineEdit, info: Label, save: Button, score: int) -> void:
	var player_name := nickname.text.strip_edges()
	if player_name.is_empty():
		info.text = "Введите имя"
		return
	save.disabled = true
	info.text = "Сохранение…"
	var reply := await Online.save_record(player_name, score)
	if not is_instance_valid(info) or not info.is_inside_tree():
		return
	save.disabled = false
	if not reply.ok:
		info.text = "Не удалось сохранить результат"
	elif reply.data.get("accepted", false):
		info.text = "Ваш рекорд сохранен"
		info.modulate = Color("#49ff49")
		save.disabled = true
	else:
		info.text = "Ваш рекорд недостоин"
		info.modulate = Color("#ff5353")


func _records() -> void:
	_show_screen("records", Layout.new())
	_page.picture("back_records.png", Vector2(0.5, 0.5), Vector2.ONE, true)
	_page.label("Чемпионы", Vector2(0.5, 0.68), Vector2(1.0, 0.15), 40)
	var rows: Label = _page.label("Загрузка…", Vector2(0.5, 0.4), Vector2(0.96, 0.43), 25)
	rows.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_exit_button()
	Audio.music("records")
	var reply := await Online.records()
	if not is_instance_valid(rows) or not rows.is_inside_tree():
		return
	if not reply.ok or not reply.data.get("records") is Array:
		rows.text = "Рекорды недоступны"
		return
	var lines := PackedStringArray()
	for row in reply.data.records:
		if row is Dictionary and row.get("name") is String and (row.get("score") is float or row.get("score") is int):
			lines.append("%d. %s - %d" % [lines.size() + 1, row.name, int(row.score)])
		if lines.size() >= 10:
			break
	rows.text = "Рекордов пока нет" if lines.is_empty() else "\n".join(lines)


func _lobby() -> void:
	_show_screen("lobby", Layout.new())
	_page.background()
	_page.label("Соединение", Vector2(0.5, 0.85), Vector2(1.0, 0.15), 40)
	_name_field = _page.field("Ваше имя", Vector2(0.5, 0.6), Vector2(0.5, 0.05))
	_find_button = _page.button("Найти соперника", Vector2(0.5, 0.5), Vector2(0.7, 0.06), _find_players)
	_status = _page.label("", Vector2(0.5, 0.435), Vector2(0.95, 0.05), 17)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.place(scroll, Vector2(0.5, 0.25), Vector2(0.95, 0.3))
	_players = VBoxContainer.new()
	_players.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_players)
	_exit_button()


func _find_players() -> void:
	var player_name := _name_field.text.strip_edges()
	if player_name.is_empty():
		_status.text = "Введите имя"
		return
	_name_field.release_focus()
	_find_button.disabled = true
	_status.text = "Подключение…"
	Online.join(player_name)


func _on_duel_event(message: Dictionary) -> void:
	if _screen == "lobby":
		_on_lobby_event(message)
	elif _screen == "duel":
		match message.get("type"):
			"duel":
				_page.update(message)
			"result":
				_duel_result("Вы победили!" if message.get("result") == "win" else "Вы проиграли :(((")
			"closed":
				_duel_result("Связь прервана")


func _on_lobby_event(message: Dictionary) -> void:
	match message.get("type"):
		"joined":
			_status.text = "Ищем соперников…"
		"players":
			_show_players(message.get("players", []))
		"invite":
			_invitation(message.get("peer", {}))
		"invite_closed":
			if message.get("peer", {}).get("id", "") == _inviter:
				_close_invitation(false)
		"declined":
			_status.text = "Соперник отклонил приглашение"
		"matched":
			_close_invitation(false)
			_show_screen("duel", Duel.new())
		"error":
			_status.text = "Проверьте имя" if message.get("error") == "invalid_name" else "Соперник недоступен"
			if message.get("error") == "invalid_name":
				Online.leave()
				_find_button.disabled = false
		"closed":
			_close_invitation(false)
			_show_players([])
			_status.text = "Соединение недоступно"
			_find_button.disabled = false


func _show_players(players: Variant) -> void:
	if players is not Array:
		return
	for child in _players.get_children():
		_players.remove_child(child)
		child.queue_free()
	if _status.text == "Ищем соперников…" or _status.text == "Соперников пока нет":
		_status.text = "Соперников пока нет" if players.is_empty() else ""
	for player in players:
		if player is not Dictionary:
			continue
		var peer_id := str(player.get("id", ""))
		var handle := str(player.get("name", ""))
		var invite_button: Button = _page.make_button(handle, _invite_player.bind(peer_id))
		invite_button.custom_minimum_size.y = 736.0 / 12.0
		_players.add_child(invite_button)


func _invite_player(peer_id: String) -> void:
	if Online.send({"type": "invite", "peer": peer_id}):
		_status.text = "Приглашение отправлено"


func _invitation(player: Dictionary) -> void:
	_close_invitation(false)
	_inviter = str(player.get("id", ""))
	_invite = ConfirmationDialog.new()
	_invite.title = "Дуэль"
	_invite.dialog_text = "Вас приглашает в игру %s" % str(player.get("name", ""))
	_invite.ok_button_text = "Да"
	_invite.cancel_button_text = "Нет"
	_invite.confirmed.connect(func():
		Online.send({"type": "accept", "peer": _inviter})
		_close_invitation(false)
	)
	_invite.canceled.connect(_close_invitation.bind(true))
	_page.add_child(_invite)
	_invite.popup_centered(Vector2i(330, 170))


func _close_invitation(decline: bool) -> void:
	if _invite == null or not is_instance_valid(_invite):
		return
	if decline:
		Online.send({"type": "decline", "peer": _inviter})
	_invite.hide()
	_invite.queue_free()
	_invite = null
	_inviter = ""


func _duel_result(text: String) -> void:
	Online.leave()
	_show_screen("duel_result", Layout.new())
	_page.background()
	_page.label(text, Vector2(0.5, 0.85), Vector2(1.0, 0.15), 40)
	_exit_button()


func _exit_button() -> void:
	_page.button("Выйти", Vector2(0.5, 0.07), Vector2(0.7, 0.06), _menu)
