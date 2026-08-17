class_name Distort
extends RefCounted

var source: RefCounted
var distort: RefCounted

func _init(p_source: RefCounted, p_distort: RefCounted) -> void:
	source = p_source
	distort = p_distort

func get_value(x: float, y: float) -> float:
	return source.get_value(x + distort.get_value(x, y), y)
