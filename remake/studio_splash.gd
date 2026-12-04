extends CanvasLayer

signal finished

const ART := preload("res://assets/studio_406.png")
var _sequence: Tween
var _art: TextureRect
var _done := false


func _ready() -> void:
	layer = 100
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	_art = TextureRect.new()
	_art.texture = ART
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.accessibility_name = "Studio 406"
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art.offset_bottom = -68
	_art.modulate.a = 0.0
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.add_child(_art)
	var skip := Button.new()
	skip.text = "Skip"
	background.add_child(skip)
	skip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	skip.offset_left = -92
	skip.offset_top = -53
	skip.offset_right = -16
	skip.offset_bottom = -15
	skip.pressed.connect(_finish)
	_sequence = create_tween()
	_sequence.tween_property(_art, "modulate:a", 1.0, 2.0)
	_sequence.tween_interval(6.0)
	_sequence.tween_property(_art, "modulate:a", 0.0, 2.0)
	_sequence.finished.connect(_finish)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	_sequence.kill()
	finished.emit()
	queue_free()
