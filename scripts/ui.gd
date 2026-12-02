class_name Ui
extends RefCounted
## Shared look: fonts and the menu theme.
## Lilita One for everything you read, Racing Sans One for titles and
## banners. Both SIL Open Font Licence (fonts/OFL-*.txt).

const GOLD := Color(1.0, 0.8, 0.15)
const CREAM := Color(0.97, 0.94, 0.86)
const INK := Color(0.05, 0.03, 0.10)
const PANEL := Color(0.07, 0.05, 0.14, 0.84)

static var font: Font = preload("res://fonts/LilitaOne.woff2")
static var title_font: Font = preload("res://fonts/RacingSansOne.woff2")

static func box(bg: Color, border: Color = Color.TRANSPARENT, width: int = 0, radius: int = 8, pad: float = 10.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad + 4.0
	s.content_margin_right = pad + 4.0
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	return s

static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = font
	t.default_font_size = 20
	var normal := box(Color(0.13, 0.10, 0.24), Color(1, 1, 1, 0.12), 2)
	var hover := box(Color(0.20, 0.15, 0.36), GOLD, 2)
	var pressed := box(Color(0.30, 0.20, 0.10), GOLD, 2)
	var disabled := box(Color(0.10, 0.08, 0.16), Color(1, 1, 1, 0.05), 2)
	var focus := box(Color(0, 0, 0, 0), GOLD, 3)
	focus.draw_center = false
	for type in ["Button", "OptionButton", "CheckBox", "CheckButton"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("hover_pressed", type, pressed)
		t.set_stylebox("disabled", type, disabled)
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, CREAM)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, GOLD)
		t.set_color("font_focus_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color(1, 1, 1, 0.35))
	for type in ["CheckBox", "CheckButton"]:
		var flat := box(Color(0, 0, 0, 0), Color.TRANSPARENT, 0, 6, 6)
		t.set_stylebox("normal", type, flat)
		t.set_stylebox("hover", type, box(Color(1, 1, 1, 0.06), Color.TRANSPARENT, 0, 6, 6))
		t.set_stylebox("pressed", type, flat)
		t.set_stylebox("hover_pressed", type, box(Color(1, 1, 1, 0.06), Color.TRANSPARENT, 0, 6, 6))
	# Clear on/off switches: gold pill with the knob right when on.
	for type in ["CheckBox", "CheckButton"]:
		t.set_icon("checked", type, switch_icon(true))
		t.set_icon("unchecked", type, switch_icon(false))
		t.set_icon("checked_disabled", type, switch_icon(true, true))
		t.set_icon("unchecked_disabled", type, switch_icon(false, true))
		t.set_constant("h_separation", type, 10)
	var field := box(Color(0.03, 0.02, 0.07, 0.9), Color(1, 1, 1, 0.15), 2, 6)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", box(Color(0.03, 0.02, 0.07, 0.9), GOLD, 2, 6))
	t.set_color("font_color", "LineEdit", CREAM)
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.35))
	t.set_color("caret_color", "LineEdit", GOLD)
	var list := box(Color(0.03, 0.02, 0.07, 0.85), Color(1, 1, 1, 0.12), 2, 6, 6)
	t.set_stylebox("panel", "ItemList", list)
	t.set_stylebox("focus", "ItemList", box(Color(0, 0, 0, 0), GOLD, 2, 6))
	t.set_stylebox("selected", "ItemList", box(Color(1.0, 0.8, 0.15, 0.25), Color.TRANSPARENT, 0, 4, 4))
	t.set_stylebox("selected_focus", "ItemList", box(Color(1.0, 0.8, 0.15, 0.35), Color.TRANSPARENT, 0, 4, 4))
	t.set_stylebox("hovered", "ItemList", box(Color(1, 1, 1, 0.07), Color.TRANSPARENT, 0, 4, 4))
	t.set_color("font_color", "ItemList", CREAM)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_constant("v_separation", "ItemList", 6)
	t.set_stylebox("panel", "PopupMenu", box(Color(0.08, 0.06, 0.16, 0.98), GOLD, 2, 6, 6))
	t.set_stylebox("hover", "PopupMenu", box(Color(1.0, 0.8, 0.15, 0.25), Color.TRANSPARENT, 0, 4, 4))
	t.set_color("font_color", "PopupMenu", CREAM)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_stylebox("panel", "PanelContainer", box(PANEL, Color(1.0, 0.8, 0.15, 0.35), 2, 10, 18))
	t.set_color("font_color", "Label", CREAM)
	return t

## Primary call-to-action: gold with dark text.
static func primary(b: Button) -> void:
	b.add_theme_stylebox_override("normal", box(GOLD, Color(1, 1, 1, 0.0), 0))
	b.add_theme_stylebox_override("hover", box(GOLD.lightened(0.2), Color.WHITE, 2))
	b.add_theme_stylebox_override("pressed", box(GOLD.darkened(0.2), Color.WHITE, 2))
	b.add_theme_stylebox_override("focus", box(Color(0, 0, 0, 0), Color.WHITE, 3))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, INK)
	b.add_theme_font_size_override("font_size", 26)
	b.custom_minimum_size.y = 52

static func switch_icon(on: bool, disabled: bool = false) -> ImageTexture:
	var w := 46
	var h := 24
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var track := GOLD if on else Color(0.22, 0.18, 0.34)
	if disabled:
		track = track.darkened(0.45)
	var r := h / 2.0
	var knob_x := w - r if on else r
	for x in w:
		for y in h:
			var cx := clampf(x + 0.5, r, w - r)
			if Vector2(x + 0.5 - cx, y + 0.5 - r).length() <= r:
				img.set_pixel(x, y, track)
			if Vector2(x + 0.5 - knob_x, y + 0.5 - r).length() <= r - 3.0:
				img.set_pixel(x, y, INK if on else CREAM.darkened(0.2))
	return ImageTexture.create_from_image(img)

## Small square swatch for colour pickers.
static func swatch(c: Color) -> ImageTexture:
	var img := Image.create(18, 18, false, Image.FORMAT_RGBA8)
	img.fill(c)
	for i in 18:
		for e in [0, 17]:
			img.set_pixel(i, e, Color(0, 0, 0, 0.6))
			img.set_pixel(e, i, Color(0, 0, 0, 0.6))
	return ImageTexture.create_from_image(img)
