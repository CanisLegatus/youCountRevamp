# SPDX-License-Identifier: AGPL-3.0-or-later
extends RefCounted

const OPERATORS := ["-", "+", "*"]

static func generate(level: int, rng: RandomNumberGenerator) -> Dictionary:
	var operator: String = OPERATORS[rng.randi_range(0, 1 if level == 0 else 2)]
	if level == 3:
		operator = "*"

	var left: int
	var right: int
	if level == 0 or operator == "*":
		left = rng.randi_range(1, 10 if level == 1 else 99)
		right = rng.randi_range(1, 99)
	else:
		var limit := 99 if level == 1 else 999
		left = rng.randi_range(-limit, limit)
		right = rng.randi_range(-limit, limit)

	var answer := left - right
	match operator:
		"+":
			answer = left + right
		"*":
			answer = left * right
	return {"text": "%d%s%d" % [left, operator, right], "answer": answer}
