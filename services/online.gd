# SPDX-License-Identifier: AGPL-3.0-or-later
extends Node

signal duel_event(message: Dictionary)

const CONNECT_TIMEOUT_MS := 8000
const MAX_WEBSOCKET_BYTES := 128 * 1024

var _base_url: String
var _socket: WebSocketPeer
var _pending_name := ""
var _connected := false
var _deadline := 0


func _ready() -> void:
	_base_url = OS.get_environment("YOUCOUNT_SERVER_URL").strip_edges()
	if _base_url.is_empty():
		_base_url = str(ProjectSettings.get_setting("youcount/network/base_url"))
	_base_url = _base_url.trim_suffix("/")
	set_process(false)


func records() -> Dictionary:
	return await _request("/api/v1/records", HTTPClient.METHOD_GET)


func save_record(player_name: String, score: int) -> Dictionary:
	return await _request("/api/v1/records", HTTPClient.METHOD_POST, {"name": player_name, "score": score})


func join(player_name: String) -> void:
	leave()
	_pending_name = player_name
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = MAX_WEBSOCKET_BYTES
	var url := "wss://" + _base_url.trim_prefix("https://") if _base_url.begins_with("https://") else "ws://" + _base_url.trim_prefix("http://")
	var error := _socket.connect_to_url(url + "/api/v1/duel")
	if error != OK:
		leave()
		duel_event.emit({"type": "closed"})
		return
	_deadline = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	set_process(true)


func send(message: Dictionary) -> bool:
	if _socket == null or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	return _socket.send_text(JSON.stringify(message)) == OK


func leave() -> void:
	set_process(false)
	if _socket != null:
		_socket.close()
		_socket = null
	_connected = false


func _process(_delta: float) -> void:
	var socket := _socket
	socket.poll()
	var state := socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
			send({"type": "join", "name": _pending_name})
		while _socket == socket and socket.get_available_packet_count() > 0:
			var parsed: Variant = JSON.parse_string(socket.get_packet().get_string_from_utf8())
			if parsed is Dictionary:
				duel_event.emit(parsed)
	elif state == WebSocketPeer.STATE_CLOSED or (not _connected and Time.get_ticks_msec() >= _deadline):
		leave()
		duel_event.emit({"type": "closed"})


func _request(path: String, method: HTTPClient.Method, body := {}) -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = 8.0
	request.body_size_limit = 64 * 1024
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json"]) if method == HTTPClient.METHOD_POST else PackedStringArray()
	var payload := JSON.stringify(body) if method == HTTPClient.METHOD_POST else ""
	var error := request.request(_base_url + path, headers, method, payload)
	if error != OK:
		request.queue_free()
		return {"ok": false}
	var reply: Array = await request.request_completed
	request.queue_free()
	if reply[0] != HTTPRequest.RESULT_SUCCESS or reply[1] != 200:
		return {"ok": false, "status": reply[1]}
	var parsed: Variant = JSON.parse_string(reply[3].get_string_from_utf8())
	if parsed is not Dictionary:
		return {"ok": false}
	return {"ok": true, "data": parsed}
