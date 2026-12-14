class_name UIManager
extends CanvasLayer

## Razor-Sharp 1920x1080 Retro Arcade Fishing HUD + Menus for Lake Strike (Godot 4).
## - Standardized to 1920x1080 reference layout with slim, edge-hugging native _draw() widgets.
## - Zero blurry upscaled sprites, zero empty boxes, crisp 2-3px borders & hard red arcade shadows.
## - Preserves Main Menu, Pause Menu (ESC), Options Panel, Trophy Log, Action Banners & Catch Reveal.

signal start_game_pressed
signal duration_selected(seconds: float)
signal play_again_pressed
signal change_time_pressed
signal keep_catch_pressed
signal lure_selected(lure_type: String)
signal return_to_main_menu_pressed
signal quit_game_pressed
signal settings_changed

@export_group("Arcade Typography")
@export var arcade_font: Font

const LAKEBED_DEPTH_Y := -2.2
const WATER_LEVEL_Y := 0.0
const SHADER_DANGER_VIGNETTE := preload("res://shaders/danger_vignette.gdshader")

var trophy_storage: TrophyStorage
var settings_storage: SettingsStorage
var _audio_mgr: AudioManager
var _font: Font
var _current_state: String = "TITLE"
var _active_lure_name: String = "POPPER"

# Scene references for live Depth Meter & Reel animation
var _lure_node: Node3D
var _bass_node: Node3D

# --- 1920x1080 RETRO HUD COMPONENTS ---
# 1. Top Center Wide Arcade Distance Counter (e.g. "30.8")
var top_counter_root: Control
var top_counter_scale_wrap: Control
var top_int_shadow: Label
var top_int_label: Label
var top_dot_shadow: Label
var top_dot_label: Label
var top_frac_shadow: Label
var top_frac_label: Label
var fight_status_panel: PanelContainer
var fight_status_label: Label
var fight_status_sub_label: Label

# Dynamic Bottom-Center Control Guide Bar + Critical Tension Vignette
var control_guide_root: Control
var control_guide_hbox: HBoxContainer
var _active_keycaps: Array[Dictionary] = []
var danger_vignette_rect: ColorRect
var danger_vignette_mat: ShaderMaterial

var _fight_cue_mode: String = "REEL" # "REEL" | "HOLD_OFF" | "SLACK"
var _fight_cue_time: float = 0.0
var _danger_beep_cooldown: float = 0.0
var _is_critical_tension: bool = false

# 2. Left Slim Vertical Depth Gauge (DEP)
var depth_root: Control
var depth_widget: RetroHUDWidgets.DepthGaugeWidget

# 3. Bottom-Left Compact LINE Box ("LINE   7.9 m")
var line_box_root: PanelContainer
var line_value_shadow: Label
var line_value_label: Label

# 4. Right Tapered Vertical Tension Gauge (TEN) + 5. Crisp Vector Reel Icon
var tension_root: Control
var tension_shake_wrap: Control
var tension_widget: RetroHUDWidgets.TensionGaugeWidget
var tension_header_label: Label
var reel_widget: RetroHUDWidgets.ReelIconWidget
var _tension_base_pos: Vector2 = Vector2.ZERO
var _tension_danger_time: float = 0.0
var _is_tension_danger: bool = false

# Compact Top-Left Spot & Top-Right Menu Strip
var top_bar_strip: Control
var zone_label: Label
var active_lure_label: Label
var btn_trophy: Button
var btn_menu_esc: Button

# Lure Switcher (Bottom-Left during IDLE_AIM)
var lure_box: HBoxContainer
var btn_popper: Button
var btn_crankbait: Button

# Main Menu
var title_overlay: Control
var btn_start: Button
var _title_pulse_tween: Tween

# Pause Menu & Options Panel
var pause_backdrop: ColorRect
var options_backdrop: ColorRect
var _options_return_to: String = "MAIN_MENU"
var btn_opt_sfx: Button
var slider_opt_sfx: HSlider
var lbl_opt_sfx_pct: Label
var btn_opt_music: Button
var slider_opt_music: HSlider
var lbl_opt_music_pct: Label
var btn_opt_amb: Button
var slider_opt_amb: HSlider
var lbl_opt_amb_pct: Label
var btn_opt_ps1: Button

# Top-Third Action Banner ("HIT!!", "FISH ON!!", "LINE SNAPPED!")
var banner_anchor: Control
var banner_label: Label
var banner_sub_label: Label
var strike_bar_bg: Panel
var strike_bar_fill: ColorRect
var _banner_tween: Tween

# Catch Reveal Card
var catch_panel: PanelContainer
var catch_species_label: Label
var catch_zone_label: Label
var catch_weight_label: Label
var catch_length_label: Label
var catch_best_label: Label
var catch_record_stamp: PanelContainer
var _catch_tween: Tween

# Trophy Log Modal
var trophy_backdrop: ColorRect
var trophy_summary_label: Label
var trophy_list_box: VBoxContainer

# Time Select Panel (30 SEC / 1 MIN)
var time_select_backdrop: ColorRect

# Session Results Modal (TIME'S UP!) + 3D Fish Showcase SubViewport
var results_backdrop: ColorRect
var results_mode_label: Label
var results_total_fish_label: Label
var results_total_weight_label: Label
var results_biggest_label: Label
var results_list_box: VBoxContainer
var results_showcase_panel: PanelContainer
var results_viewport_cam: Camera3D
var results_fish_root: Node3D
var _showcase_fishes: Array[Dictionary] = []
var _showcase_time: float = 0.0

# Countdown 10s warning pulse state
var _timer_warning_active: bool = false
var _timer_warning_time: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(storage: TrophyStorage, settings: SettingsStorage = null, audio_mgr: AudioManager = null) -> void:
	trophy_storage = storage
	settings_storage = settings if settings != null else SettingsStorage.new()
	_audio_mgr = audio_mgr
	_resolve_font()
	_cache_world_nodes()
	_build_ui()
	_sync_options_ui()
	refresh_trophy_count()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and (k.keycode == KEY_ESCAPE or k.keycode == KEY_P):
			if options_backdrop != null and options_backdrop.visible:
				_close_options()
				get_viewport().set_input_as_handled()
			elif trophy_backdrop != null and trophy_backdrop.visible:
				close_trophy_modal()
				get_viewport().set_input_as_handled()
			elif time_select_backdrop != null and time_select_backdrop.visible:
				close_time_select()
				get_viewport().set_input_as_handled()
			elif _current_state != "TITLE" and _current_state != "TIME_UP":
				toggle_pause_menu()
				get_viewport().set_input_as_handled()


func _resolve_font() -> void:
	if arcade_font != null:
		_font = arcade_font
		return
	var sys := SystemFont.new()
	# Wide, chunky bold arcade fallback fonts
	sys.font_names = PackedStringArray(["Arial Black", "Verdana", "Segoe UI Black", "Impact"])
	sys.font_weight = 900
	sys.font_stretch = 125
	_font = sys


func _cache_world_nodes() -> void:
	var p := get_parent()
	if p == null:
		return
	_lure_node = p.get_node_or_null("Lure") as Node3D
	_bass_node = p.get_node_or_null("BassFish") as Node3D


func _play_click() -> void:
	if _audio_mgr != null:
		_audio_mgr.play_ui_click()


func _make_ls(size: int, color: Color, outline: int = 5, outline_col: Color = Color.BLACK, shadow_off: Vector2 = Vector2(3, 3), shadow_col: Color = Color(0, 0, 0, 0.9)) -> LabelSettings:
	var ls := LabelSettings.new()
	ls.font = _font
	ls.font_size = size
	ls.font_color = color
	ls.outline_size = outline
	ls.outline_color = outline_col
	ls.shadow_size = 0 # Hard crisp drop shadow (zero blur)
	ls.shadow_color = shadow_col
	ls.shadow_offset = shadow_off
	return ls


func _make_arcade_box(bg: Color, border: Color = Color.BLACK, border_w: int = 3, skew_x: float = -0.08, radius: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.skew = Vector2(skew_x, 0.0)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.85)
	sb.shadow_size = 0
	sb.shadow_offset = Vector2(4, 4)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


func _attach_btn_juice(btn: Button) -> void:
	btn.mouse_entered.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var tw := create_tween()
		tw.tween_property(btn, "scale", Vector2(1.06, 1.06), 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	btn.mouse_exited.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var tw := create_tween()
		tw.tween_property(btn, "scale", Vector2.ONE, 0.08).set_trans(Tween.TRANS_SINE)
	)
	btn.pressed.connect(_play_click)


func _style_arcade_btn(btn: Button, bg: Color, hover_bg: Color, text_col: Color = Color.WHITE, font_size: int = 20, attach_juice: bool = true) -> void:
	var normal := _make_arcade_box(bg, Color.BLACK, 3, -0.08)
	var hover := _make_arcade_box(hover_bg, Color("#ffe600"), 3, -0.08)
	var pressed := _make_arcade_box(hover_bg.darkened(0.15), Color.WHITE, 3, -0.08)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_font_override("font", _font)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", text_col)
	btn.add_theme_color_override("font_pressed_color", text_col)
	btn.add_theme_color_override("font_outline_color", Color.BLACK)
	btn.add_theme_constant_override("outline_size", 4)
	btn.focus_mode = Control.FOCUS_NONE
	if attach_juice and not btn.has_meta("juiced"):
		btn.set_meta("juiced", true)
		_attach_btn_juice(btn)


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Critical Tension Red Edge Vignette (behind all HUD controls)
	danger_vignette_mat = ShaderMaterial.new()
	danger_vignette_mat.shader = SHADER_DANGER_VIGNETTE
	danger_vignette_mat.set_shader_parameter("intensity", 0.0)
	danger_vignette_rect = ColorRect.new()
	danger_vignette_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	danger_vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	danger_vignette_rect.material = danger_vignette_mat
	danger_vignette_rect.visible = false
	root.add_child(danger_vignette_rect)

	_build_top_bar_strip(root)
	_build_top_center_counter(root)
	_build_depth_gauge(root)
	_build_line_box(root)
	_build_tension_and_reel(root)
	_build_lure_selector(root)
	_build_control_guide_bar(root)

	_build_action_banner(root)
	_build_catch_reveal(root)
	_build_main_menu(root)
	_build_time_select_panel(root)
	_build_pause_menu(root)
	_build_options_panel(root)
	_build_trophy_modal(root)
	_build_session_results_modal(root)


