class_name Crosshair
extends CenterContainer

func _draw() -> void:
	var center := size / 2.0
	var color := Color(1.0, 1.0, 1.0, 0.8)
	var length: float = 8.0
	var thickness: float = 2.0
	
	# Ligne horizontale
	draw_line(center - Vector2(length, 0), center + Vector2(length, 0), color, thickness)
	# Ligne verticale
	draw_line(center - Vector2(0, length), center + Vector2(0, length), color, thickness)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
