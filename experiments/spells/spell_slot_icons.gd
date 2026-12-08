extends Control
## Every spell's slot icon side by side, for the demo still (tools/demos/render_stills.sh).

const SpellSlot := preload("res://common/spell_slot.gd")
const SPELLS := ["", "throw-net", "raise-wall", "ignite", "freeze"]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.16, 0.14, 0.12)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	row.position = Vector2(80, 80)
	row.scale = Vector2(2.5, 2.5)
	add_child(row)
	for id in SPELLS:
		var column := VBoxContainer.new()
		var slot: Control = SpellSlot.new()
		slot.spell_id = id
		column.add_child(slot)
		var label := Label.new()
		label.text = id if id != "" else "(empty)"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(label)
		row.add_child(column)