func _build_top_bar_strip(root: Control) -> void:
	top_bar_strip = Control.new()
	top_bar_strip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar_strip.offset_bottom = 92
	top_bar_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_bar_strip)

	# Compact Spot & Lure tag at top-left
	var tl := VBoxContainer.new()
	tl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl.offset_left = 34
	tl.offset_top = 18
	tl.offset_right = 380
	tl.offset_bottom = 86
	tl.add_theme_constant_override("separation", 0)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar_strip.add_child(tl)

	zone_label = Label.new()
	zone_label.text = "LILY PADS"
	zone_label.label_settings = _make_ls(24, Color("#ffe600"), 5)
	tl.add_child(zone_label)

	active_lure_label = Label.new()
	active_lure_label.text = "LURE: POPPER"
	active_lure_label.label_settings = _make_ls(16, Color("#66faff"), 4, Color.BLACK, Vector2(2, 2))
	tl.add_child(active_lure_label)

	# Compact TROPHY + MENU [ESC] at top-right (safely above TEN bar which starts at y = 104)
	var tr := HBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.offset_left = -380
	tr.offset_top = 18
	tr.offset_right = -28
	tr.offset_bottom = 70
	tr.alignment = BoxContainer.ALIGNMENT_END
	tr.add_theme_constant_override("separation", 12)
	top_bar_strip.add_child(tr)

	btn_trophy = Button.new()
	btn_trophy.text = "TROPHY [0]"
	_style_arcade_btn(btn_trophy, Color("#1565c0"), Color("#1e88e5"), Color("#ffe600"), 18)
	btn_trophy.pressed.connect(open_trophy_modal)
	tr.add_child(btn_trophy)

	btn_menu_esc = Button.new()
	btn_menu_esc.text = "MENU [ESC]"
	_style_arcade_btn(btn_menu_esc, Color("#263238"), Color("#ff6f00"), Color.WHITE, 18)
	btn_menu_esc.pressed.connect(toggle_pause_menu)
	tr.add_child(btn_menu_esc)


## Wide, bold PS1 Arcade Top-Center Counter (solid white, thin black outline, hard crimson drop shadow)
func _build_top_center_counter(root: Control) -> void:
	top_counter_root = Control.new()
	top_counter_root.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_counter_root.offset_left = -280
	top_counter_root.offset_top = 12
	top_counter_root.offset_right = 280
	top_counter_root.offset_bottom = 228
	top_counter_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_counter_root)

	# Slight horizontal widen (1.16x) so numerals look chunky & wide like classic PS1 arcade fonts
	top_counter_scale_wrap = Control.new()
	top_counter_scale_wrap.position = Vector2(120, 0)
	top_counter_scale_wrap.size = Vector2(320, 114)
	top_counter_scale_wrap.pivot_offset = Vector2(160, 57)
	top_counter_scale_wrap.scale = Vector2(1.16, 1.0)
	top_counter_scale_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_counter_root.add_child(top_counter_scale_wrap)

	# Layer 1: Hard solid crimson-red drop shadow shifted right-down (+6, +6)
	var shadow_row := HBoxContainer.new()
	shadow_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	shadow_row.offset_left = 6
	shadow_row.offset_top = 6
	shadow_row.offset_right = 6
	shadow_row.offset_bottom = 6
	shadow_row.alignment = BoxContainer.ALIGNMENT_CENTER
	shadow_row.add_theme_constant_override("separation", 2)
	shadow_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_counter_scale_wrap.add_child(shadow_row)

	top_int_shadow = Label.new()
	top_int_shadow.text = "0"
	top_int_shadow.label_settings = _make_ls(82, Color("#b80b0b"), 6, Color("#3a0202"), Vector2.ZERO, Color.TRANSPARENT)
	shadow_row.add_child(top_int_shadow)

	top_dot_shadow = Label.new()
	top_dot_shadow.text = "."
	top_dot_shadow.size_flags_vertical = Control.SIZE_SHRINK_END
	top_dot_shadow.label_settings = _make_ls(48, Color("#b80b0b"), 5, Color("#3a0202"), Vector2.ZERO, Color.TRANSPARENT)
	shadow_row.add_child(top_dot_shadow)

	top_frac_shadow = Label.new()
	top_frac_shadow.text = "0"
	top_frac_shadow.size_flags_vertical = Control.SIZE_SHRINK_END
	top_frac_shadow.label_settings = _make_ls(54, Color("#b80b0b"), 5, Color("#3a0202"), Vector2.ZERO, Color.TRANSPARENT)
	shadow_row.add_child(top_frac_shadow)

	# Layer 2: Crisp solid white foreground with thin black outline
	var fg_row := HBoxContainer.new()
	fg_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	fg_row.alignment = BoxContainer.ALIGNMENT_CENTER
	fg_row.add_theme_constant_override("separation", 2)
	fg_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_counter_scale_wrap.add_child(fg_row)

	top_int_label = Label.new()
	top_int_label.text = "0"
	top_int_label.label_settings = _make_ls(82, Color.WHITE, 5, Color.BLACK, Vector2.ZERO, Color.TRANSPARENT)
	fg_row.add_child(top_int_label)

	top_dot_label = Label.new()
	top_dot_label.text = "."
	top_dot_label.size_flags_vertical = Control.SIZE_SHRINK_END
	top_dot_label.label_settings = _make_ls(48, Color.WHITE, 4, Color.BLACK, Vector2.ZERO, Color.TRANSPARENT)
	fg_row.add_child(top_dot_label)

	top_frac_label = Label.new()
	top_frac_label.text = "0"
	top_frac_label.size_flags_vertical = Control.SIZE_SHRINK_END
	top_frac_label.label_settings = _make_ls(54, Color.WHITE, 4, Color.BLACK, Vector2.ZERO, Color.TRANSPARENT)
	fg_row.add_child(top_frac_label)

	# Bold FIGHT Action Cue Banner right under Top-Center Timer (REEL IN! vs HOLD OFF! vs LINE SLACK!)
	var status_center := CenterContainer.new()
	status_center.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status_center.offset_top = -102
	status_center.offset_bottom = -4
	status_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_counter_root.add_child(status_center)

	fight_status_panel = PanelContainer.new()
	fight_status_panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#0d3b24"), Color.BLACK, 3, -0.12))
	status_center.add_child(fight_status_panel)

	var cue_vb := VBoxContainer.new()
	cue_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	cue_vb.add_theme_constant_override("separation", 0)
	fight_status_panel.add_child(cue_vb)

	fight_status_label = Label.new()
	fight_status_label.text = ">> REEL IN! <<"
	fight_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fight_status_label.label_settings = _make_ls(32, Color("#2aff88"), 6, Color.BLACK, Vector2(3, 3))
	cue_vb.add_child(fight_status_label)

	fight_status_sub_label = Label.new()
	fight_status_sub_label.text = "HOLD [SPACE] / [LMB]"
	fight_status_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fight_status_sub_label.label_settings = _make_ls(16, Color.WHITE, 4, Color.BLACK, Vector2(2, 2))
	cue_vb.add_child(fight_status_sub_label)


## Slim, Razor-Sharp Left Vertical Depth Gauge (DEP)
func _build_depth_gauge(root: Control) -> void:
	depth_root = Control.new()
	depth_root.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	depth_root.offset_left = 30
	depth_root.offset_top = -340
	depth_root.offset_right = 110
	depth_root.offset_bottom = 350
	depth_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(depth_root)

	# Tight bold DEP header directly above bar
	var dep_lbl := Label.new()
	dep_lbl.text = "DEP"
	dep_lbl.position = Vector2(-6, 0)
	dep_lbl.size = Vector2(72, 40)
	dep_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dep_lbl.label_settings = _make_ls(30, Color("#2fe0ff"), 6, Color.BLACK, Vector2(3, 3))
	depth_root.add_child(dep_lbl)

	depth_widget = RetroHUDWidgets.DepthGaugeWidget.new(_font)
	depth_widget.position = Vector2(0, 42)
	depth_widget.size = Vector2(76, 620)
	depth_root.add_child(depth_widget)


## Compact, Sharp Bottom-Left LINE Box ("LINE   7.9 m") — Guaranteed Visible & Crisp
func _build_line_box(root: Control) -> void:
	line_box_root = PanelContainer.new()
	line_box_root.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	line_box_root.offset_left = 34
	line_box_root.offset_top = -98
	line_box_root.offset_right = 418
	line_box_root.offset_bottom = -24
	line_box_root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Sharp metallic silver outer border (no blur, zero clipping issues)
	var outer_sb := StyleBoxFlat.new()
	outer_sb.bg_color = Color("#cedae2")
	outer_sb.border_color = Color("#0a0f14")
	outer_sb.set_border_width_all(3)
	outer_sb.set_corner_radius_all(6)
	outer_sb.shadow_color = Color(0, 0, 0, 0.72)
	outer_sb.shadow_size = 0
	outer_sb.shadow_offset = Vector2(4, 5)
	outer_sb.content_margin_left = 7
	outer_sb.content_margin_right = 7
	outer_sb.content_margin_top = 7
	outer_sb.content_margin_bottom = 7
	line_box_root.add_theme_stylebox_override("panel", outer_sb)
	root.add_child(line_box_root)

	# Solid dark LCD interior
	var lcd := PanelContainer.new()
	lcd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lcd_sb := StyleBoxFlat.new()
	lcd_sb.bg_color = Color("#080c10")
	lcd_sb.border_color = Color("#2e3942")
	lcd_sb.set_border_width_all(2)
	lcd_sb.set_corner_radius_all(3)
	lcd_sb.content_margin_left = 18
	lcd_sb.content_margin_right = 18
	lcd_sb.content_margin_top = 4
	lcd_sb.content_margin_bottom = 4
	lcd.add_theme_stylebox_override("panel", lcd_sb)
	line_box_root.add_child(lcd)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lcd.add_child(row)

	var lbl_line := Label.new()
	lbl_line.text = "LINE"
	lbl_line.label_settings = _make_ls(28, Color.WHITE, 4, Color.BLACK, Vector2(2, 2))
	row.add_child(lbl_line)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sp)

	# Layered value for crisp black outline + hard dark-red drop shadow
	var val_holder := Control.new()
	val_holder.custom_minimum_size = Vector2(126, 46)
	val_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(val_holder)

	line_value_shadow = Label.new()
	line_value_shadow.text = "0.0"
	line_value_shadow.position = Vector2(3, 3)
	line_value_shadow.size = Vector2(126, 46)
	line_value_shadow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line_value_shadow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line_value_shadow.label_settings = _make_ls(34, Color("#b80b0b"), 4, Color("#3a0202"), Vector2.ZERO, Color.TRANSPARENT)
	val_holder.add_child(line_value_shadow)

	line_value_label = Label.new()
	line_value_label.text = "0.0"
	line_value_label.position = Vector2.ZERO
	line_value_label.size = Vector2(126, 46)
	line_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line_value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line_value_label.label_settings = _make_ls(34, Color.WHITE, 4, Color.BLACK, Vector2.ZERO, Color.TRANSPARENT)
	val_holder.add_child(line_value_label)

	var lbl_m := Label.new()
	lbl_m.text = " m"
	lbl_m.size_flags_vertical = Control.SIZE_SHRINK_END
	lbl_m.label_settings = _make_ls(22, Color.WHITE, 3, Color.BLACK, Vector2(2, 2))
	row.add_child(lbl_m)


