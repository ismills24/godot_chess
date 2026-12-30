class_name ItemCards
extends HBoxContainer
## A row of plain 2D cards for the run's relics or consumables, in the battle HUD. An empty slot is an
## outline; a filled one shows the item's name, and hovering it shows its description.
##
##   var relics := ItemCards.new()
##   _hud.add_child(relics)
##   relics.show_items(_match.Relics(), "left")

const CARD_SIZE := Vector2(116, 66)
const MARGIN := 22.0


## items: one entry per slot, {} when empty or {id, name, description}. anchor: "left" or "right" top corner.
func show_items(items: Array, anchor: String) -> void:
	for child in get_children():
		child.queue_free()
	add_theme_constant_override("separation", 10)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for item: Dictionary in items:
		add_child(_card(item))
	var width := items.size() * CARD_SIZE.x + maxi(items.size() - 1, 0) * 10.0
	if anchor == "right":
		set_anchors_preset(Control.PRESET_TOP_RIGHT)
		offset_left = -MARGIN - width
		offset_right = -MARGIN
	else:
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		offset_left = MARGIN
		offset_right = MARGIN + width
	# Relics sit in the very corner; consumables hang below the run clock and its "+0:05" flash.
	offset_top = MARGIN if anchor == "left" else 120.0
	offset_bottom = offset_top + CARD_SIZE.y


func _card(item: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = CARD_SIZE
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(6)
	style.set_border_width_all(2)
	style.set_content_margin_all(6)
	if item.is_empty():
		style.bg_color = Color(0, 0, 0, 0.0)
		style.border_color = Color("f0d6a0", 0.35)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		style.bg_color = Color("2a1f14", 0.92)
		style.border_color = Color("c9a45c")
		card.tooltip_text = "%s\n%s" % [item["name"], item["description"]]
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		var label := Label.new()
		label.text = item["name"]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 17)
		label.add_theme_color_override("font_color", Color("f0d6a0"))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(label)
	card.add_theme_stylebox_override("panel", style)
	return card
