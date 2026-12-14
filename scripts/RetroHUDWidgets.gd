class_name RetroHUDWidgets
extends RefCounted

## Crisp native-resolution _draw() vector widgets for the 1920x1080 Retro Fishing HUD.
## Zero blurry upscaled sprites; sharp 2-3px borders, smooth gradients, and high contrast.


class DepthGaugeWidget extends Control:
	var font: Font
	var lure_norm: float = 0.0 # 0.0 (surface) .. 1.0 (lakebed at tick 3)
	var fish_norm: float = 0.0
	var show_fish_marker: bool = false
	var _water_grad: GradientTexture2D

	func _init(p_font: Font) -> void:
		font = p_font
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var grad := Gradient.new()
		grad.colors = PackedColorArray([
			Color("#62f6ff"),
			Color("#12c8ff"),
			Color("#0d7ef0"),
			Color("#1547b5"),
			Color("#0a225c"),
		])
		grad.offsets = PackedFloat32Array([0.0, 0.22, 0.48, 0.72, 1.0])
		_water_grad = GradientTexture2D.new()
		_water_grad.gradient = grad
		_water_grad.width = 32
		_water_grad.height = 512
		_water_grad.fill_from = Vector2(0.5, 0.0)
		_water_grad.fill_to = Vector2(0.5, 1.0)

	func set_depths(p_lure_norm: float, p_fish_norm: float, p_show_fish: bool) -> void:
		lure_norm = clampf(p_lure_norm, 0.0, 1.0)
		fish_norm = clampf(p_fish_norm, 0.0, 1.0)
		show_fish_marker = p_show_fish
		queue_redraw()

	func _draw() -> void:
		# Slim 1920x1080 proportions: outer bezel 44px wide, inner track 32px wide
		var bezel_rect := Rect2(8.0, 0.0, 44.0, size.y)
		var track_rect := Rect2(14.0, 6.0, 32.0, size.y - 12.0)

		# Hard drop shadow
		draw_rect(Rect2(bezel_rect.position + Vector2(4, 5), bezel_rect.size), Color(0, 0, 0, 0.65), true)

		# Sharp metallic silver bezel + dark border
		draw_rect(bezel_rect, Color("#d4dfe6"), true)
		draw_rect(Rect2(bezel_rect.position + Vector2(3, 3), bezel_rect.size - Vector2(6, 6)), Color("#8a99a6"), true)
		draw_rect(bezel_rect, Color("#0a0f14"), false, 3.0)

		# Vertical water depth gradient
		draw_texture_rect(_water_grad, track_rect, false)

		# Seabed band starting at tick 3 (~56% down)
		var seabed_y := track_rect.position.y + track_rect.size.y * 0.56
		var seabed_h := track_rect.end.y - seabed_y
		var wave_pts := PackedVector2Array()
		wave_pts.append(Vector2(track_rect.position.x, seabed_y + 2.0))
		wave_pts.append(Vector2(track_rect.position.x + track_rect.size.x * 0.33, seabed_y - 2.0))
		wave_pts.append(Vector2(track_rect.position.x + track_rect.size.x * 0.66, seabed_y + 3.0))
		wave_pts.append(Vector2(track_rect.end.x, seabed_y))
		wave_pts.append(Vector2(track_rect.end.x, track_rect.end.y))
		wave_pts.append(Vector2(track_rect.position.x, track_rect.end.y))
		draw_colored_polygon(wave_pts, Color("#6b3f16"))
		draw_rect(Rect2(track_rect.position.x, seabed_y + seabed_h * 0.45, track_rect.size.x, seabed_h * 0.55), Color("#47260b"), true)

		# Crisp left glossy water highlight
		draw_rect(Rect2(track_rect.position.x + 2.0, track_rect.position.y, 5.0, track_rect.size.y), Color(1, 1, 1, 0.22), true)

		# Inner black border around track
		draw_rect(track_rect, Color("#0b141a"), false, 2.0)

		# Horizontal tick marks + red depth numbers (0..5)
		var top_pad := 22.0
		var bot_pad := 22.0
		var span := track_rect.size.y - top_pad - bot_pad
		for i in range(6):
			var ty := track_rect.position.y + top_pad + (float(i) / 5.0) * span
			draw_line(Vector2(track_rect.position.x, ty), Vector2(track_rect.position.x + 7.0, ty), Color("#0b141a"), 2.0)
			draw_line(Vector2(track_rect.end.x - 7.0, ty), Vector2(track_rect.end.x, ty), Color("#0b141a"), 2.0)
			if font != null:
				var txt := str(i)
				var fsize := 17
				var pos := Vector2(track_rect.position.x + 11.0, ty + 6.0)
				# Crisp black outline + vivid red numeral
				for ox in [-1.5, 1.5]:
					for oy in [-1.5, 1.5]:
						draw_string(font, pos + Vector2(ox, oy), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color.BLACK)
				draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color("#ff2828"))

		# Surface -> Seabed (tick 0..3) span for live lure & fish markers
		var active_span := span * (3.0 / 5.0)
		var lure_y := track_rect.position.y + top_pad + lure_norm * active_span

		# Fish marker during FIGHT (gold/orange diamond + side arrow)
		if show_fish_marker:
			var fish_y := track_rect.position.y + top_pad + fish_norm * active_span
			var cx := track_rect.position.x + track_rect.size.x * 0.5
			var fish_poly := PackedVector2Array([
				Vector2(cx - 12.0, fish_y),
				Vector2(cx, fish_y - 7.0),
				Vector2(cx + 12.0, fish_y),
				Vector2(cx, fish_y + 7.0),
			])
			draw_colored_polygon(fish_poly, Color("#ff9800"))
			draw_polyline(PackedVector2Array([fish_poly[0], fish_poly[1], fish_poly[2], fish_poly[3], fish_poly[0]]), Color.BLACK, 2.0)
			# Side pointer arrow on right edge of bezel
			var arr := PackedVector2Array([
				Vector2(bezel_rect.end.x + 2.0, fish_y),
				Vector2(bezel_rect.end.x + 13.0, fish_y - 6.0),
				Vector2(bezel_rect.end.x + 13.0, fish_y + 6.0),
			])
			draw_colored_polygon(arr, Color("#ffe600"))
			draw_polyline(PackedVector2Array([arr[0], arr[1], arr[2], arr[0]]), Color.BLACK, 2.0)
		else:
			# Crisp Lure Marker (mini red/white capsule + right pointer arrow)
			var cx := track_rect.position.x + track_rect.size.x * 0.5
			draw_rect(Rect2(cx - 11.0, lure_y - 5.0, 22.0, 10.0), Color.WHITE, true)
			draw_rect(Rect2(cx - 11.0, lure_y - 5.0, 10.0, 10.0), Color("#ff3b30"), true)
			draw_rect(Rect2(cx - 11.0, lure_y - 5.0, 22.0, 10.0), Color.BLACK, false, 2.0)
			var arr := PackedVector2Array([
				Vector2(bezel_rect.end.x + 2.0, lure_y),
				Vector2(bezel_rect.end.x + 13.0, lure_y - 6.0),
				Vector2(bezel_rect.end.x + 13.0, lure_y + 6.0),
			])
			draw_colored_polygon(arr, Color("#ffe600"))
			draw_polyline(PackedVector2Array([arr[0], arr[1], arr[2], arr[0]]), Color.BLACK, 2.0)