## Razor-Sharp Tapered Right Vertical Tension Bar (TEN) + Crisp Compact Vector Reel Icon
func _build_tension_and_reel(root: Control) -> void:
	# Starts safely at y = 104 (well below top-right TROPHY & MENU [ESC] buttons!)
	tension_root = Control.new()
	tension_root.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	tension_root.offset_left = -196
	tension_root.offset_top = 104
	tension_root.offset_right = -24
	tension_root.offset_bottom = -24
	tension_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tension_root)

	tension_shake_wrap = Control.new()
	tension_shake_wrap.anchor_left = 1.0
	tension_shake_wrap.anchor_right = 1.0
	tension_shake_wrap.anchor_top = 0.0
	tension_shake_wrap.anchor_bottom = 1.0
	tension_shake_wrap.offset_left = -74
	tension_shake_wrap.offset_right = 0
	tension_shake_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tension_root.add_child(tension_shake_wrap)
	_tension_base_pos = tension_shake_wrap.position

	tension_widget = RetroHUDWidgets.TensionGaugeWidget.new()
	tension_widget.set_anchors_preset(Control.PRESET_FULL_RECT)
	tension_shake_wrap.add_child(tension_widget)

	# Bold yellow TEN header cleanly nested at top cap of bar
	tension_header_label = Label.new()
	tension_header_label.text = "TEN"
	tension_header_label.position = Vector2(0, 8)
	tension_header_label.size = Vector2(74, 34)
	tension_header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tension_header_label.label_settings = _make_ls(22, Color("#ffd000"), 5, Color.BLACK, Vector2(2, 2))
	tension_shake_wrap.add_child(tension_header_label)

	# Crisp compact vector Reel Icon tucked beside the narrow lower stem of TEN
	reel_widget = RetroHUDWidgets.ReelIconWidget.new()
	reel_widget.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	reel_widget.offset_left = 10
	reel_widget.offset_top = -98
	reel_widget.offset_right = 92
	reel_widget.offset_bottom = -4
	tension_root.add_child(reel_widget)


func _build_lure_selector(root: Control) -> void:
	lure_box = HBoxContainer.new()
	lure_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	lure_box.offset_left = 34
	lure_box.offset_top = -82
	lure_box.offset_right = 520
	lure_box.offset_bottom = -24
	lure_box.add_theme_constant_override("separation", 14)
	root.add_child(lure_box)

	btn_popper = Button.new()
	btn_popper.text = "[1] POPPER"
	_style_arcade_btn(btn_popper, Color("#ff6f00"), Color("#ffa000"), Color.WHITE, 20)
	btn_popper.pressed.connect(func(): lure_selected.emit("popper"))
	lure_box.add_child(btn_popper)

	btn_crankbait = Button.new()
	btn_crankbait.text = "[2] CRANKBAIT"
	_style_arcade_btn(btn_crankbait, Color("#1565c0"), Color("#1e88e5"), Color.WHITE, 20)
	btn_crankbait.pressed.connect(func(): lure_selected.emit("crankbait"))
	lure_box.add_child(btn_crankbait)


func _build_control_guide_bar(root: Control) -> void:
	# Clean bottom-center control strip positioned safely between LINE box (left) and Reel/TEN (right)
	control_guide_root = CenterContainer.new()
	control_guide_root.anchor_left = 0.25
	control_guide_root.anchor_right = 0.80
	control_guide_root.anchor_top = 1.0
	control_guide_root.anchor_bottom = 1.0
	control_guide_root.offset_top = -78
	control_guide_root.offset_bottom = -20
	control_guide_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(control_guide_root)

	var strip_panel := PanelContainer.new()
	strip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip_panel.add_theme_stylebox_override("panel", _make_arcade_box(Color(0.04, 0.09, 0.15, 0.82), Color.BLACK, 3, -0.08))
	control_guide_root.add_child(strip_panel)

	control_guide_hbox = HBoxContainer.new()
	control_guide_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	control_guide_hbox.add_theme_constant_override("separation", 22)
	control_guide_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip_panel.add_child(control_guide_hbox)


func _rebuild_control_guide(state_name: String) -> void:
	if control_guide_hbox == null:
		return
	for child in control_guide_hbox.get_children():
		child.queue_free()
	_active_keycaps.clear()

	# Match exact real input bindings from Main.gd
	var items: Array[Dictionary] = []
	match state_name:
		"IDLE_AIM":
			items = [
				{"key": "A / D", "action": "AIM", "bind": "aim"},
				{"key": "1 / 2", "action": "LURE", "bind": "lure"},
				{"key": "HOLD SPACE / LMB", "action": "CAST", "bind": "primary"},
			]
		"CASTING":
			items = [
				{"key": "HOLD SPACE / LMB", "action": "POWER", "bind": "primary"},
				{"key": "RELEASE", "action": "LAUNCH CAST!", "bind": ""},
			]
		"RETRIEVE":
			items = [
				{"key": "TAP SPACE / LMB", "action": "TWITCH", "bind": "primary"},
				{"key": "HOLD SPACE / LMB", "action": "REEL UP", "bind": "primary"},
				{"key": "RELEASE", "action": "SINK LURE", "bind": ""},
			]
		"STRIKE_WINDOW":
			items = [
				{"key": "PRESS SPACE / LMB", "action": "HOOKSET!!", "bind": "primary", "highlight": true},
			]
		"FIGHT":
			items = [
				{"key": "HOLD SPACE / LMB", "action": "REEL IN", "bind": "primary"},
				{"key": "RELEASE", "action": "EASE TENSION", "bind": ""},
			]
		_:
			return

	for item in items:
		var entry := HBoxContainer.new()
		entry.alignment = BoxContainer.ALIGNMENT_CENTER
		entry.add_theme_constant_override("separation", 8)
		entry.mouse_filter = Control.MOUSE_FILTER_IGNORE
		control_guide_hbox.add_child(entry)

		var cap := PanelContainer.new()
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var is_hl := bool(item.get("highlight", false))
		var base_bg := Color("#ff6f00") if is_hl else Color("#1c2b3a")
		var base_border := Color("#ffe600") if is_hl else Color("#cfdbe3")
		cap.add_theme_stylebox_override("panel", _make_arcade_box(base_bg, base_border, 2, -0.10))
		entry.add_child(cap)

		var key_lbl := Label.new()
		key_lbl.text = String(item["key"])
		key_lbl.label_settings = _make_ls(16, Color("#ffe600") if not is_hl else Color.WHITE, 3, Color.BLACK, Vector2(1, 1))
		cap.add_child(key_lbl)

		var act_lbl := Label.new()
		act_lbl.text = String(item["action"])
		act_lbl.label_settings = _make_ls(17, Color.WHITE, 4, Color.BLACK, Vector2(2, 2))
		entry.add_child(act_lbl)

		_active_keycaps.append({
			"panel": cap,
			"bind": String(item["bind"]),
			"base_bg": base_bg,
			"base_border": base_border,
			"lit": false,
		})


func _is_bind_pressed(bind_name: String) -> bool:
	match bind_name:
		"primary":
			return Input.is_key_pressed(KEY_SPACE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		"aim":
			return Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_RIGHT)
		"lure":
			return Input.is_key_pressed(KEY_1) or Input.is_key_pressed(KEY_2)
	return false


func _build_action_banner(root: Control) -> void:
	banner_anchor = Control.new()
	banner_anchor.anchor_left = 0.2
	banner_anchor.anchor_right = 0.8
	banner_anchor.anchor_top = 0.16
	banner_anchor.anchor_bottom = 0.32
	banner_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_anchor.visible = false
	root.add_child(banner_anchor)

	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 6)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_anchor.add_child(vb)

	banner_label = Label.new()
	banner_label.text = "HIT!!"
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.label_settings = _make_ls(78, Color("#ffe600"), 9, Color.BLACK, Vector2(6, 6))
	vb.add_child(banner_label)

	banner_sub_label = Label.new()
	banner_sub_label.text = "PRESS SPACE / CLICK!"
	banner_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_sub_label.label_settings = _make_ls(26, Color.WHITE, 6, Color.BLACK, Vector2(3, 3))
	vb.add_child(banner_sub_label)

	strike_bar_bg = Panel.new()
	strike_bar_bg.custom_minimum_size = Vector2(360, 18)
	strike_bar_bg.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	strike_bar_bg.add_theme_stylebox_override("panel", _make_arcade_box(Color(0.08, 0.08, 0.08, 0.9), Color.BLACK, 3, -0.14))
	vb.add_child(strike_bar_bg)

	strike_bar_fill = ColorRect.new()
	strike_bar_fill.color = Color("#ff3b30")
	strike_bar_fill.position = Vector2(3, 3)
	strike_bar_fill.size = Vector2(354, 12)
	strike_bar_bg.add_child(strike_bar_fill)


