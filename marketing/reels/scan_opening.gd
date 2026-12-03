extends SceneTree
## Lists, for candidate levels, the solver's plan with the events each move
## makes (pickup, drop, mechanism, fell...), to pick the Play video's opening
## shot: a pickup and a drop within the first few moves.
##   godot --headless --path . -s res://marketing/reels/scan_opening.gd

const CANDIDATES: Array[String] = [
	"res://levels/world_1/level_2.json", "res://levels/world_1/level_5.json",
	"res://levels/world_1/level_12.json", "res://levels/world_1/level_21.json",
	"res://levels/world_2/level_1.json", "res://levels/world_2/level_3.json",
	"res://levels/world_5/level_3.json", "res://levels/world_5/level_10.json",
	"res://levels/world_6/level_5.json", "res://levels/world_6/level_2.json",
]
const NAMES := ["PICKUP", "DROP", "EXIT", "DONE", "MECH", "CARRIED", "PARCEL", "FELL"]


func _initialize() -> void:
	for path: String in CANDIDATES:
		var data: LevelData = LevelLoader.load_file(path)
		var state := LevelState.new(data)
		var solver := Solver.new(data)
		var plan: Array[Dictionary] = solver.solve(state.snapshot())
		var line: PackedStringArray = []
		for k in plan.size():
			var events: Array = Solver.apply_to(state, plan[k], true)
			var tags: PackedStringArray = []
			for e: Dictionary in events:
				tags.append(NAMES[e.get("event", 0)])
			line.append("%d:%s[%s]" % [k + 1, ["STEP", "SLIDE", "TURN"][plan[k]["action"]] if plan[k]["action"] < 3 else str(plan[k]["action"]), ",".join(tags)])
		print("%s | %s | %d moves | %s" % [path.get_file(), data.name, plan.size(), "  ".join(line)])
	quit()