class TensionGaugeWidget extends Control:
	var fill_ratio: float = 0.0
	var danger_pulse: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_fill(ratio: float, pulse: float = 0.0) -> void:
		fill_ratio = clampf(ratio, 0.0, 1.0)
		danger_pulse = clampf(pulse, 0.0, 1.0)
		queue_redraw()

	func _build_tapered_poly(x_left: float, x_right: float, y_top: float, y_bot: float, taper_y: float, stem_left: float) -> PackedVector2Array:
		return PackedVector2Array([
			Vector2(x_left, y_top),
			Vector2(x_right, y_top),
			Vector2(x_right, y_bot),
			Vector2(stem_left, y_bot),
			Vector2(stem_left, taper_y + 38.0),
			Vector2(x_left, taper_y),
		])

	func _clip_poly_below_y(poly: PackedVector2Array, cut_y: float) -> PackedVector2Array:
		var out := PackedVector2Array()
		var n := poly.size()
		for i in range(n):
			var a := poly[i]
			var b := poly[(i + 1) % n]
			var a_in := a.y >= cut_y
			var b_in := b.y >= cut_y
			if a_in:
				out.append(a)
			if a_in != b_in:
				var t := (cut_y - a.y) / (b.y - a.y)
				out.append(a.lerp(b, t))
		return out

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var outer := _build_tapered_poly(4.0, w - 4.0, 4.0, h - 4.0, h * 0.78, w - 34.0)
		var inner := _build_tapered_poly(12.0, w - 12.0, 44.0, h - 12.0, h * 0.78 - 2.0, w - 26.0)

		# Hard drop shadow
		var shadow := PackedVector2Array()
		for pt in outer:
			shadow.append(pt + Vector2(5, 6))
		draw_colored_polygon(shadow, Color(0, 0, 0, 0.65))

		# Crisp metallic silver/white outer shell
		draw_colored_polygon(outer, Color("#cfdbe3"))
		var highlight := _build_tapered_poly(7.0, 15.0, 7.0, h - 7.0, h * 0.78, w - 31.0)
		draw_colored_polygon(highlight, Color(1, 1, 1, 0.45))

		# Dark recessed inner track
		draw_colored_polygon(inner, Color("#21110e"))

		# Dynamic bottom-to-top fill clipped cleanly inside tapered inner polygon
		if fill_ratio > 0.005:
			var fill_top := lerpf(h - 12.0, 44.0, fill_ratio)
			var clipped := _clip_poly_below_y(inner, fill_top)
			if clipped.size() >= 3:
				var top_col: Color
				var bot_col: Color
				if fill_ratio > 0.75:
					top_col = Color("#ff2424").lerp(Color("#ff9080"), danger_pulse * 0.5)
					bot_col = Color("#ad0000").lerp(Color("#ff3838"), danger_pulse * 0.4)
				elif fill_ratio > 0.48:
					top_col = Color("#ffb319")
					bot_col = Color("#bd6506")
				else:
					top_col = Color("#20d662")
					bot_col = Color("#108a3b")

				draw_colored_polygon(clipped, top_col)
				# Two-tone deeper lower half matching Figma's retro shading
				var mid_y := lerpf(h - 12.0, 44.0, 0.42)
				var lower_clipped := _clip_poly_below_y(clipped, mid_y)
				if lower_clipped.size() >= 3:
					draw_colored_polygon(lower_clipped, bot_col)

		# Crisp black inner & outer outlines (zero blur!)
		var inner_loop := inner.duplicate()
		inner_loop.append(inner[0])
		draw_polyline(inner_loop, Color("#0a0f14"), 2.5)

		var outer_loop := outer.duplicate()
		outer_loop.append(outer[0])
		draw_polyline(outer_loop, Color("#0a0f14"), 3.0)