func _build_catch_reveal(root: Control) -> void:
	catch_panel = PanelContainer.new()
	catch_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	catch_panel.offset_left = -560
	catch_panel.offset_top = -250
	catch_panel.offset_right = -42
	catch_panel.offset_bottom = 250
	catch_panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#0d3b66"), Color.BLACK, 4, -0.04))
	catch_panel.visible = false
	root.add_child(catch_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	catch_panel.add_child(vb)

	var header_strip := PanelContainer.new()
	header_strip.add_theme_stylebox_override("panel", _make_arcade_box(Color("#ff6f00"), Color.BLACK, 3, -0.10))
	vb.add_child(header_strip)

	var header_lbl := Label.new()
	header_lbl.text = "BASS LANDED!!"
	header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header_lbl.label_settings = _make_ls(30, Color("#ffe600"), 6, Color.BLACK, Vector2(3, 3))
	header_strip.add_child(header_lbl)

	catch_species_label = Label.new()
	catch_species_label.text = "LARGEMOUTH BASS"
	catch_species_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	catch_species_label.label_settings = _make_ls(36, Color.WHITE, 7, Color.BLACK, Vector2(4, 4))
	vb.add_child(catch_species_label)

	catch_zone_label = Label.new()
	catch_zone_label.text = "SPOT: LILY PADS"
	catch_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	catch_zone_label.label_settings = _make_ls(20, Color("#5ce1ff"), 4, Color.BLACK, Vector2(2, 2))
	vb.add_child(catch_zone_label)

	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 14)
	vb.add_child(stats_row)

	var wt_box := PanelContainer.new()
	wt_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wt_box.add_theme_stylebox_override("panel", _make_arcade_box(Color("#07223d"), Color.BLACK, 3, -0.06))
	stats_row.add_child(wt_box)

	catch_weight_label = Label.new()
	catch_weight_label.text = "3.42 kg"
	catch_weight_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	catch_weight_label.label_settings = _make_ls(30, Color("#ffe600"), 5, Color.BLACK, Vector2(2, 2))
	wt_box.add_child(catch_weight_label)

	var len_box := PanelContainer.new()
	len_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	len_box.add_theme_stylebox_override("panel", _make_arcade_box(Color("#07223d"), Color.BLACK, 3, -0.06))
	stats_row.add_child(len_box)

	catch_length_label = Label.new()
	catch_length_label.text = "54 cm"
	catch_length_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	catch_length_label.label_settings = _make_ls(30, Color("#5ce1ff"), 5, Color.BLACK, Vector2(2, 2))
	len_box.add_child(catch_length_label)

	catch_best_label = Label.new()
	catch_best_label.text = "BEST: 3.42 kg"
	catch_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	catch_best_label.label_settings = _make_ls(20, Color("#ffecb3"), 4, Color.BLACK, Vector2(2, 2))
	vb.add_child(catch_best_label)

	catch_record_stamp = PanelContainer.new()
	catch_record_stamp.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	catch_record_stamp.rotation_degrees = -6.0
	catch_record_stamp.add_theme_stylebox_override("panel", _make_arcade_box(Color("#d50000"), Color("#ffe600"), 3, -0.14))
	catch_record_stamp.visible = false
	vb.add_child(catch_record_stamp)

	var rec_lbl := Label.new()
	rec_lbl.text = "★ NEW RECORD!! ★"
	rec_lbl.label_settings = _make_ls(24, Color("#ffe600"), 5, Color.BLACK, Vector2(2, 2))
	catch_record_stamp.add_child(rec_lbl)

	var btn_next := Button.new()
	btn_next.text = "NEXT CAST >>"
	btn_next.custom_minimum_size = Vector2(0, 62)
	_style_arcade_btn(btn_next, Color("#ff9100"), Color("#ffc400"), Color.WHITE, 26)
	btn_next.pressed.connect(func(): keep_catch_pressed.emit())
	vb.add_child(btn_next)


func _build_main_menu(root: Control) -> void:
	title_overlay = Control.new()
	title_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(title_overlay)

	var logo_box := VBoxContainer.new()
	logo_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	logo_box.offset_left = 72
	logo_box.offset_top = 64
	logo_box.offset_right = 920
	logo_box.offset_bottom = 320
	logo_box.add_theme_constant_override("separation", 4)
	logo_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_overlay.add_child(logo_box)

	var sub := Label.new()
	sub.text = "3D ARCADE BASS FISHING"
	sub.label_settings = _make_ls(28, Color("#5ce1ff"), 6, Color.BLACK, Vector2(4, 4))
	logo_box.add_child(sub)

	var main_title := Label.new()
	main_title.text = "LAKE STRIKE!!"
	main_title.label_settings = _make_ls(96, Color("#ffe600"), 10, Color.BLACK, Vector2(8, 8))
	logo_box.add_child(main_title)

	var menu_stack := VBoxContainer.new()
	menu_stack.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	menu_stack.offset_left = 80
	menu_stack.offset_top = -40
	menu_stack.offset_right = 490
	menu_stack.offset_bottom = 340
	menu_stack.add_theme_constant_override("separation", 18)
	title_overlay.add_child(menu_stack)

	btn_start = Button.new()
	btn_start.text = "START FISHING!"
	btn_start.custom_minimum_size = Vector2(390, 74)
	_style_arcade_btn(btn_start, Color("#ff6f00"), Color("#ffc400"), Color.WHITE, 30)
	btn_start.pressed.connect(open_time_select)
	menu_stack.add_child(btn_start)

	var btn_mm_trophy := Button.new()
	btn_mm_trophy.text = "TROPHY LOG"
	btn_mm_trophy.custom_minimum_size = Vector2(350, 62)
	_style_arcade_btn(btn_mm_trophy, Color("#1565c0"), Color("#1e88e5"), Color("#ffe600"), 24)
	btn_mm_trophy.pressed.connect(open_trophy_modal)
	menu_stack.add_child(btn_mm_trophy)

	var btn_mm_options := Button.new()
	btn_mm_options.text = "OPTIONS"
	btn_mm_options.custom_minimum_size = Vector2(350, 62)
	_style_arcade_btn(btn_mm_options, Color("#1565c0"), Color("#1e88e5"), Color.WHITE, 24)
	btn_mm_options.pressed.connect(func(): _open_options("MAIN_MENU"))
	menu_stack.add_child(btn_mm_options)

	var btn_mm_quit := Button.new()
	btn_mm_quit.text = "QUIT"
	btn_mm_quit.custom_minimum_size = Vector2(350, 62)
	_style_arcade_btn(btn_mm_quit, Color("#b71c1c"), Color("#e53935"), Color.WHITE, 24)
	btn_mm_quit.pressed.connect(func(): quit_game_pressed.emit())
	menu_stack.add_child(btn_mm_quit)

	var hint := Label.new()
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -46
	hint.offset_bottom = -14
	hint.text = "A/D OR MOUSE: AIM   |   SPACE / CLICK: CAST & REEL   |   1 / 2: LURE   |   ESC: PAUSE   |   F11: FULLSCREEN"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.label_settings = _make_ls(18, Color.WHITE, 5, Color.BLACK, Vector2(2, 2))
	title_overlay.add_child(hint)


func _build_time_select_panel(root: Control) -> void:
	time_select_backdrop = ColorRect.new()
	time_select_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	time_select_backdrop.color = Color(0.0, 0.03, 0.07, 0.72)
	time_select_backdrop.visible = false
	root.add_child(time_select_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	time_select_backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#0d3b66"), Color.BLACK, 4, -0.04))
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	panel.add_child(vb)

	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", _make_arcade_box(Color("#ff6f00"), Color.BLACK, 3, -0.10))
	vb.add_child(header)

	var title := Label.new()
	title.text = "SELECT SESSION TIME"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.label_settings = _make_ls(34, Color("#ffe600"), 6, Color.BLACK, Vector2(3, 3))
	header.add_child(title)

	var sub := Label.new()
	sub.text = "CATCH AS MANY BASS AS YOU CAN BEFORE TIME RUNS OUT!"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.label_settings = _make_ls(16, Color("#5ce1ff"), 4, Color.BLACK, Vector2(2, 2))
	vb.add_child(sub)

	var btn_1m := Button.new()
	btn_1m.text = "1 MIN   —   ARCADE SPRINT"
	btn_1m.custom_minimum_size = Vector2(0, 72)
	_style_arcade_btn(btn_1m, Color("#1ec95b"), Color("#34e874"), Color.WHITE, 26)
	btn_1m.pressed.connect(func():
		time_select_backdrop.visible = false
		duration_selected.emit(60.0)
	)
	vb.add_child(btn_1m)

	var btn_2m := Button.new()
	btn_2m.text = "2 MIN   —   TOURNAMENT"
	btn_2m.custom_minimum_size = Vector2(0, 72)
	_style_arcade_btn(btn_2m, Color("#1565c0"), Color("#1e88e5"), Color("#ffe600"), 26)
	btn_2m.pressed.connect(func():
		time_select_backdrop.visible = false
		duration_selected.emit(120.0)
	)
	vb.add_child(btn_2m)

	var btn_back := Button.new()
	btn_back.text = "<< BACK"
	btn_back.custom_minimum_size = Vector2(0, 56)
	_style_arcade_btn(btn_back, Color("#37474f"), Color("#546e7a"), Color.WHITE, 22)
	btn_back.pressed.connect(close_time_select)
	vb.add_child(btn_back)


func _build_session_results_modal(root: Control) -> void:
	results_backdrop = ColorRect.new()
	results_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	results_backdrop.color = Color(0.0, 0.03, 0.08, 0.80)
	results_backdrop.visible = false
	root.add_child(results_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	results_backdrop.add_child(center)

	# Side-by-side Arcade Results Layout: Left = Live 3D Catch Showcase, Right = Stats & Catch List
	var main_hbox := HBoxContainer.new()
	main_hbox.add_theme_constant_override("separation", 24)
	main_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(main_hbox)

	# --- LEFT: 3D FISH SHOWCASE SUBVIEWPORT ---
	results_showcase_panel = PanelContainer.new()
	results_showcase_panel.custom_minimum_size = Vector2(720, 680)
	results_showcase_panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#07223d"), Color("#ffe600"), 4, -0.01))
	main_hbox.add_child(results_showcase_panel)

	var sc_vb := VBoxContainer.new()
	sc_vb.add_theme_constant_override("separation", 8)
	results_showcase_panel.add_child(sc_vb)

	var sc_title := Label.new()
	sc_title.text = "YOUR CATCH SHOWCASE"
	sc_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sc_title.label_settings = _make_ls(26, Color("#5ce1ff"), 5, Color.BLACK, Vector2(3, 3))
	sc_vb.add_child(sc_title)

	var vp_container := SubViewportContainer.new()
	vp_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vp_container.stretch = true
	sc_vb.add_child(vp_container)

	var sub_vp := SubViewport.new()
	sub_vp.own_world_3d = true
	sub_vp.transparent_bg = true
	sub_vp.msaa_3d = Viewport.MSAA_2X
	sub_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	vp_container.add_child(sub_vp)

	# Dedicated bright arcade showcase studio lighting
	var sc_env := WorldEnvironment.new()
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.94, 1.0)
	env.ambient_light_energy = 0.85
	sc_env.environment = env
	sub_vp.add_child(sc_env)

	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-28, 32, 0)
	key_light.light_color = Color(1.0, 0.95, 0.85)
	key_light.light_energy = 2.0
	sub_vp.add_child(key_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(18, -145, 0)
	rim_light.light_color = Color(0.45, 0.85, 1.0)
	rim_light.light_energy = 1.1
	sub_vp.add_child(rim_light)

	results_viewport_cam = Camera3D.new()
	results_viewport_cam.fov = 42.0
	results_viewport_cam.position = Vector3(0.0, 0.2, 3.2)
	sub_vp.add_child(results_viewport_cam)

	results_fish_root = Node3D.new()
	results_fish_root.name = "ShowcaseFishRoot"
	sub_vp.add_child(results_fish_root)

	# --- RIGHT: STATS & CATCH LIST PANEL ---
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(780, 680)
	panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#0d3b66"), Color.BLACK, 4, -0.02))
	main_hbox.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	panel.add_child(vb)

	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", _make_arcade_box(Color("#ff6f00"), Color.BLACK, 3, -0.08))
	vb.add_child(header)

	var h_vb := VBoxContainer.new()
	h_vb.add_theme_constant_override("separation", 2)
	header.add_child(h_vb)

	var title := Label.new()
	title.text = "SESSION RESULTS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.label_settings = _make_ls(40, Color("#ffe600"), 7, Color.BLACK, Vector2(4, 4))
	h_vb.add_child(title)

	results_mode_label = Label.new()
	results_mode_label.text = "1 MIN MODE"
	results_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	results_mode_label.label_settings = _make_ls(18, Color.WHITE, 4, Color.BLACK, Vector2(2, 2))
	h_vb.add_child(results_mode_label)

	# Summary Row: TOTAL FISH | TOTAL WEIGHT | BIGGEST BASS
	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 12)
	vb.add_child(summary_row)

	var b1 := PanelContainer.new()
	b1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b1.add_theme_stylebox_override("panel", _make_arcade_box(Color("#07223d"), Color.BLACK, 3, -0.05))
	summary_row.add_child(b1)
	results_total_fish_label = Label.new()
	results_total_fish_label.text = "TOTAL FISH\n0"
	results_total_fish_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	results_total_fish_label.label_settings = _make_ls(26, Color("#ffe600"), 5, Color.BLACK, Vector2(2, 2))
	b1.add_child(results_total_fish_label)

	var b2 := PanelContainer.new()
	b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b2.add_theme_stylebox_override("panel", _make_arcade_box(Color("#07223d"), Color.BLACK, 3, -0.05))
	summary_row.add_child(b2)
	results_total_weight_label = Label.new()
	results_total_weight_label.text = "TOTAL WEIGHT\n0.00 kg"
	results_total_weight_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	results_total_weight_label.label_settings = _make_ls(26, Color("#5ce1ff"), 5, Color.BLACK, Vector2(2, 2))
	b2.add_child(results_total_weight_label)

	var b3 := PanelContainer.new()
	b3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b3.add_theme_stylebox_override("panel", _make_arcade_box(Color("#07223d"), Color.BLACK, 3, -0.05))
	summary_row.add_child(b3)
	results_biggest_label = Label.new()
	results_biggest_label.text = "BIGGEST BASS\n---"
	results_biggest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	results_biggest_label.label_settings = _make_ls(22, Color("#ffab40"), 5, Color.BLACK, Vector2(2, 2))
	b3.add_child(results_biggest_label)

	# Scrollable Session Catch List
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 260)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	results_list_box = VBoxContainer.new()
	results_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	results_list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(results_list_box)

	# Bottom Action Buttons: PLAY AGAIN | CHANGE TIME | MAIN MENU
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vb.add_child(btn_row)

	var btn_again := Button.new()
	btn_again.text = "PLAY AGAIN"
	btn_again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_again.custom_minimum_size = Vector2(0, 62)
	_style_arcade_btn(btn_again, Color("#1ec95b"), Color("#34e874"), Color.WHITE, 24)
	btn_again.pressed.connect(func():
		_clear_results_showcase()
		results_backdrop.visible = false
		play_again_pressed.emit()
	)
	btn_row.add_child(btn_again)

	var btn_change := Button.new()
	btn_change.text = "CHANGE TIME"
	btn_change.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_change.custom_minimum_size = Vector2(0, 62)
	_style_arcade_btn(btn_change, Color("#1565c0"), Color("#1e88e5"), Color("#ffe600"), 22)
	btn_change.pressed.connect(func():
		results_backdrop.visible = false
		change_time_pressed.emit()
	)
	btn_row.add_child(btn_change)

	var btn_mm := Button.new()
	btn_mm.text = "MAIN MENU"
	btn_mm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_mm.custom_minimum_size = Vector2(0, 62)
	_style_arcade_btn(btn_mm, Color("#ef6c00"), Color("#ff9800"), Color.WHITE, 22)
	btn_mm.pressed.connect(func():
		_clear_results_showcase()
		results_backdrop.visible = false
		return_to_main_menu_pressed.emit()
	)
	btn_row.add_child(btn_mm)


