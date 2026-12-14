class_name PS1PostProcess
extends CanvasLayer

## Optional Retro PS1 Post-Processing Controller.
## Sits on a lower CanvasLayer (layer = 1) than UIManager (layer = 10)
## so all arcade HUD text remains crisp while the 3D scene gets subtle PS1 dithering.

const PS1_SHADER := preload("res://shaders/ps1_post_process.gdshader")

@export var enable_ps1_filter: bool = true:
	set(value):
		enable_ps1_filter = value
		_apply_settings()

@export_range(1.0, 4.0, 0.5) var pixel_size: float = 1.5:
	set(value):
		pixel_size = value
		_apply_settings()

@export_range(8.0, 64.0, 1.0) var color_depth: float = 32.0:
	set(value):
		color_depth = value
		_apply_settings()

@export_range(0.0, 1.0, 0.05) var dither_strength: float = 0.35:
	set(value):
		dither_strength = value
		_apply_settings()

var _rect: ColorRect
var _mat: ShaderMaterial


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = PS1_SHADER

	_rect = ColorRect.new()
	_rect.name = "PS1FilterRect"
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	add_child(_rect)

	_apply_settings()


func _apply_settings() -> void:
	if _rect == null or _mat == null:
		return
	_rect.visible = enable_ps1_filter
	_mat.set_shader_parameter("pixel_size", pixel_size)
	_mat.set_shader_parameter("color_depth", color_depth)
	_mat.set_shader_parameter("dither_strength", dither_strength)
