class_name FPSCounter
extends CanvasLayer

@onready var label: Label = $Label
@onready var chunk_progress_label: Label = $ChunkProgressLabel

func _process(_delta: float) -> void:
	var fps: int = int(Engine.get_frames_per_second())
	label.text = "%d fps" % fps