func _clear_results_showcase() -> void:
	_showcase_fishes.clear()
	if results_fish_root == null:
		return
	for child in results_fish_root.get_children():
		child.queue_free()


func _populate_results_showcase(catches: Array[Dictionary]) -> void:
	_clear_results_showcase()
	if results_showcase_panel == null:
		return

	var count := catches.size()
	results_showcase_panel.visible = (count > 0)
	if count == 0:
		return

	# Auto-centered grid layout & dynamic camera zoom based on catch count
	var cols := 1 if count == 1 else (count if count <= 3 else mini(4, ceili(sqrt(float(count)))))
	var rows := ceili(float(count) / float(cols))
	var spacing_x := 1.45
	var spacing_y := 1.05

	var cam_z := 2.25 if count == 1 else maxf(3.0, float(cols) * 1.25 + float(rows) * 0.65)
	results_viewport_cam.position = Vector3(0.0, 0.05, cam_z)
	results_viewport_cam.look_at(Vector3.ZERO, Vector3.UP)

	for i in range(count):
		var c := catches[i]
		var col_idx := i % cols
		var row_idx := i / cols
		var items_in_row := mini(cols, count - row_idx * cols)

		var x := (float(col_idx) - (float(items_in_row) - 1.0) * 0.5) * spacing_x
		var y := ((float(rows) - 1.0) * 0.5 - float(row_idx)) * spacing_y

		var sp_col := Color(String(c.get("species_color", "#3a6b35")))
		var is_trophy := bool(c.get("is_trophy", false))
		var sf := clampf(float(c.get("scale_factor", 1.0)), 0.72, 1.45)

		var holder := Node3D.new()
		holder.position = Vector3(x, y, 0.0)
		results_fish_root.add_child(holder)

		var fish_mesh := AssetLoader.load_bass(sp_col, is_trophy)
		if bool(fish_mesh.get_meta("is_glb", false)):
			var tint := Color("#fff0b5") if is_trophy else Color.WHITE.lerp(sp_col.lightened(0.25), 0.24)
			AssetLoader.apply_ps1_nearest_filter(fish_mesh, tint)
		fish_mesh.scale = Vector3.ONE * sf
		holder.add_child(fish_mesh)

		_showcase_fishes.append({
			"node": holder,
			"base_y": y,
			"phase": float(i) * 1.15,
		})


func open_time_select() -> void:
	title_overlay.visible = false
	results_backdrop.visible = false
	time_select_backdrop.visible = true


func close_time_select() -> void:
	time_select_backdrop.visible = false
	if _current_state == "TITLE":
		title_overlay.visible = true
	elif _current_state == "TIME_UP":
		results_backdrop.visible = true


func show_session_results(duration_sec: float, catches: Array[Dictionary]) -> void:
	results_mode_label.text = "1 MIN MODE" if duration_sec <= 75.0 else "2 MIN MODE"
	var total_fish := catches.size()
	var total_wt := 0.0
	var biggest_wt := 0.0
	var biggest_name := "---"

	for c in catches:
		var w := float(c["weight_kg"])
		total_wt += w
		if w > biggest_wt:
			biggest_wt = w
			biggest_name = "%s (%.2f kg)" % [String(c["species_name"]).to_upper(), w]

	results_total_fish_label.text = "TOTAL FISH\n%d" % total_fish
	results_total_weight_label.text = "TOTAL WEIGHT\n%.2f kg" % total_wt
	results_biggest_label.text = "BIGGEST BASS\n%s" % biggest_name

	for child in results_list_box.get_children():
		child.queue_free()

	if catches.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "NO FISH CAUGHT! TRY AGAIN!"
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.custom_minimum_size = Vector2(0, 120)
		empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty_lbl.label_settings = _make_ls(30, Color("#ff6f00"), 6, Color.BLACK, Vector2(3, 3))
		results_list_box.add_child(empty_lbl)
	else:
		for i in range(catches.size()):
			var c := catches[i]
			var row := PanelContainer.new()
			row.add_theme_stylebox_override("panel", _make_arcade_box(Color("#07223d"), Color.BLACK, 2, -0.03))
			results_list_box.add_child(row)

			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 12)
			row.add_child(hb)

			var left := Label.new()
			left.text = "#%d  %s" % [i + 1, String(c["species_name"]).to_upper()]
			left.label_settings = _make_ls(22, Color.WHITE, 4, Color.BLACK, Vector2(2, 2))
			hb.add_child(left)

			if bool(c["is_new_record"]):
				var badge := Label.new()
				badge.text = "[NEW!]"
				badge.label_settings = _make_ls(18, Color("#ffe600"), 4, Color("#b71c1c"), Vector2(2, 2))
				hb.add_child(badge)

			var sp := Control.new()
			sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb.add_child(sp)

			var right := Label.new()
			right.text = "%.2f kg  •  %d cm" % [float(c["weight_kg"]), int(c["length_cm"])]
			right.label_settings = _make_ls(22, Color("#ffe600"), 4, Color.BLACK, Vector2(2, 2))
			hb.add_child(right)

	_populate_results_showcase(catches)
	results_backdrop.visible = true


func update_timer(seconds_left: float) -> void:
	var clamped := maxf(0.0, seconds_left)
	_set_top_counter_value(clamped)
	_timer_warning_active = (clamped > 0.0 and clamped <= 10.0)
	if not _timer_warning_active:
		top_int_label.label_settings.font_color = Color.WHITE
		top_dot_label.label_settings.font_color = Color.WHITE
		top_frac_label.label_settings.font_color = Color.WHITE
		top_counter_scale_wrap.scale = Vector2(1.16, 1.0)


func show_times_up_banner() -> void:
	_pop_banner("TIME'S UP!!", "SESSION COMPLETE!", Color("#ff3b30"), false, 1.15)


