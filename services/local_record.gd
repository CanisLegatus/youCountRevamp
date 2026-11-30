# SPDX-License-Identifier: AGPL-3.0-or-later
extends RefCounted

const SAVE_PATH := "user://record.cfg"

static func best() -> int:
	var record := ConfigFile.new()
	if record.load(SAVE_PATH) != OK:
		return 0
	var value: Variant = record.get_value("classic", "best", 0)
	return maxi(0, value) if value is int else 0


static func save_if_best(score: int) -> Error:
	if score <= best():
		return OK
	var record := ConfigFile.new()
	record.set_value("classic", "best", score)
	var temporary := SAVE_PATH + ".tmp"
	var result := record.save(temporary)
	if result != OK:
		return result
	return DirAccess.rename_absolute(temporary, SAVE_PATH)
