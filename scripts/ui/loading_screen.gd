class_name LoadingScreen
extends CanvasLayer

@onready var title_label: Label = $CenterContainer/PanelContainer/VBoxContainer/TitleLabel
@onready var status_label: Label = $CenterContainer/PanelContainer/VBoxContainer/StatusLabel
@onready var progress_bar: ProgressBar = $CenterContainer/PanelContainer/VBoxContainer/ProgressBar

func set_progress(title: String, status: String, percent: float) -> void:
	if title_label:
		title_label.text = title
	if status_label:
		status_label.text = status
	if progress_bar:
		progress_bar.value = percent