func _build_pause_menu(root: Control) -> void:
	pause_backdrop = ColorRect.new()
	pause_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_backdrop.color = Color(0.0, 0.03, 0.07, 0.65)
	pause_backdrop.visible = false
	root.add_child(pause_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#0d3b66"), Color.BLACK, 4, -0.04))
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)

	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", _make_arcade_box(Color("#ff6f00"), Color.BLACK, 3, -0.10))
	vb.add_child(header)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.label_settings = _make_ls(42, Color("#ffe600"), 7, Color.BLACK, Vector2(4, 4))
	header.add_child(title)

	var btn_resume := Button.new()
	btn_resume.text = "RESUME"
	btn_resume.custom_minimum_size = Vector2(0, 64)
	_style_arcade_btn(btn_resume, Color("#1ec95b"), Color("#34e874"), Color.WHITE, 26)
	btn_resume.pressed.connect(close_pause_menu)
	vb.add_child(btn_resume)

	var btn_opt := Button.new()
	btn_opt.text = "OPTIONS"
	btn_opt.custom_minimum_size = Vector2(0, 58)
	_style_arcade_btn(btn_opt, Color("#1565c0"), Color("#1e88e5"), Color.WHITE, 24)
	btn_opt.pressed.connect(func(): _open_options("PAUSE_MENU"))
	vb.add_child(btn_opt)

	var btn_main := Button.new()
	btn_main.text = "MAIN MENU"
	btn_main.custom_minimum_size = Vector2(0, 58)
	_style_arcade_btn(btn_main, Color("#ef6c00"), Color("#ff9800"), Color.WHITE, 24)
	btn_main.pressed.connect(func():
		close_pause_menu()
		return_to_main_menu_pressed.emit()
	)
	vb.add_child(btn_main)

	var btn_quit := Button.new()
	btn_quit.text = "QUIT"
	btn_quit.custom_minimum_size = Vector2(0, 58)
	_style_arcade_btn(btn_quit, Color("#b71c1c"), Color("#e53935"), Color.WHITE, 24)
	btn_quit.pressed.connect(func(): quit_game_pressed.emit())
	vb.add_child(btn_quit)


