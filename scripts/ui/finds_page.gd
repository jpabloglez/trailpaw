class_name FindsPage
extends VBoxContainer
## The journal's Finds tab (Phase 21): how many kinds of finds were picked up, then a row per
## biome with its kinds — "Pine cone ×3" once found, "???" (or "??? · rare") before. A kind of
## several biomes shows in each. Built in code; [method refresh] fills it.

var _counter: Label
var _rows: VBoxContainer
var _lines: Dictionary[StringName, Label] = {}  # biome id → its kinds line


func _init() -> void:
	name = "FindsPage"
	add_theme_constant_override(&"separation", 10)
	_counter = MenuStyle.label("", 22, "Counter")
	add_child(_counter)
	_rows = VBoxContainer.new()
	_rows.name = "Rows"
	_rows.add_theme_constant_override(&"separation", 6)
	add_child(_rows)


## Fills the page from [param settings] (the kinds), [param collection] (may be null) and
## [param table] (the biomes, in order; may be null).
func refresh(settings: FindSettings, collection: FindCollection, table: BiomeTable) -> void:
	if settings == null:
		return
	var found := collection.kind_count() if collection != null else 0
	_counter.text = "%d / %d kinds of finds" % [found, settings.kinds.size()]
	if table == null:
		return
	for biome in table.biomes:
		var kinds := settings.kinds_for(biome.id)
		if kinds.is_empty():
			continue
		if not _lines.has(biome.id):
			_add_row(biome)
		var parts := PackedStringArray()
		for kind in kinds:
			var count := collection.count(kind.id) if collection != null else 0
			if count > 0:
				parts.append("%s ×%d" % [kind.display_name, count])
			else:
				parts.append("??? · rare" if kind.is_rare() else "???")
		_lines[biome.id].text = "   ·   ".join(parts)


## The kinds line of biome [param biome_id] (empty when it has no row).
func line_text(biome_id: StringName) -> String:
	return _lines[biome_id].text if _lines.has(biome_id) else ""


## The counter line.
func counter_text() -> String:
	return _counter.text


func _add_row(biome: BiomeDefinition) -> void:
	var title := MenuStyle.label(biome.display_name, 20, "Biome_%s" % biome.id)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.modulate = biome.ground_color_a.lightened(0.4)
	_rows.add_child(title)
	var line := MenuStyle.label("", 16, "Kinds_%s" % biome.id)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_rows.add_child(line)
	_lines[biome.id] = line
