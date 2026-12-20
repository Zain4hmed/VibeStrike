extends RefCounted

const GOLD := Color("#ffc675")
const MINT := Color("#76e2bc")
const INK := Color("#101922ed")

static func panel(accent:Color, fill:=INK) -> StyleBoxFlat:
    var box := StyleBoxFlat.new()
    box.bg_color = fill
    box.border_color = accent
    box.border_width_left = 4
    box.set_corner_radius_all(4)
    box.content_margin_left = 16
    box.content_margin_right = 16
    box.content_margin_top = 6
    box.content_margin_bottom = 6
    return box

static func button(control:Button) -> void:
    control.add_theme_stylebox_override("normal", panel(GOLD))
    for state in ["hover","focus","pressed"]:
        control.add_theme_stylebox_override(state, panel(GOLD,Color("#433320")))
    control.add_theme_color_override("font_color", GOLD)
    control.add_theme_color_override("font_focus_color", Color.WHITE)
