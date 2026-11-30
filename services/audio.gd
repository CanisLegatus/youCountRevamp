# SPDX-License-Identifier: AGPL-3.0-or-later
extends Node

const TRACKS := {
	"classic": "res://assets/main.ogg",
	"records": "res://assets/records.ogg",
}
const SOUNDS := {
	"correct": "res://assets/correct.ogg",
	"wrong": "res://assets/wrong.ogg",
	"level": "res://assets/lev.wav",
	"end": "res://assets/buzz.wav",
}

var _music: AudioStreamPlayer
var _effects: Dictionary[String, AudioStreamPlayer] = {}


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_music = AudioStreamPlayer.new()
	add_child(_music)
	for sound in SOUNDS:
		var player := AudioStreamPlayer.new()
		player.stream = load(SOUNDS[sound])
		player.max_polyphony = 2
		add_child(player)
		_effects[sound] = player


func music(track: String) -> void:
	if _music == null:
		return
	_music.stop()
	if not TRACKS.has(track):
		_music.stream = null
		return
	var stream: AudioStreamOggVorbis = load(TRACKS[track])
	stream.loop = track == "classic"
	_music.volume_db = linear_to_db(0.3) if track == "classic" else 0.0
	_music.stream = stream
	_music.play()


func effect(sound: String) -> void:
	if _effects.has(sound):
		_effects[sound].play()
