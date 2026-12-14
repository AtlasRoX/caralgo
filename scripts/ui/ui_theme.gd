class_name UITheme
extends RefCounted
## Dark, calm desktop theme + small widget builders shared by all panels.

const BG := Color("14161b")
const PANEL := Color("1b1e25")
const PANEL_2 := Color("22262f")
const BORDER := Color("2c313c")
const TEXT := Color("d9dce3")
const MUTED := Color("8a909c")
const ACCENT := Color("5b8def")
const GOOD := Color("4caf7d")
const WARN := Color("d9a650")
const BAD := Color("d9686a")
const SERIES: Array[Color] = [Color("5b8def"), Color("4caf7d"), Color("d9a650"), Color("b07ad9"), Color("d9686a"), Color("53b8c4")]

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 13
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Segoe UI", "Inter", "Roboto", "Noto Sans", "sans-serif"])
	font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	t.default_font = font
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, BORDER, 0, 1))
	t.set_stylebox("panel", "Panel", _box(PANEL, BORDER, 0, 1))
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var bg: Color = {"normal": PANEL_2, "hover": PANEL_2.lightened(0.08), "pressed": ACCENT.darkened(0.35),
			"disabled": PANEL.darkened(0.1), "focus": PANEL_2}[state]
		var bd: Color = ACCENT if state == "focus" else BORDER
		t.set_stylebox(state, "Button", _box(bg, bd, 5, 1, 10, 5))
		t.set_stylebox(state, "OptionButton", _box(bg, bd, 5, 1, 10, 5))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", MUTED.darkened(0.3))
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_stylebox("normal", "LineEdit", _box(BG, BORDER, 5, 1, 8, 4))
	t.set_stylebox("focus", "LineEdit", _box(BG, ACCENT, 5, 1, 8, 4))
	t.set_stylebox("panel", "TabContainer", _box(PANEL, BORDER, 0, 0, 10, 10))
	t.set_stylebox("tab_selected", "TabContainer", _box(PANEL, ACCENT, 0, 0, 12, 6, true))
	t.set_stylebox("tab_unselected", "TabContainer", _box(BG, BG, 0, 0, 12, 6))
	t.set_stylebox("tab_hovered", "TabContainer", _box(PANEL_2, PANEL_2, 0, 0, 12, 6))
	t.set_color("font_selected_color", "TabContainer", Color.WHITE)
	t.set_color("font_unselected_color", "TabContainer", MUTED)
	t.set_stylebox("panel", "ItemList", _box(BG, BORDER, 5, 1, 4, 4))
	t.set_stylebox("panel", "Tree", _box(BG, BORDER, 5, 1, 4, 4))
	t.set_stylebox("normal", "RichTextLabel", _box(BG, BORDER, 5, 1, 6, 6))
	t.set_color("selection_fill", "Tree", ACCENT.darkened(0.4))
	t.set_stylebox("selected", "ItemList", _box(ACCENT.darkened(0.45), ACCENT.darkened(0.45), 3, 0))
	t.set_stylebox("selected_focus", "ItemList", _box(ACCENT.darkened(0.4), ACCENT, 3, 1))
	t.set_stylebox("panel", "PopupMenu", _box(PANEL_2, BORDER, 5, 1, 4, 4))
	t.set_stylebox("panel", "AcceptDialog", _box(PANEL, BORDER, 6, 1, 12, 12))
	t.set_constant("separation", "VBoxContainer", 6)
	t.set_constant("separation", "HBoxContainer", 6)
	t.set_constant("h_separation", "GridContainer", 10)
	t.set_constant("v_separation", "GridContainer", 3)
	_theme = t
	return t


static func _box(bg: Color, border: Color, radius: int, bw: int, mx: int = 6, my: int = 4, top_only: bool = false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_corner_radius_all(radius)
	if top_only:
		s.border_width_top = 2
	else:
		s.set_border_width_all(bw)
	s.content_margin_left = mx
	s.content_margin_right = mx
	s.content_margin_top = my
	s.content_margin_bottom = my
	return s


# --- Builders -------------------------------------------------------------------

static func label(text: String, color: Color = TEXT, size: int = 13) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	return l


static func heading(text: String) -> Label:
	var l := label(text.to_upper(), MUTED, 11)
	l.add_theme_constant_override("line_spacing", 0)
	return l


static func button(text: String, on_press: Callable, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(on_press)
	return b


static func toggle(text: String, on_toggle: Callable, initial: bool = false) -> CheckButton:
	var b := CheckButton.new()
	b.text = text
	b.button_pressed = initial
	b.focus_mode = Control.FOCUS_NONE
	b.toggled.connect(on_toggle)
	return b


static func hbox(children: Array = []) -> HBoxContainer:
	var h := HBoxContainer.new()
	for c in children:
		h.add_child(c)
	return h


static func vbox(children: Array = []) -> VBoxContainer:
	var v := VBoxContainer.new()
	for c in children:
		v.add_child(c)
	return v


static func spin(min_v: float, max_v: float, step: float, value: float, suffix: String = "") -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	s.suffix = suffix
	s.custom_minimum_size.x = 110
	return s


static func options(items: Array, selected: int = 0) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	o.select(selected)
	o.focus_mode = Control.FOCUS_NONE
	return o


static func scroll(child: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s


static func card(child: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(PANEL_2, BORDER, 6, 1, 10, 8))
	p.add_child(child)
	return p


static func fmt_time(sec: float) -> String:
	if sec < 0.0:
		return "—"
	if sec < 60.0:
		return "%.2f s" % sec
	var s: int = int(sec)
	return "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]