func _build_options_panel(root: Control) -> void:
	options_backdrop = ColorRect.new()
	options_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	options_backdrop.color = Color(0.0, 0.03, 0.07, 0.72)
	options_backdrop.visible = false
	root.add_child(options_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	options_backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(680, 0)
	panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#0d3b66"), Color.BLACK, 4, -0.03))
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	panel.add_child(vb)

	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", _make_arcade_box(Color("#1565c0"), Color.BLACK, 3, -0.10))
	vb.add_child(header)

	var title := Label.new()
	title.text = "OPTIONS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.label_settings = _make_ls(40, Color("#ffe600"), 7, Color.BLACK, Vector2(4, 4))
	header.add_child(title)

	var sfx_row := HBoxContainer.new()
	sfx_row.add_theme_constant_override("separation", 14)
	vb.add_child(sfx_row)

	var sfx_lbl := Label.new()
	sfx_lbl.text = "SFX"
	sfx_lbl.custom_minimum_size = Vector2(180, 0)
	sfx_lbl.label_settings = _make_ls(24, Color.WHITE, 5, Color.BLACK, Vector2(2, 2))
	sfx_row.add_child(sfx_lbl)

	btn_opt_sfx = Button.new()
	btn_opt_sfx.text = "ON"
	btn_opt_sfx.custom_minimum_size = Vector2(96, 50)
	_style_arcade_btn(btn_opt_sfx, Color("#1ec95b"), Color("#34e874"), Color.WHITE, 20)
	btn_opt_sfx.pressed.connect(func():
		settings_storage.sfx_enabled = not settings_storage.sfx_enabled
		_commit_settings()
	)
	sfx_row.add_child(btn_opt_sfx)

	slider_opt_sfx = HSlider.new()
	slider_opt_sfx.min_value = 0.0
	slider_opt_sfx.max_value = 100.0
	slider_opt_sfx.step = 5.0
	slider_opt_sfx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_opt_sfx.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider_opt_sfx.value_changed.connect(func(v: float):
		settings_storage.sfx_volume = v / 100.0
		_commit_settings()
	)
	sfx_row.add_child(slider_opt_sfx)

	lbl_opt_sfx_pct = Label.new()
	lbl_opt_sfx_pct.text = "100%"
	lbl_opt_sfx_pct.custom_minimum_size = Vector2(78, 0)
	lbl_opt_sfx_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl_opt_sfx_pct.label_settings = _make_ls(22, Color("#ffe600"), 4, Color.BLACK, Vector2(2, 2))
	sfx_row.add_child(lbl_opt_sfx_pct)

	# --- MUSIC (BGM) ROW ---
	var music_row := HBoxContainer.new()
	music_row.add_theme_constant_override("separation", 14)
	vb.add_child(music_row)

	var music_lbl := Label.new()
	music_lbl.text = "MUSIC"
	music_lbl.custom_minimum_size = Vector2(180, 0)
	music_lbl.label_settings = _make_ls(24, Color.WHITE, 5, Color.BLACK, Vector2(2, 2))
	music_row.add_child(music_lbl)

	btn_opt_music = Button.new()
	btn_opt_music.text = "ON"
	btn_opt_music.custom_minimum_size = Vector2(96, 50)
	_style_arcade_btn(btn_opt_music, Color("#1ec95b"), Color("#34e874"), Color.WHITE, 20)
	btn_opt_music.pressed.connect(func():
		settings_storage.music_enabled = not settings_storage.music_enabled
		_commit_settings()
	)
	music_row.add_child(btn_opt_music)

	slider_opt_music = HSlider.new()
	slider_opt_music.min_value = 0.0
	slider_opt_music.max_value = 100.0
	slider_opt_music.step = 5.0
	slider_opt_music.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_opt_music.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider_opt_music.value_changed.connect(func(v: float):
		settings_storage.music_volume = v / 100.0
		_commit_settings()
	)
	music_row.add_child(slider_opt_music)

	lbl_opt_music_pct = Label.new()
	lbl_opt_music_pct.text = "100%"
	lbl_opt_music_pct.custom_minimum_size = Vector2(78, 0)
	lbl_opt_music_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl_opt_music_pct.label_settings = _make_ls(22, Color("#ffe600"), 4, Color.BLACK, Vector2(2, 2))
	music_row.add_child(lbl_opt_music_pct)

	# --- AMBIENCE ROW ---
	var amb_row := HBoxContainer.new()
	amb_row.add_theme_constant_override("separation", 14)
	vb.add_child(amb_row)

	var amb_lbl := Label.new()
	amb_lbl.text = "AMBIENCE"
	amb_lbl.custom_minimum_size = Vector2(180, 0)
	amb_lbl.label_settings = _make_ls(24, Color.WHITE, 5, Color.BLACK, Vector2(2, 2))
	amb_row.add_child(amb_lbl)

	btn_opt_amb = Button.new()
	btn_opt_amb.text = "ON"
	btn_opt_amb.custom_minimum_size = Vector2(96, 50)
	_style_arcade_btn(btn_opt_amb, Color("#1ec95b"), Color("#34e874"), Color.WHITE, 20)
	btn_opt_amb.pressed.connect(func():
		settings_storage.ambience_enabled = not settings_storage.ambience_enabled
		_commit_settings()
	)
	amb_row.add_child(btn_opt_amb)

	slider_opt_amb = HSlider.new()
	slider_opt_amb.min_value = 0.0
	slider_opt_amb.max_value = 100.0
	slider_opt_amb.step = 5.0
	slider_opt_amb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_opt_amb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider_opt_amb.value_changed.connect(func(v: float):
		settings_storage.ambience_volume = v / 100.0
		_commit_settings()
	)
	amb_row.add_child(slider_opt_amb)

	lbl_opt_amb_pct = Label.new()
	lbl_opt_amb_pct.text = "100%"
	lbl_opt_amb_pct.custom_minimum_size = Vector2(78, 0)
	lbl_opt_amb_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl_opt_amb_pct.label_settings = _make_ls(22, Color("#ffe600"), 4, Color.BLACK, Vector2(2, 2))
	amb_row.add_child(lbl_opt_amb_pct)

	var ps1_row := HBoxContainer.new()
	ps1_row.add_theme_constant_override("separation", 14)
	vb.add_child(ps1_row)

	var ps1_lbl := Label.new()
	ps1_lbl.text = "PS1 RETRO FILTER"
	ps1_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ps1_lbl.label_settings = _make_ls(24, Color("#5ce1ff"), 5, Color.BLACK, Vector2(2, 2))
	ps1_row.add_child(ps1_lbl)

	btn_opt_ps1 = Button.new()
	btn_opt_ps1.text = "ON"
	btn_opt_ps1.custom_minimum_size = Vector2(140, 50)
	_style_arcade_btn(btn_opt_ps1, Color("#1ec95b"), Color("#34e874"), Color.WHITE, 22)
	btn_opt_ps1.pressed.connect(func():
		settings_storage.ps1_filter_enabled = not settings_storage.ps1_filter_enabled
		_commit_settings()
	)
	ps1_row.add_child(btn_opt_ps1)

	var btn_back := Button.new()
	btn_back.text = "<< BACK"
	btn_back.custom_minimum_size = Vector2(0, 62)
	_style_arcade_btn(btn_back, Color("#ff6f00"), Color("#ffc400"), Color.WHITE, 26)
	btn_back.pressed.connect(_close_options)
	vb.add_child(btn_back)


func _build_trophy_modal(root: Control) -> void:
	trophy_backdrop = ColorRect.new()
	trophy_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	trophy_backdrop.color = Color(0.0, 0.04, 0.08, 0.78)
	trophy_backdrop.visible = false
	root.add_child(trophy_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	trophy_backdrop.add_child(center)

	var dialog := PanelContainer.new()
	dialog.custom_minimum_size = Vector2(720, 0)
	dialog.add_theme_stylebox_override("panel", _make_arcade_box(Color("#0d3b66"), Color.BLACK, 4, -0.02))
	center.add_child(dialog)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	dialog.add_child(vb)

	var head := Label.new()
	head.text = "TROPHY RECORDS"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.label_settings = _make_ls(40, Color("#ffe600"), 7, Color.BLACK, Vector2(4, 4))
	vb.add_child(head)

	trophy_summary_label = Label.new()
	trophy_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	trophy_summary_label.label_settings = _make_ls(22, Color("#5ce1ff"), 5, Color.BLACK, Vector2(2, 2))
	vb.add_child(trophy_summary_label)

	trophy_list_box = VBoxContainer.new()
	trophy_list_box.add_theme_constant_override("separation", 8)
	vb.add_child(trophy_list_box)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	vb.add_child(foot)

	var btn_reset := Button.new()
	btn_reset.text = "RESET"
	_style_arcade_btn(btn_reset, Color("#b71c1c"), Color("#e53935"), Color.WHITE, 22)
	btn_reset.pressed.connect(func():
		trophy_storage.reset()
		refresh_trophy_count()
		_render_trophy_list()
	)
	foot.add_child(btn_reset)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)

	var btn_close := Button.new()
	btn_close.text = "CLOSE"
	_style_arcade_btn(btn_close, Color("#ff8f00"), Color("#ffc400"), Color.WHITE, 22)
	btn_close.pressed.connect(close_trophy_modal)
	foot.add_child(btn_close)


func _commit_settings() -> void:
	settings_storage.save_settings()
	_sync_options_ui()
	settings_changed.emit()


func _sync_options_ui() -> void:
	if settings_storage == null or btn_opt_sfx == null:
		return
	btn_opt_sfx.text = "ON" if settings_storage.sfx_enabled else "OFF"
	_style_arcade_btn(btn_opt_sfx, Color("#1ec95b") if settings_storage.sfx_enabled else Color("#b71c1c"), Color("#34e874") if settings_storage.sfx_enabled else Color("#e53935"), Color.WHITE, 20, false)
	slider_opt_sfx.set_value_no_signal(roundf(settings_storage.sfx_volume * 100.0))
	lbl_opt_sfx_pct.text = "%d%%" % roundi(settings_storage.sfx_volume * 100.0)

	btn_opt_music.text = "ON" if settings_storage.music_enabled else "OFF"
	_style_arcade_btn(btn_opt_music, Color("#1ec95b") if settings_storage.music_enabled else Color("#b71c1c"), Color("#34e874") if settings_storage.music_enabled else Color("#e53935"), Color.WHITE, 20, false)
	slider_opt_music.set_value_no_signal(roundf(settings_storage.music_volume * 100.0))
	lbl_opt_music_pct.text = "%d%%" % roundi(settings_storage.music_volume * 100.0)

	btn_opt_amb.text = "ON" if settings_storage.ambience_enabled else "OFF"
	_style_arcade_btn(btn_opt_amb, Color("#1ec95b") if settings_storage.ambience_enabled else Color("#b71c1c"), Color("#34e874") if settings_storage.ambience_enabled else Color("#e53935"), Color.WHITE, 20, false)
	slider_opt_amb.set_value_no_signal(roundf(settings_storage.ambience_volume * 100.0))
	lbl_opt_amb_pct.text = "%d%%" % roundi(settings_storage.ambience_volume * 100.0)

	btn_opt_ps1.text = "ON" if settings_storage.ps1_filter_enabled else "OFF"
	_style_arcade_btn(btn_opt_ps1, Color("#1ec95b") if settings_storage.ps1_filter_enabled else Color("#455a64"), Color("#34e874") if settings_storage.ps1_filter_enabled else Color("#607d8b"), Color.WHITE, 22, false)


func _open_options(return_to: String) -> void:
	_options_return_to = return_to
	_sync_options_ui()
	if return_to == "PAUSE_MENU":
		pause_backdrop.visible = false
	else:
		title_overlay.visible = false
	options_backdrop.visible = true


func _close_options() -> void:
	options_backdrop.visible = false
	if _options_return_to == "PAUSE_MENU":
		pause_backdrop.visible = true
	else:
		title_overlay.visible = (_current_state == "TITLE")


func toggle_pause_menu() -> void:
	if _current_state == "TITLE":
		return
	if pause_backdrop.visible:
		close_pause_menu()
	else:
		open_pause_menu()


func open_pause_menu() -> void:
	pause_backdrop.visible = true
	get_tree().paused = true


func close_pause_menu() -> void:
	pause_backdrop.visible = false
	options_backdrop.visible = false
	get_tree().paused = false


func _set_top_counter_value(val: float) -> void:
	var clamped := maxf(0.0, val)
	var whole := int(floor(clamped))
	var tenths := int(floor((clamped - float(whole)) * 10.0 + 0.001)) % 10
	var s_int := str(whole)
	var s_frac := str(tenths)
	top_int_label.text = s_int
	top_int_shadow.text = s_int
	top_frac_label.text = s_frac
	top_frac_shadow.text = s_frac


func _set_line_value_text(meters: float) -> void:
	var txt := "%.1f" % maxf(0.0, meters)
	line_value_label.text = txt
	line_value_shadow.text = txt


func _pop_banner(title: String, subtitle: String, color: Color, show_bar: bool, auto_hide_sec: float = 0.0) -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()

	banner_label.text = title
	banner_label.label_settings.font_color = color
	banner_sub_label.text = subtitle
	banner_sub_label.visible = subtitle != ""
	strike_bar_bg.visible = show_bar

	banner_anchor.visible = true
	banner_anchor.modulate = Color.WHITE
	banner_anchor.pivot_offset = banner_anchor.size * 0.5
	banner_anchor.scale = Vector2(0.25, 0.25)

	_banner_tween = create_tween()
	_banner_tween.tween_property(banner_anchor, "scale", Vector2(1.16, 1.16), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(banner_anchor, "scale", Vector2(1.0, 1.0), 0.10).set_trans(Tween.TRANS_SINE)

	if auto_hide_sec > 0.0:
		_banner_tween.tween_interval(auto_hide_sec)
		_banner_tween.tween_property(banner_anchor, "modulate:a", 0.0, 0.22)
		_banner_tween.tween_callback(func(): banner_anchor.visible = false)


func _hide_banner() -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	banner_anchor.visible = false


func set_lure_active(lure_type: String) -> void:
	_active_lure_name = "POPPER" if lure_type == "popper" else "CRANKBAIT"
	active_lure_label.text = "LURE: %s" % _active_lure_name
	_style_arcade_btn(btn_popper, Color("#ff6f00") if lure_type == "popper" else Color("#263238"), Color("#ffa000"), Color.WHITE, 20, false)
	_style_arcade_btn(btn_crankbait, Color("#ff6f00") if lure_type == "crankbait" else Color("#263238"), Color("#ffa000"), Color.WHITE, 20, false)


func update_zone(zone: Dictionary) -> void:
	zone_label.text = String(zone["name"]).to_upper()
	zone_label.label_settings.font_color = Color(zone["color"]).lightened(0.2)


func set_state(state_name: String) -> void:
	_current_state = state_name
	var is_title := state_name == "TITLE"
	var is_time_up := state_name == "TIME_UP"
	var in_water_hud := state_name == "RETRIEVE" or state_name == "STRIKE_WINDOW" or state_name == "FIGHT"

	title_overlay.visible = is_title and not options_backdrop.visible and not time_select_backdrop.visible
	top_bar_strip.visible = (not is_title) and (not is_time_up)

	# Countdown timer stays visible during active fishing & catch reveal
	top_counter_root.visible = (not is_title) and (not is_time_up)
	depth_root.visible = in_water_hud
	line_box_root.visible = in_water_hud
	tension_root.visible = (state_name == "IDLE_AIM" or state_name == "CASTING" or in_water_hud)
	reel_widget.visible = in_water_hud
	fight_status_panel.visible = (state_name == "FIGHT")

	lure_box.visible = (state_name == "IDLE_AIM")
	catch_panel.visible = (state_name == "CATCH_REVEAL")

	var show_guide := state_name in ["IDLE_AIM", "CASTING", "RETRIEVE", "STRIKE_WINDOW", "FIGHT"]
	control_guide_root.visible = show_guide
	if show_guide:
		_rebuild_control_guide(state_name)

	_is_tension_danger = false
	_is_critical_tension = false
	if danger_vignette_rect != null:
		danger_vignette_rect.visible = false
	_fight_cue_mode = "REEL"
	if state_name == "IDLE_AIM" or state_name == "CASTING":
		tension_header_label.text = "POW"
	else:
		tension_header_label.text = "TEN"

	if state_name == "TITLE":
		_hide_banner()
		_clear_results_showcase()
		pause_backdrop.visible = false
		results_backdrop.visible = false
		time_select_backdrop.visible = false
	elif state_name == "IDLE_AIM":
		_hide_banner()
		_clear_results_showcase()
		results_backdrop.visible = false
		time_select_backdrop.visible = false
		update_power_meter(0.0)
	elif state_name == "CAST_FLIGHT" or state_name == "RETRIEVE":
		_hide_banner()
		tension_widget.set_fill(0.12, 0.0)
	elif state_name == "STRIKE_WINDOW":
		_pop_banner("HIT!!", "PRESS SPACE / CLICK NOW!", Color("#ffe600"), true, 0.0)
		tension_widget.set_fill(0.58, 0.0)
	elif state_name == "FIGHT":
		_pop_banner("FISH ON!!", "", Color("#ff9100"), false, 0.75)
	elif state_name == "CATCH_REVEAL":
		_hide_banner()
		_animate_catch_card()
	elif state_name == "TIME_UP":
		pause_backdrop.visible = false
		show_times_up_banner()

	if is_title:
		_start_title_pulse()
	elif _title_pulse_tween != null and _title_pulse_tween.is_valid():
		_title_pulse_tween.kill()


func _start_title_pulse() -> void:
	if _title_pulse_tween != null and _title_pulse_tween.is_valid():
		_title_pulse_tween.kill()
	btn_start.pivot_offset = btn_start.custom_minimum_size * 0.5
	_title_pulse_tween = create_tween().set_loops()
	_title_pulse_tween.tween_property(btn_start, "scale", Vector2(1.05, 1.05), 0.55).set_trans(Tween.TRANS_SINE)
	_title_pulse_tween.tween_property(btn_start, "scale", Vector2(1.0, 1.0), 0.55).set_trans(Tween.TRANS_SINE)


func _animate_catch_card() -> void:
	if _catch_tween != null and _catch_tween.is_valid():
		_catch_tween.kill()
	catch_panel.pivot_offset = catch_panel.size * 0.5
	catch_panel.scale = Vector2(0.85, 0.85)
	catch_panel.modulate.a = 0.0
	_catch_tween = create_tween().set_parallel(true)
	_catch_tween.tween_property(catch_panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_catch_tween.tween_property(catch_panel, "modulate:a", 1.0, 0.18)


func update_power_meter(power01: float) -> void:
	tension_widget.set_fill(clampf(power01, 0.0, 1.0), 0.0)


func update_retrieve_distance(meters: float) -> void:
	_set_line_value_text(meters)


func update_strike_timer(remaining_ratio: float) -> void:
	var r := clampf(remaining_ratio, 0.0, 1.0)
	strike_bar_fill.size.x = 354.0 * r


func update_fight_hud(tension: float, ai_state: String, distance_m: float) -> void:
	var clamped := clampf(tension, 0.0, 100.0)
	var ratio := clamped / 100.0
	_set_line_value_text(distance_m)

	_is_tension_danger = clamped >= 75.0
	_is_critical_tension = clamped >= 80.0
	var pulse := (1.0 if fmod(_tension_danger_time * 12.0, 1.0) > 0.5 else 0.0) if _is_tension_danger else 0.0
	tension_widget.set_fill(ratio, pulse)

	var prev_mode := _fight_cue_mode
	if clamped >= 75.0 or ai_state == "PULLING" or ai_state == "JUMP":
		_fight_cue_mode = "HOLD_OFF"
		fight_status_label.text = "! HOLD OFF !"
		if ai_state == "JUMP":
			fight_status_sub_label.text = "RELEASE [SPACE] / [LMB] — BASS JUMPING!"
		elif clamped >= 75.0:
			fight_status_sub_label.text = "RELEASE [SPACE] / [LMB] — LINE TENSION HIGH!"
		else:
			fight_status_sub_label.text = "RELEASE [SPACE] / [LMB] — BASS PULLING!"
		# Play crisp warning beep once on transition into HOLD OFF!
		if prev_mode != "HOLD_OFF" and _danger_beep_cooldown <= 0.0:
			if _audio_mgr != null:
				_audio_mgr.play_warning_beep()
			_danger_beep_cooldown = 1.2
	elif clamped <= 12.0:
		_fight_cue_mode = "SLACK"
		fight_status_label.text = "! LINE SLACK !"
		fight_status_label.label_settings.font_color = Color("#ffe600")
		fight_status_sub_label.text = "REEL IN! HOLD [SPACE] / [LMB]"
		fight_status_panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#b85d00"), Color("#ffe600"), 3, -0.12))
	else:
		_fight_cue_mode = "REEL"
		fight_status_label.text = ">> REEL IN! <<"
		fight_status_label.label_settings.font_color = Color("#2aff88")
		fight_status_sub_label.text = "HOLD [SPACE] / [LMB]"
		fight_status_panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#0c3d25"), Color("#2aff88"), 3, -0.12))


func show_toast(title: String, subtitle: String) -> void:
	var up := title.to_upper()
	var col := Color("#ff3b30") if ("SNAP" in up or "MISS" in up) else Color("#ff9100")
	_pop_banner(up, subtitle, col, false, 1.45)


func show_catch_reveal(fish_data: Dictionary, record_res: Dictionary) -> void:
	var sp: Dictionary = fish_data["species"]
	catch_species_label.text = String(sp["name"]).to_upper()
	catch_zone_label.text = "SPOT: %s" % String(fish_data["zone_name"]).to_upper()
	catch_weight_label.text = "%.2f kg\n(%.1f lbs)" % [float(fish_data["weight_kg"]), float(fish_data["weight_lbs"])]
	catch_length_label.text = "%d cm" % int(fish_data["length_cm"])
	catch_best_label.text = "BEST RECORD: %.2f kg" % float(record_res["best_weight_kg"])
	catch_record_stamp.visible = bool(record_res["is_new_record"])
	refresh_trophy_count()


func refresh_trophy_count() -> void:
	if trophy_storage != null:
		btn_trophy.text = "TROPHY [%d]" % trophy_storage.total_caught


func open_trophy_modal() -> void:
	_render_trophy_list()
	trophy_backdrop.visible = true


func close_trophy_modal() -> void:
	trophy_backdrop.visible = false


func is_modal_open() -> bool:
	return (trophy_backdrop != null and trophy_backdrop.visible) \
		or (pause_backdrop != null and pause_backdrop.visible) \
		or (options_backdrop != null and options_backdrop.visible) \
		or (time_select_backdrop != null and time_select_backdrop.visible) \
		or (results_backdrop != null and results_backdrop.visible)


func _render_trophy_list() -> void:
	trophy_summary_label.text = "TOTAL BASS CAUGHT: %d" % trophy_storage.total_caught
	for child in trophy_list_box.get_children():
		child.queue_free()

	for sp_id in FishingZones.SPECIES_CATALOG.keys():
		var sp: Dictionary = FishingZones.SPECIES_CATALOG[sp_id]
		var rec: Variant = trophy_storage.get_species_record(sp_id)

		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", _make_arcade_box(Color("#07223d"), Color.BLACK, 2, -0.04))
		trophy_list_box.add_child(row)

		var hb := HBoxContainer.new()
		row.add_child(hb)

		var left := Label.new()
		left.text = "%s" % String(sp["name"]).to_upper()
		left.label_settings = _make_ls(22, Color(sp["color"]).lightened(0.35), 4, Color.BLACK, Vector2(2, 2))
		hb.add_child(left)

		var spc := Control.new()
		spc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(spc)

		var right := Label.new()
		if rec is Dictionary:
			right.text = "%.2f kg  |  %d cm  (%dx)" % [
				float(rec["best_weight_kg"]),
				int(rec["best_length_cm"]),
				int(rec["count"]),
			]
			right.label_settings = _make_ls(22, Color("#ffe600"), 4, Color.BLACK, Vector2(2, 2))
		else:
			right.text = "---"
			right.label_settings = _make_ls(22, Color(0.7, 0.7, 0.7, 0.6), 3, Color.BLACK, Vector2(1, 1))
		hb.add_child(right)


func _process(delta: float) -> void:
	if get_tree().paused:
		return

	# Live Depth Meter update (tracks both lure and fish)
	if depth_root != null and depth_root.visible and depth_widget != null:
		var lure_y := _lure_node.global_position.y if _lure_node != null else 0.0
		var fish_y := _bass_node.global_position.y if _bass_node != null else 0.0
		var l_norm := clampf(maxf(0.0, WATER_LEVEL_Y - lure_y) / absf(LAKEBED_DEPTH_Y), 0.0, 1.0)
		var f_norm := clampf(maxf(0.0, WATER_LEVEL_Y - fish_y) / absf(LAKEBED_DEPTH_Y), 0.0, 1.0)
		depth_widget.set_depths(l_norm, f_norm, _current_state == "FIGHT")

	# Animate Reel Icon handle when reeling
	if reel_widget != null and reel_widget.visible:
		var reeling := Input.is_key_pressed(KEY_SPACE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		reel_widget.advance_crank(delta, reeling)

	# 10-second countdown warning pulse (yellow-red blink + gentle scale bounce)
	if top_counter_root != null and top_counter_root.visible and _timer_warning_active:
		_timer_warning_time += delta
		var blink := sin(_timer_warning_time * 14.0) * 0.5 + 0.5
		var warn_col := Color("#ffe600").lerp(Color("#ff3b30"), blink)
		top_int_label.label_settings.font_color = warn_col
		top_dot_label.label_settings.font_color = warn_col
		top_frac_label.label_settings.font_color = warn_col
		var pulse := 1.0 + sin(_timer_warning_time * 10.0) * 0.06
		top_counter_scale_wrap.scale = Vector2(1.16 * pulse, pulse)
	elif top_counter_scale_wrap != null:
		_timer_warning_time = 0.0

	# Hide control guide & fight cues whenever any modal/menu is open
	var any_modal := is_modal_open()
	if control_guide_root != null:
		var state_allows := _current_state in ["IDLE_AIM", "CASTING", "RETRIEVE", "STRIKE_WINDOW", "FIGHT"]
		control_guide_root.visible = state_allows and not any_modal

	# Interactive lit keycap feedback on active button press
	if control_guide_root != null and control_guide_root.visible:
		for cap_info in _active_keycaps:
			var bind_str: String = cap_info["bind"]
			if bind_str == "":
				continue
			var pressed := _is_bind_pressed(bind_str)
			if pressed != bool(cap_info["lit"]):
				cap_info["lit"] = pressed
				var p: PanelContainer = cap_info["panel"]
				p.pivot_offset = p.size * 0.5
				if pressed:
					p.add_theme_stylebox_override("panel", _make_arcade_box(Color("#24e870"), Color.WHITE, 2, -0.10))
					p.scale = Vector2(0.92, 0.92)
				else:
					p.add_theme_stylebox_override("panel", _make_arcade_box(cap_info["base_bg"], cap_info["base_border"], 2, -0.10))
					p.scale = Vector2.ONE

	# Fight Action Cue Banner animation (fast Red-Yellow blink for HOLD OFF!, active pulse for REEL IN!)
	if _danger_beep_cooldown > 0.0:
		_danger_beep_cooldown = maxf(0.0, _danger_beep_cooldown - delta)

	if fight_status_panel != null and fight_status_panel.visible:
		_fight_cue_time += delta
		fight_status_panel.pivot_offset = fight_status_panel.size * 0.5
		if _fight_cue_mode == "HOLD_OFF":
			var flash := fmod(_fight_cue_time * 10.0, 1.0) > 0.5
			fight_status_label.label_settings.font_color = Color("#ffe600") if flash else Color("#ff2a2a")
			fight_status_panel.add_theme_stylebox_override("panel", _make_arcade_box(Color("#b71c1c") if flash else Color("#4a0606"), Color("#ffe600"), 3, -0.12))
			var s := 1.0 + sin(_fight_cue_time * 18.0) * 0.045
			fight_status_panel.scale = Vector2(s, s)
		elif _fight_cue_mode == "REEL":
			var s := 1.0 + sin(_fight_cue_time * 7.5) * 0.03
			fight_status_panel.scale = Vector2(s, s)
		else:
			fight_status_panel.scale = Vector2.ONE

	# Critical Tension (>= 80%) pulsing red screen-edge vignette
	if danger_vignette_rect != null and danger_vignette_mat != null:
		if _current_state == "FIGHT" and _is_critical_tension and not any_modal:
			danger_vignette_rect.visible = true
			var vig_pulse := 0.55 + 0.45 * (sin(_fight_cue_time * 14.0) * 0.5 + 0.5)
			danger_vignette_mat.set_shader_parameter("intensity", vig_pulse)
		else:
			danger_vignette_rect.visible = false
			danger_vignette_mat.set_shader_parameter("intensity", 0.0)

	# Animate 3D fish models inside SESSION RESULTS showcase
	if results_backdrop != null and results_backdrop.visible and not _showcase_fishes.is_empty():
		_showcase_time += delta
		for entry in _showcase_fishes:
			var n: Node3D = entry["node"]
			var phase: float = entry["phase"]
			var base_y: float = entry["base_y"]
			n.rotation.y += delta * 0.65
			n.rotation.z = sin(_showcase_time * 3.2 + phase) * 0.08
			n.position.y = base_y + sin(_showcase_time * 2.2 + phase) * 0.05

	# Danger pulse + shake on TEN bar above 75%
	if tension_root != null and tension_root.visible and _is_tension_danger:
		_tension_danger_time += delta
		var offset := Vector2(sin(_tension_danger_time * 55.0) * 3.5, cos(_tension_danger_time * 48.0) * 2.5)
		tension_widget.position = offset
		tension_header_label.position = Vector2(0, 8) + offset
	elif tension_widget != null:
		_tension_danger_time = 0.0
		tension_widget.position = Vector2.ZERO
		if tension_header_label != null:
			tension_header_label.position = Vector2(0, 8)