class ReelIconWidget extends Control:
	var crank_phase: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func advance_crank(delta: float, is_reeling: bool) -> void:
		if is_reeling:
			crank_phase += delta * 14.0
			queue_redraw()

	func _draw() -> void:
		# Crisp compact retro blue fishing reel (drawn at native 78x92 resolution)
		var cx := 34.0
		var cy := 54.0

		# Top line-guide post
		draw_line(Vector2(cx, 12.0), Vector2(cx, 28.0), Color.BLACK, 6.0)
		draw_line(Vector2(cx, 12.0), Vector2(cx, 28.0), Color("#cfdbe3"), 3.0)
		draw_circle(Vector2(cx, 10.0), 5.0, Color.BLACK)
		draw_circle(Vector2(cx, 10.0), 3.0, Color("#7ef4ff"))

		# Side crank arm & rotating knob
		var knob_y := cy + sin(crank_phase) * 9.0
		draw_line(Vector2(cx + 22.0, cy), Vector2(cx + 35.0, knob_y), Color.BLACK, 6.0)
		draw_line(Vector2(cx + 22.0, cy), Vector2(cx + 35.0, knob_y), Color("#d4dfe6"), 3.0)
		draw_rect(Rect2(cx + 32.0, knob_y - 10.0, 7.0, 20.0), Color("#d4dfe6"), true)
		draw_rect(Rect2(cx + 32.0, knob_y - 10.0, 7.0, 20.0), Color.BLACK, false, 2.0)

		# Hard drop shadow behind reel body
		draw_rect(Rect2(cx - 21.0, cy - 22.0, 48.0, 52.0), Color(0, 0, 0, 0.55), true)

		# Main royal-blue reel housing
		var body_rect := Rect2(cx - 24.0, cy - 26.0, 48.0, 50.0)
		draw_rect(body_rect, Color("#1a52cc"), true)
		# Bottom darker blue bevel
		draw_rect(Rect2(body_rect.position.x, body_rect.end.y - 12.0, body_rect.size.x, 12.0), Color("#0d2c75"), true)
		# Top lighter blue highlight
		draw_rect(Rect2(body_rect.position.x + 3.0, body_rect.position.y + 3.0, body_rect.size.x - 6.0, 8.0), Color("#4da3ff"), true)
		draw_rect(body_rect, Color.BLACK, false, 3.0)

		# Bright cyan spool window in center
		var spool := Rect2(cx - 14.0, cy - 10.0, 28.0, 20.0)
		draw_rect(spool, Color("#4ce8ff"), true)
		draw_rect(Rect2(spool.position.x, spool.end.y - 6.0, spool.size.x, 6.0), Color("#1b9be0"), true)
		draw_rect(spool, Color.BLACK, false, 2.5)
