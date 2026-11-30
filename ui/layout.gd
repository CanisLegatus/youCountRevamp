# SPDX-License-Identifier: AGPL-3.0-or-later
extends Control

const BACKGROUND := Color(0.2, 0.2, 0.2)
const EXAMPLE_BACKGROUND := Color(0.7, 0.2, 0.2)
const ANSWER_BACKGROUND := Color(0.4, 0.2, 0.5)

# Regions from the Kivy default theme, converted from its bottom-left origin.
const REGIONS := {
	"button": Rect2(80, 393, 29, 37),
	"button_pressed": Rect2(173, 393, 29, 37),
	"button_disabled": Rect2(111, 393, 29, 37),
	"progressbar": Rect2(332, 261, 32, 24),
	"progressbar_background": Rect2(392, 261, 24, 24),
}

var _button_theme: Theme


func place(control: Control, center: Vector2, extent: Vector2) -> void:
	add_child(control)
	var midpoint := Vector2(center.x, 1.0 - center.y)
	var minimum := midpoint - extent / 2.0
	var maximum := midpoint + extent / 2.0
	control.set_anchor(SIDE_LEFT, minimum.x)
	control.set_anchor(SIDE_TOP, minimum.y)
	control.set_anchor(SIDE_RIGHT, maximum.x)
	control.set_anchor(SIDE_BOTTOM, maximum.y)
	control.offset_left = 0
	control.offset_top = 0
	control.offset_right = 0
	control.offset_bottom = 0


func background(color := BACKGROUND) -> ColorRect:
	var panel := ColorRect.new()
	panel.color = color
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	return panel


func picture(asset: String, center: Vector2, extent: Vector2, stretch := false) -> TextureRect:
	var image := TextureRect.new()
	image.texture = load("res://assets/" + asset)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_SCALE if stretch else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(image, center, extent)
	return image


func label(text: String, center: Vector2, extent: Vector2, font_size: int) -> Label:
	var item := Label.new()
	item.text = text
	item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.add_theme_font_size_override("font_size", font_size)
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(item, center, extent)
	return item


func strip(text: String, center_y: float, height: float, color: Color, font_size: int) -> Label:
	var item := label(text, Vector2(0.5, center_y), Vector2(1.0, height), font_size)
	var panel := ColorRect.new()
	panel.color = color
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.show_behind_parent = true
	item.add_child(panel)
	return item


func button(text: String, center: Vector2, extent: Vector2, handler := Callable(), font_size := 15) -> Button:
	var item := make_button(text, handler, font_size)
	place(item, center, extent)
	return item


func make_button(text: String, handler := Callable(), font_size := 15) -> Button:
	if _button_theme == null:
		_button_theme = Theme.new()
		var normal := _atlas_style("button", 12)
		_button_theme.set_stylebox("normal", "Button", normal)
		_button_theme.set_stylebox("hover", "Button", normal)
		_button_theme.set_stylebox("pressed", "Button", _atlas_style("button_pressed", 12))
		_button_theme.set_stylebox("disabled", "Button", _atlas_style("button_disabled", 12))
	var item := Button.new()
	item.text = text
	item.theme = _button_theme
	item.add_theme_font_size_override("font_size", font_size)
	if handler.is_valid():
		item.pressed.connect(handler)
	return item


func field(placeholder: String, center: Vector2, extent: Vector2) -> LineEdit:
	var input := LineEdit.new()
	input.placeholder_text = placeholder
	input.max_length = 24
	input.add_theme_font_size_override("font_size", 25)
	input.add_theme_color_override("font_color", Color("#222222"))
	input.add_theme_color_override("font_placeholder_color", Color("#727272"))
	input.add_theme_color_override("caret_color", Color("#222222"))
	input.add_theme_stylebox_override("normal", _button_style(Color("#f5f5f5"), Color("#a0a0a0")))
	place(input, center, extent)
	return input


func keypad(handler: Callable) -> void:
	var keys := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "CLS", "0", "-"]
	var cell := Vector2(0.8 / 3.0, 0.35 / 4.0)
	for i in keys.size():
		@warning_ignore("integer_division")
		var center := Vector2(0.1 + (i % 3 + 0.5) * cell.x, 0.45 - (i / 3 + 0.5) * cell.y)
		button(keys[i], center, cell, handler.bind(keys[i]), 35)


func bar(center_y: float, width: float) -> ProgressBar:
	var item := ProgressBar.new()
	item.show_percentage = false
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.add_theme_stylebox_override("background", _atlas_style("progressbar_background", 4))
	item.add_theme_stylebox_override("fill", _atlas_style("progressbar", 4))
	place(item, Vector2(0.5, center_y), Vector2(width, 0.014))
	return item


func switch_key(buffer: String, key: String) -> String:
	match key:
		"CLS":
			return ""
		"-":
			return buffer.substr(1) if buffer.begins_with("-") else "-" + buffer
	if buffer.trim_prefix("-").length() < 7:
		return buffer + key
	return buffer


func _button_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	return style


func _atlas_style(region: String, margin: float) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = load("res://assets/kivy/defaulttheme-0.png")
	style.region_rect = REGIONS[region]
	for side in [SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM, SIDE_LEFT]:
		style.set_texture_margin(side, margin)
		style.set_content_margin(side, 0)
	return style
