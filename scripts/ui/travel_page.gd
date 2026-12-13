class_name TravelPage
extends VBoxContainer
## The journal's Travel tab (Phase 21): the distance travelled, split into walking, running and
## swimming, the farthest point reached from home, the next milestone, the days on the trail,
## and the biomes, animals, island treasures and landmarks found so far. Built in code;
## [method refresh] fills it.

var _rows: Dictionary[StringName, Label] = {}


func _init() -> void:
	name = "TravelPage"
	add_theme_constant_override(&"separation", 10)
	_row(&"travelled", 26)
	_row(&"modes", 16).modulate = Color(0.85, 0.92, 0.75)
	_row(&"farthest", 22)
	_row(&"next", 16)
	_row(&"days", 20)
	_row(&"biomes", 20)
	_row(&"animals", 20)
	_row(&"islands", 20)
	_row(&"landmarks", 20)


## Fills the page from [param trip] (may be null), [param journal] (may be null),
## [param entries] (the journal's animals), [param biome_count] (biomes in the world) and
## [param game_minutes] (the game clock).
func refresh(
	trip: TravelLog,
	journal: AnimalJournal,
	entries: JournalSettings,
	biome_count: int,
	game_minutes: float
) -> void:
	var walk := trip.metres(TravelLog.Mode.WALK) if trip != null else 0.0
	var run := trip.metres(TravelLog.Mode.RUN) if trip != null else 0.0
	var swim := trip.metres(TravelLog.Mode.SWIM) if trip != null else 0.0
	_rows[&"travelled"].text = "Travelled: %s" % distance_text(walk + run + swim)
	_rows[&"modes"].text = (
		"Walking %s · Running %s · Swimming %s"
		% [distance_text(walk), distance_text(run), distance_text(swim)]
	)
	var farthest := trip.farthest_metres() if trip != null else 0.0
	_rows[&"farthest"].text = "Farthest from home: %s" % distance_text(farthest)
	if trip != null:
		_rows[&"next"].text = (
			"Next milestones: %s travelled · %s from home"
			% [
				distance_text(trip.next_milestone(TravelLog.TRAVELLED) * 1000.0),
				distance_text(trip.next_milestone(TravelLog.FARTHEST) * 1000.0),
			]
		)
	else:
		_rows[&"next"].text = ""
	var day := floori(maxf(game_minutes, 0.0) / GameState.DAY_MINUTES) + 1
	_rows[&"days"].text = "Day on the trail: %d" % day
	var visited := journal.visited_count() if journal != null else 0
	_rows[&"biomes"].text = "Biomes visited: %d / %d" % [visited, biome_count]
	var met := journal.seen_count() if journal != null else 0
	_rows[&"animals"].text = "Animals met: %d / %d" % [met, entries.entries.size()]
	var found := journal.island_count() if journal != null else 0
	_rows[&"islands"].text = "Island treasures found: %d" % found
	var marks := journal.landmark_count() if journal != null else 0
	_rows[&"landmarks"].text = "Landmarks found: %d" % marks


## Text of row [param id] (travelled, modes, farthest, next, days, biomes, animals, islands,
## landmarks).
func row_text(id: StringName) -> String:
	return _rows[id].text


## [param metres] as "850 m" below a kilometre, else "12.4 km".
static func distance_text(metres: float) -> String:
	if metres < 1000.0:
		return "%d m" % roundi(metres)
	return "%.1f km" % (metres / 1000.0)


func _row(id: StringName, size: int) -> Label:
	var label := MenuStyle.label("", size, String(id).capitalize())
	_rows[id] = label
	add_child(label)
	return label
