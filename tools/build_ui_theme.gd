extends SceneTree

# ==================================================
# UI THEME BUILDER
#
# Generates Resources/UI/ui_theme.tres from
# UIStyle.build_theme(), so the palette has exactly
# one home and the editor sees the same values the
# runtime does.
#
#   godot --headless --path <project> \
#     --script res://tools/build_ui_theme.gd
#
# Always quits: _initialize() is the only entry point
# and the exit code is whatever _run() returns, so a
# failure can't leave the process spinning on the
# project's autoloads (the MCP bridges run a polling
# loop and never stop on their own).
# ==================================================

const OUTPUT := "res://Resources/UI/ui_theme.tres"


func _initialize() -> void:
	quit(_run())


func _run() -> int:
	var ui_style := load("res://Scripts/UI/ui_style.gd")
	if ui_style == null:
		push_error("UI STYLE: could not load res://Scripts/UI/ui_style.gd")
		return 1

	if not ui_style.has_method("build_theme"):
		push_error("UI STYLE: build_theme() not found — is it static?")
		return 1

	var theme: Theme = ui_style.build_theme()
	if theme == null:
		push_error("UI STYLE: build_theme() returned null")
		return 1

	# ResourceSaver will not create the folder.
	var dir := DirAccess.open("res://")
	if dir == null:
		push_error("UI THEME: cannot open res://")
		return 1
	if not dir.dir_exists("Resources/UI"):
		dir.make_dir_recursive("Resources/UI")

	var err := ResourceSaver.save(theme, OUTPUT)
	if err != OK:
		push_error("UI THEME: save failed with error %d" % err)
		return 1

	# Read it straight back: proves the file loads and lets the
	# log double as a record of the exact serialized keys.
	var reloaded := load(OUTPUT)
	if reloaded == null or not (reloaded is Theme):
		push_error("UI THEME: %s did not reload as a Theme" % OUTPUT)
		return 1

	var check := reloaded as Theme
	if not check.has_color("font_color", "PromptText"):
		push_error("UI THEME: PromptText variation missing")
		return 1
	# Compare against the palette itself, not a copied literal: the
	# whole point of this script is that UIStyle is the only source.
	if check.get_color("font_color", "PromptText") != ui_style.IVORY:
		push_error("UI THEME: PromptText color did not round-trip")
		return 1
	if not check.has_color("font_color", "Button"):
		push_error("UI THEME: Button colors missing")
		return 1
	if not check.has_stylebox("panel", "Panel"):
		push_error("UI THEME: Panel stylebox missing")
		return 1

	print("UI THEME: wrote %s" % OUTPUT)
	print("UI THEME: default font size = %d" % check.default_font_size)
	print("UI THEME: PromptText font size = %d" % check.get_font_size("font_size", "PromptText"))
	print("UI THEME: OK")

	var f := FileAccess.open(OUTPUT, FileAccess.READ)
	if f != null:
		print("---- serialized theme (first 60 lines) ----")
		var text := f.get_as_text()
		f.close()
		var lines := text.split("\n")
		for i in mini(60, lines.size()):
			print(lines[i])

	return 0
