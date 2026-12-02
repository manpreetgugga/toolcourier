class_name Achievements
extends RefCounted
## The game's Play Games achievements, each worked out from the saved
## progress alone (see Progress) and the levels there are (see LevelCatalog),
## so a player with progress from before Play Games gets their credit the
## first time they sign in, and every earned one can be sent again at each
## sign-in. Nothing here looks at [member Settings.explore]: PlayGames sends
## nothing while it is on.
##
## The ids are Play Console's, kept in docs/play-games/achievement-ids.csv
## too (tools/test_games.gd checks the two agree).

## [name, Play Games id, rule, amount], in Play Console's order. Rules:
## &"levels": that many levels finished; &"three_stars": that many levels
## with three stars; &"stars": that many stars in all; &"round": every level
## of world <amount> finished; &"perfect": three stars on every level of
## world <amount>.
const ALL: Array = [
	["First Delivery", "CgkItZKdl9IaEAIQFg", &"levels", 1],
	["On the Round", "CgkItZKdl9IaEAIQEw", &"levels", 25],
	["Regular Route", "CgkItZKdl9IaEAIQCg", &"levels", 100],
	["Seasoned Courier", "CgkItZKdl9IaEAIQFA", &"levels", 250],
	["Postmaster", "CgkItZKdl9IaEAIQBg", &"levels", 400],
	["First Class", "CgkItZKdl9IaEAIQEA", &"three_stars", 1],
	["Star Stamps", "CgkItZKdl9IaEAIQBw", &"stars", 150],
	["Sack of Stars", "CgkItZKdl9IaEAIQGg", &"stars", 500],
	["Special Delivery", "CgkItZKdl9IaEAIQCw", &"stars", 1000],
	["Meadow Round", "CgkItZKdl9IaEAIQBQ", &"round", 1],
	["Harbour Round", "CgkItZKdl9IaEAIQFw", &"round", 2],
	["Old Town Round", "CgkItZKdl9IaEAIQGA", &"round", 3],
	["Orchard Round", "CgkItZKdl9IaEAIQGQ", &"round", 4],
	["Blossom Valley Round", "CgkItZKdl9IaEAIQCA", &"round", 5],
	["Sunflower Fields Round", "CgkItZKdl9IaEAIQEQ", &"round", 6],
	["Frost Peaks Round", "CgkItZKdl9IaEAIQFQ", &"round", 7],
	["Perfect Meadow", "CgkItZKdl9IaEAIQDA", &"perfect", 1],
	["Perfect Harbour", "CgkItZKdl9IaEAIQCQ", &"perfect", 2],
	["Perfect Old Town", "CgkItZKdl9IaEAIQEg", &"perfect", 3],
	["Perfect Orchard", "CgkItZKdl9IaEAIQDg", &"perfect", 4],
	["Perfect Blossom Valley", "CgkItZKdl9IaEAIQGw", &"perfect", 5],
	["Perfect Sunflower Fields", "CgkItZKdl9IaEAIQDw", &"perfect", 6],
	["Perfect Frost Peaks", "CgkItZKdl9IaEAIQDQ", &"perfect", 7],
]
## Worlds whose two achievements Play Games keeps hidden until the world
## opens (see [method to_reveal]).
const HIDDEN_WORLDS: Array[int] = [5, 6, 7]


## The ids of every achievement the saved progress has earned.
static func earned() -> Array[String]:
	var tally: Dictionary = _tally()
	var ids: Array[String] = []
	for achievement: Array in ALL:
		if _met(achievement[2], achievement[3], tally):
			ids.append(achievement[1])
	return ids


## The ids of the hidden achievements to show on Play Games: those of the
## worlds in [constant HIDDEN_WORLDS] that are open, not yet earned (earning
## one shows it anyway).
static func to_reveal() -> Array[String]:
	var tally: Dictionary = _tally()
	var ids: Array[String] = []
	for achievement: Array in ALL:
		if achievement[2] in [&"round", &"perfect"] and int(achievement[3]) in HIDDEN_WORLDS \
				and world_open(achievement[3]) and not _met(achievement[2], achievement[3], tally):
			ids.append(achievement[1])
	return ids


## Whether world [param world]'s first level can be played as the game opens
## it, leaving the explore switch out: the level before it finished and the
## stars it asks for (or one of its levels already finished). A world with no
## levels never opens.
static func world_open(world: int) -> bool:
	var paths: Array[String] = LevelCatalog.levels(world)
	if paths.is_empty():
		return false
	for path: String in paths:
		if not Progress.best(Progress.level_id(path)).is_empty():
			return true
	var order: Array[String] = LevelCatalog.all()
	var first: int = order.find(paths[0])
	if first <= 0:
		return true
	return not Progress.best(Progress.level_id(order[first - 1])).is_empty() \
		and Progress.total_stars() >= LevelCatalog.stars_needed(world)


## The id of the achievement called [param achievement_name], or "".
static func id_of(achievement_name: String) -> String:
	for achievement: Array in ALL:
		if achievement[0] == achievement_name:
			return achievement[1]
	return ""


## What the rules count, over the levels there are (a saved level that is
## no longer in the game counts for nothing): "levels" finished,
## "three_stars", "stars", and per world "finished", "perfect" and "size".
static func _tally() -> Dictionary:
	var tally: Dictionary = {"levels": 0, "three_stars": 0, "stars": 0, "worlds": {}}
	for world: int in LevelCatalog.worlds():
		var counts: Dictionary = {"size": 0, "finished": 0, "perfect": 0}
		for path: String in LevelCatalog.levels(world):
			counts["size"] += 1
			var best: Dictionary = Progress.best(Progress.level_id(path))
			if best.is_empty():
				continue
			var stars: int = int(best["stars"])
			counts["finished"] += 1
			tally["levels"] += 1
			tally["stars"] += stars
			if stars >= 3:
				counts["perfect"] += 1
				tally["three_stars"] += 1
		tally["worlds"][world] = counts
	return tally


static func _met(rule: StringName, amount: int, tally: Dictionary) -> bool:
	match rule:
		&"levels", &"three_stars", &"stars":
			return int(tally[String(rule)]) >= amount
		&"round", &"perfect":
			var counts: Dictionary = tally["worlds"].get(amount, {})
			var key: String = "finished" if rule == &"round" else "perfect"
			return int(counts.get("size", 0)) > 0 and counts[key] == counts["size"]
	return false
