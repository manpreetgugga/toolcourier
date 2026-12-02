extends SceneTree
## Scripted check of Play Games (see PlayGames and Achievements), with a
## stand-in answering for the TinyCourierGames Android plugin: the
## achievement ids against docs/play-games/achievement-ids.csv; every
## milestone one short of and at its amount; the hidden worlds revealed as
## they open, whatever the explore switch says; the cloud copy's format
## (round trip, none, newer, damaged, and older ones moved to today's
## levels); the level-by-level merge (never lowers, same either way round,
## twice is once, reads the save before writing it); and the whole session
## with the stand-in: a phone with progress meeting an empty cloud, a cloud
## ahead of the phone, another phone writing in between, a newer cloud copy
## left alone, a damaged one replaced, a failed read, no answer at all, the
## explore switch pausing everything, and the achievements button signing
## in first. Then the screens, driven through the touch path: Settings' Play
## Games row signed out, signed in and paused, the trophy on the world
## select, the main menu catching up when progress comes back from the
## cloud, and neither row nor trophy without the plugin. Prints PASS/FAIL
## per check, saves screenshots, and exits with status 1 on any failure.
## Needs a renderer.
##
##   godot --path . --resolution 405x720 -s res://tools/test_games.gd -- --out=<folder for screenshots>

const SETTINGS := "user://test_games_settings.json"
const SAVE := "user://test_games_progress.json"
const IDS_CSV := "res://docs/play-games/achievement-ids.csv"
const METADATA_CSV := "res://docs/play-games/achievements/AchievementsMetadata.csv"

var _failures: int = 0
var _restored: Array[int] = []
var _viewport: SubViewport
var _out_dir: String = "user://test_games"


## Answers for the TinyCourierGames plugin: keeps what it was asked, and
## answers cloud reads and writes when told to, against [member cloud].
class StandIn:
	extends RefCounted

	signal signed_in(ok: bool)
	signal cloud_loaded(ok: bool, text: String)
	signal cloud_saved(ok: bool, changed: bool, text: String)
	signal show_failed

	## Every call, in order: [name, arguments...].
	var calls: Array = []
	## The saved game on Google's side ("" for none).
	var cloud: String = ""
	## Cloud reads and writes waiting for an answer.
	var pending: Array = []
	## Whether reads succeed.
	var load_ok: bool = true
	## Copies another phone writes, one before each write is answered.
	var other_writes: Array[String] = []

	func start() -> void:
		calls.append(["start"])

	func sign_in() -> void:
		calls.append(["sign_in"])

	func show_achievements() -> void:
		calls.append(["show_achievements"])

	func unlock(ids: PackedStringArray) -> void:
		calls.append(["unlock", ids])

	func reveal(ids: PackedStringArray) -> void:
		calls.append(["reveal", ids])

	func cloud_load() -> void:
		calls.append(["cloud_load"])
		pending.append(["load"])

	func cloud_save(code: String, about: String, expect: String) -> void:
		calls.append(["cloud_save", code, about, expect])
		pending.append(["save", code, expect])

	## Answers every waiting read and write, and those they lead to, the
	## way the plugin does: a write goes through only over the copy it names,
	## or none.
	func flush() -> void:
		while not pending.is_empty():
			var question: Array = pending.pop_front()
			if question[0] == "load":
				cloud_loaded.emit(load_ok, cloud if load_ok else "")
				continue
			if not other_writes.is_empty():
				cloud = other_writes.pop_front()
			var now: String = PlayGames.check_of(cloud)
			if now.is_empty() or now == question[2] or now == PlayGames.check_of(question[1]):
				cloud = question[1]
				cloud_saved.emit(true, false, "")
			else:
				cloud_saved.emit(true, true, cloud)

	func count(call_name: String) -> int:
		return calls.filter(func(entry: Array) -> bool: return entry[0] == call_name).size()

	func last(call_name: String) -> Array:
		for i in range(calls.size() - 1, -1, -1):
			if calls[i][0] == call_name:
				return calls[i]
		return []

	## Every id handed to unlock() (or reveal()).
	func ids(call_name: String) -> Array[String]:
		var all: Array[String] = []
		for entry: Array in calls:
			if entry[0] == call_name:
				all.append_array(entry[1])
		return all


func _initialize() -> void:
	Settings.use_file(SETTINGS)
	Progress.use_file(SAVE)
	PlayGames.events.restored.connect(func(stars: int) -> void: _restored.append(stars))
	# No ads or store page from the menu.
	Ads.enabled = false
	Rating.dry_run = true
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
	_out_dir = ProjectSettings.globalize_path(_out_dir) if _out_dir.begins_with("user://") \
		else _out_dir if _out_dir.is_absolute_path() else ProjectSettings.globalize_path("res://").path_join(_out_dir)
	_run()


func _run() -> void:
	await process_frame
	_check_fnv()
	_check_ids()
	_check_milestones()
	_check_reveal()
	_check_codes()
	_check_merge()
	await _check_sessions()
	await _check_screens()
	PlayGames.use_provider(null)
	if _failures == 0:
		print("All checks passed")
	else:
		print("%d check(s) failed" % _failures)
	quit(1 if _failures > 0 else 0)


## The check is 32-bit FNV-1a, as No Paddle's.
func _check_fnv() -> void:
	_check(PlayGames._fnv1a("") == "811c9dc5" and PlayGames._fnv1a("a") == "e40c292c"
		and PlayGames._fnv1a("foobar") == "bf9cf968", "the check is FNV-1a (known values)")


func _check_ids() -> void:
	var rows: PackedStringArray = FileAccess.get_file_as_string(IDS_CSV).strip_edges().split("\n")
	var metadata: PackedStringArray = FileAccess.get_file_as_string(METADATA_CSV).strip_edges().split("\n")
	_check(rows.size() == Achievements.ALL.size() and metadata.size() == Achievements.ALL.size(),
		"%d achievements in the game, %d ids from Play Console, %d imported"
		% [Achievements.ALL.size(), rows.size(), metadata.size()])
	var wrong: Array[String] = []
	var seen: Dictionary = {}
	var hidden_wrong: Array[String] = []
	for i in mini(rows.size(), Achievements.ALL.size()):
		var row: PackedStringArray = rows[i].strip_edges().split(",")
		var achievement: Array = Achievements.ALL[i]
		if row[0] != achievement[0] or row[1] != achievement[1]:
			wrong.append(achievement[0])
		seen[achievement[1]] = true
		var hidden: bool = metadata[i].split(",")[4] == "Hidden"
		var meant: bool = achievement[2] in [&"round", &"perfect"] and int(achievement[3]) in Achievements.HIDDEN_WORLDS
		if metadata[i].split(",")[0] != achievement[0] or hidden != meant:
			hidden_wrong.append(achievement[0])
	_check(wrong.is_empty() and seen.size() == Achievements.ALL.size(),
		"every id is Play Console's, in its order, none twice (wrong: %s)" % [wrong])
	_check(hidden_wrong.is_empty(), "hidden on Play Games are exactly worlds 5-7's (wrong: %s)" % [hidden_wrong])
	_check(Achievements.id_of("Postmaster") == "CgkItZKdl9IaEAIQBg", "Postmaster's id by name")


## Every rule one short of its amount and at it.
func _check_milestones() -> void:
	var order: Array[String] = _ids_in_order()
	for achievement: Array in Achievements.ALL:
		var rule: StringName = achievement[2]
		var amount: int = achievement[3]
		var short: Dictionary = {}
		var enough: Dictionary = {}
		match rule:
			&"levels":
				short = _finished(order.slice(0, amount - 1), 1)
				enough = _finished(order.slice(0, amount), 1)
			&"three_stars":
				short = _finished(order.slice(0, 3), 2)
				enough = _finished(order.slice(0, amount), 3)
			&"stars":
				short = _stars(order, amount - 1)
				enough = _stars(order, amount)
			&"round":
				var world: Array[String] = _ids_of(amount)
				short = _finished(world.slice(0, world.size() - 1), 3)
				enough = _finished(world, 1)
			&"perfect":
				var world: Array[String] = _ids_of(amount)
				enough = _finished(world, 3)
				short = enough.duplicate(true)
				short[world[world.size() / 2]] = {"stars": 2, "moves": 9}
		_use(short)
		var before: bool = achievement[1] in Achievements.earned()
		_use(enough)
		var after: bool = achievement[1] in Achievements.earned()
		_check(not before and after, "%s: not at %s, earned at %s" % [achievement[0], _amount(rule, amount, -1),
			_amount(rule, amount, 0)])
	_use({"world_9/level_1": {"stars": 3, "moves": 4}, "world_1/level_999": {"stars": 3, "moves": 4}})
	_check(Achievements.earned().is_empty(), "a saved level that isn't in the game counts for nothing")
	_check(not Achievements._met(&"round", 99, Achievements._tally())
		and not Achievements._met(&"perfect", 99, Achievements._tally()) and not Achievements.world_open(99),
		"a world with no levels is never finished, perfect or open")
	_use(_finished(order, 3))
	_check(Achievements.earned().size() == Achievements.ALL.size(),
		"every level with three stars earns all %d" % Achievements.ALL.size())


func _check_reveal() -> void:
	var worlds_1_to_4: Array[String] = []
	for world in [1, 2, 3, 4]:
		worlds_1_to_4.append_array(_ids_of(world))
	_use({})
	_check(Achievements.to_reveal().is_empty(), "a new player has no hidden achievement shown")
	_use(_finished(worlds_1_to_4, 1))
	_check(Achievements.to_reveal().is_empty(),
		"Orchard finished but %d stars short of Blossom Valley's %d: still hidden"
		% [LevelCatalog.stars_needed(5) - Progress.total_stars(), LevelCatalog.stars_needed(5)])
	_use(_finished(worlds_1_to_4, 3))
	var world_5: Array[String] = [Achievements.id_of("Blossom Valley Round"), Achievements.id_of("Perfect Blossom Valley")]
	_check(Achievements.to_reveal() == world_5, "with the stars too, Blossom Valley's two are shown, not later worlds'")
	var with_world_6: Dictionary = _finished(worlds_1_to_4, 3)
	with_world_6[_ids_of(6)[4]] = {"stars": 1, "moves": 30}
	_use(with_world_6)
	_check(Achievements.to_reveal().size() == 4 and Achievements.id_of("Sunflower Fields Round") in Achievements.to_reveal(),
		"a level of Sunflower Fields already finished shows its two as well")
	var round_5: Dictionary = _finished(worlds_1_to_4, 3)
	round_5.merge(_finished(_ids_of(5), 2))
	_use(round_5)
	_check(Achievements.id_of("Perfect Blossom Valley") in Achievements.to_reveal()
		and not Achievements.id_of("Blossom Valley Round") in Achievements.to_reveal()
		and Achievements.id_of("Sunflower Fields Round") in Achievements.to_reveal(),
		"an earned one isn't sent to be shown (earning shows it); Blossom Valley finished opens Sunflower Fields")
	Settings.set_value(&"explore", true)
	_use(_finished(worlds_1_to_4, 1))
	_check(Achievements.to_reveal().is_empty() and not Achievements.world_open(5),
		"the explore switch opens nothing here")
	Settings.set_value(&"explore", false)


func _check_codes() -> void:
	var levels: Dictionary = _finished(_ids_of(1).slice(0, 12), 3)
	levels["world_2/level_3"] = {"stars": 1, "moves": 41}
	var code: String = PlayGames.cloud_code(levels)
	var copy: Dictionary = PlayGames.read_code(code)
	_check(copy["kind"] == &"ok" and copy["version"] == Progress.VERSION and copy["levels"] == levels,
		"a cloud copy reads back as it was (%d characters for %d levels)" % [code.length(), levels.size()])
	var backwards: Dictionary = {}
	var keys: Array = levels.keys()
	keys.reverse()
	for id: String in keys:
		backwards[id] = levels[id]
	_check(PlayGames.cloud_code(backwards) == code, "the same levels make the same copy, whatever their order")
	_check(code.begins_with("TC1.") and code.count(".") == 2 and PlayGames.check_of(code) == code.get_slice(".", 2),
		"the copy is TC1.<body>.<check>")
	var everything: String = PlayGames.cloud_code(_finished(_ids_in_order(), 3))
	_check(everything.length() < 100000, "all %d levels make a %d-character copy" % [_ids_in_order().size(), everything.length()])
	_check(PlayGames.read_code("")["kind"] == &"none" and PlayGames.read_code("  \n")["kind"] == &"none"
		and PlayGames.check_of("") == "", "nothing there is no copy")
	_check(PlayGames.read_code("TC2.abc.def")["kind"] == &"held", "a TC2 copy is from a newer game: left alone")
	_check(PlayGames.read_code(_code_for({"version": Progress.VERSION + 1, "levels": levels}))["kind"] == &"held",
		"a TC1 copy of save version %d is from a newer game: left alone" % (Progress.VERSION + 1))
	var body: String = code.get_slice(".", 1)
	var flipped: String = "TC1." + body.substr(0, 20) + ("A" if body[20] != "A" else "B") + body.substr(21) + "." + code.get_slice(".", 2)
	var damaged: Array[String] = [flipped, "hello", "TC1.abc", "TC1..", "TC0.x.y", "{\"levels\": {}}",
		_code_for({"levels": levels}), _code_for({"version": 0, "levels": levels}), _code_for({"version": 4, "levels": [1]})]
	var not_damaged: Array[String] = []
	for text: String in damaged:
		if PlayGames.read_code(text)["kind"] != &"damaged":
			not_damaged.append(text.left(24))
	_check(not_damaged.is_empty(), "a copy that fails its check or makes no sense is damaged (%d kinds; not: %s)"
		% [damaged.size(), not_damaged])
	var v3: Dictionary = PlayGames.read_code(_code_for({"version": 3, "levels": {
		"world_4/level_2": {"stars": 3, "moves": 20}, "world_4/level_11": {"stars": 2, "moves": 30},
		"world_1/level_2": {"stars": 1, "moves": 9}}}))
	_check(v3["kind"] == &"ok" and v3["levels"] == {"world_4/level_19": {"stars": 3, "moves": 20},
		"world_4/level_2": {"stars": 2, "moves": 30}, "world_1/level_2": {"stars": 1, "moves": 9}},
		"a copy from 1.2.3 (save version 3) has Orchard's moved levels where they are now: %s" % [v3.get("levels")])
	var v1: Dictionary = PlayGames.read_code(_code_for({"version": 1, "levels": {
		"world_1/level_2": {"stars": 3, "moves": 7}, "world_5/level_1": {"stars": 2, "moves": 9},
		"world_6/level_3": {"stars": 1, "moves": 9}}}))
	_check(v1["kind"] == &"ok" and v1["levels"] == {"world_1/level_4": {"stars": 3, "moves": 7},
		"world_5/level_3": {"stars": 1, "moves": 9}},
		"a copy of save version 1 moves world 1 and drops the old Frost Peaks: %s" % [v1.get("levels")])
	var clamped: Dictionary = PlayGames.read_code(_code_for({"version": 4, "levels": {
		"world_1/level_1": {"stars": 7, "moves": 5.0}, "world_1/level_2": {"stars": "3", "moves": 5},
		"world_1/level_3": "x"}}))
	_check(clamped["levels"] == {"world_1/level_1": {"stars": 3, "moves": 5}},
		"stars over three are three, and entries that make no sense are dropped")


func _check_merge() -> void:
	_use({"world_1/level_1": {"stars": 3, "moves": 10}, "world_1/level_2": {"stars": 2, "moves": 8}})
	var improved: int = Progress.merge({"world_1/level_1": {"stars": 2, "moves": 5},
		"world_1/level_2": {"stars": 2, "moves": 9}})
	_check(improved == 0 and Progress.best("world_1/level_1") == {"stars": 3, "moves": 10}
		and Progress.best("world_1/level_2") == {"stars": 2, "moves": 8},
		"fewer stars, or as many in more moves, change nothing")
	improved = Progress.merge({"world_1/level_1": {"stars": 3, "moves": 9}, "world_1/level_2": {"stars": 3, "moves": 30},
		"world_1/level_3": {"stars": 1, "moves": 12}})
	_check(improved == 3 and Progress.best("world_1/level_1") == {"stars": 3, "moves": 9}
		and Progress.best("world_1/level_2") == {"stars": 3, "moves": 30} and Progress.best("world_1/level_3").size() == 2,
		"more stars, or as many in fewer moves, or a level not finished here, are taken")
	_check(Progress.merge(Progress.all_bests()) == 0, "merging the same again changes nothing")
	var a: Dictionary = {"world_1/level_1": {"stars": 3, "moves": 10}, "world_1/level_2": {"stars": 1, "moves": 4},
		"world_2/level_1": {"stars": 2, "moves": 20}}
	var b: Dictionary = {"world_1/level_1": {"stars": 3, "moves": 8}, "world_1/level_2": {"stars": 2, "moves": 9},
		"world_3/level_1": {"stars": 3, "moves": 11}}
	_use(a)
	Progress.merge(b)
	var a_then_b: Dictionary = Progress.all_bests()
	_use(b)
	Progress.merge(a)
	_check(Progress.all_bests() == a_then_b and a_then_b.size() == 4, "a into b is b into a")
	_use(a)
	Progress._resume = {"level": "world_1/level_5", "fingerprint": "x", "history": [], "state": {}}
	Progress.merge(b)
	_check(Progress._resume.get("level") == "world_1/level_5", "the game in progress is left alone")
	# A merge as the first thing after launch reads the save before writing it.
	_use(a)
	Progress._loaded = false
	Progress._levels = {}
	Progress.merge({"world_3/level_1": {"stars": 3, "moves": 11}})
	Progress._loaded = false
	Progress._levels = {}
	_check(Progress.all_bests().size() == 4 and Progress.best("world_2/level_1") == {"stars": 2, "moves": 20},
		"merging first thing after launch keeps what was saved")


func _check_sessions() -> void:
	PlayGames.use_provider(null)
	PlayGames.start()
	PlayGames.level_finished()
	PlayGames.app_paused()
	PlayGames.show_achievements()
	_check(not PlayGames.is_supported() and not PlayGames.is_signed_in(), "without the plugin there is no Play Games")

	# A phone with progress from before Play Games meets an empty cloud.
	var local: Dictionary = _finished(_ids_of(1).slice(0, 30), 3)
	local.merge(_finished(_ids_of(1).slice(30, 40), 2))
	_use(local)
	var stand := _session()
	_check(stand.count("start") == 1 and stand.count("cloud_load") == 0, "Play Games starts, waiting for its sign-in")
	stand.signed_in.emit(true)
	_check(PlayGames.is_signed_in() and stand.ids("unlock") == Achievements.earned()
		and Achievements.id_of("On the Round") in stand.ids("unlock"),
		"signed in: every achievement the old progress earned is sent (%d)" % stand.ids("unlock").size())
	_check(stand.count("cloud_load") == 1 and stand.count("cloud_save") == 0, "then the cloud copy is read first")
	stand.flush()
	var saved: Array = stand.last("cloud_save")
	_check(stand.count("cloud_save") == 1 and saved[3] == "" and PlayGames.read_code(stand.cloud)["levels"] == local
		and Progress.all_bests() == local and _restored.is_empty(),
		"an empty cloud gets the phone's 40 levels as they are; the phone keeps them (%s)" % saved[2])
	PlayGames.app_paused()
	PlayGames.level_finished()
	_check(stand.count("cloud_save") == 1 and stand.count("unlock") == 1, "nothing new: nothing sent again")
	Progress.record("world_1/level_41", 12, 3)
	PlayGames.level_finished()
	_check(stand.count("unlock") == 1 and stand.count("cloud_save") == 1,
		"a finish that earns nothing new unlocks nothing, and waits %d s to be written" % (PlayGames.CLOUD_GAP_MSEC / 1000))
	PlayGames.app_paused()
	stand.flush()
	_check(stand.count("cloud_save") == 2 and stand.last("cloud_save")[3] == PlayGames.check_of(saved[1])
		and PlayGames.read_code(stand.cloud)["levels"].has("world_1/level_41"),
		"it is written over the copy last seen when the app goes to the background")

	# The cloud is ahead: a second phone signs in.
	var cloud_levels: Dictionary = _finished(_ids_of(1).slice(0, 25), 3)
	_use({"world_1/level_1": {"stars": 2, "moves": 15}})
	stand = _session(PlayGames.cloud_code(cloud_levels))
	_restored.clear()
	stand.signed_in.emit(true)
	stand.flush()
	_check(Progress.all_bests() == cloud_levels and _restored == [73] and stand.count("cloud_save") == 0,
		"a cloud copy ahead of the phone is taken in (73 more stars), and not written back unchanged (%s)" % [_restored])
	_check(Achievements.id_of("On the Round") in stand.ids("unlock"),
		"what the cloud copy earned is sent too")
	var with_extra: Dictionary = {"world_1/level_1": {"stars": 3, "moves": 7}, "world_2/level_1": {"stars": 1, "moves": 30}}
	_use(with_extra)
	stand = _session(PlayGames.cloud_code(cloud_levels))
	stand.signed_in.emit(true)
	stand.flush()
	var both: Dictionary = cloud_levels.duplicate(true)
	both.merge(with_extra, true)
	_check(Progress.all_bests() == both and PlayGames.read_code(stand.cloud)["levels"] == both
		and stand.count("cloud_save") == 1, "phone and cloud each ahead somewhere: both end with the better of each")

	# Another phone writes in between.
	_use(_finished(_ids_of(2).slice(0, 3), 3))
	stand = _session("")
	stand.signed_in.emit(true)
	stand.flush()
	Progress.record(_ids_of(2)[3], 9, 3)
	var other: Dictionary = PlayGames.read_code(stand.cloud)["levels"]
	other["world_3/level_1"] = {"stars": 2, "moves": 14}
	stand.other_writes.append(PlayGames.cloud_code(other))
	_restored.clear()
	PlayGames.app_paused()
	stand.flush()
	var expected: Dictionary = _finished(_ids_of(2).slice(0, 3), 3)
	expected[_ids_of(2)[3]] = {"stars": 3, "moves": 9}
	expected["world_3/level_1"] = {"stars": 2, "moves": 14}
	_check(PlayGames.read_code(stand.cloud)["levels"] == expected and Progress.all_bests() == expected
		and _restored == [2] and stand.count("cloud_save") == 3,
		"another phone's write in between is merged and written again, losing neither")
	_use({"world_1/level_1": {"stars": 3, "moves": 7}})
	stand = _session("")
	stand.signed_in.emit(true)
	for i in 6:
		stand.other_writes.append(PlayGames.cloud_code({"world_1/level_%d" % (i + 2): {"stars": 1, "moves": 50 + i}}))
	stand.flush()
	_check(stand.count("cloud_save") == PlayGames.ROUNDS, "a cloud copy that keeps changing is tried %d times, then left till later"
		% PlayGames.ROUNDS)

	# A copy from a newer game, a damaged copy, a failed read.
	var newer: String = _code_for({"version": Progress.VERSION + 1, "levels": {"world_9/level_1": {"stars": 3, "moves": 1}}})
	_use({"world_1/level_1": {"stars": 3, "moves": 7}})
	stand = _session(newer)
	stand.signed_in.emit(true)
	stand.flush()
	Progress.record("world_1/level_2", 9, 3)
	PlayGames.app_paused()
	PlayGames.level_finished()
	stand.flush()
	_check(stand.cloud == newer and stand.count("cloud_save") == 0 and Progress.all_bests().size() == 2,
		"a copy from a newer version of the game is never written over, and not taken in")
	var broken: String = "TC1.bm90IGEgc2F2ZQ.00000000"
	stand = _session(broken)
	stand.signed_in.emit(true)
	stand.flush()
	_check(stand.count("cloud_save") == 1 and stand.last("cloud_save")[3] == "00000000"
		and PlayGames.read_code(stand.cloud)["levels"] == Progress.all_bests(), "a damaged copy is replaced")
	stand = _session(PlayGames.cloud_code(cloud_levels))
	stand.load_ok = false
	stand.signed_in.emit(true)
	stand.flush()
	PlayGames.app_paused()
	_check(stand.count("cloud_save") == 0, "a read that fails says nothing: nothing is written")
	stand.load_ok = true
	PlayGames.level_finished()
	stand.flush()
	_check(stand.count("cloud_load") == 2 and stand.count("cloud_save") == 1 and Progress.best("world_1/level_25").size() == 2,
		"the next finished level reads again, then merges and writes")
	stand = _session(PlayGames.cloud_code(cloud_levels))
	PlayGames.patience = 0.2
	stand.signed_in.emit(true)
	PlayGames.level_finished()
	_check(stand.count("cloud_load") == 1, "while a read is unanswered no other is asked")
	await create_timer(0.4).timeout
	PlayGames.level_finished()
	_check(stand.count("cloud_load") == 2, "a read with no answer in time is given up, and the next finish reads again")
	PlayGames.patience = 30.0

	# The explore switch.
	_use(_finished(_ids_of(1).slice(0, 30), 3))
	Settings.set_value(&"explore", true)
	stand = _session("")
	var changes: Array[int] = [0]
	var count_change := func() -> void: changes[0] += 1
	PlayGames.events.changed.connect(count_change)
	stand.signed_in.emit(true)
	PlayGames.level_finished()
	PlayGames.app_paused()
	stand.flush()
	_check(PlayGames.is_signed_in() and PlayGames.is_paused() and stand.count("unlock") == 0
		and stand.count("reveal") == 0 and stand.count("cloud_load") == 0 and stand.count("cloud_save") == 0,
		"with explore on, signed in but nothing is unlocked, shown, read or written")
	PlayGames.show_achievements()
	_check(stand.count("show_achievements") == 1, "and the achievements screen still opens")
	Settings.set_value(&"explore", false)
	stand.flush()
	_check(not PlayGames.is_paused() and stand.count("unlock") == 1 and stand.count("cloud_save") == 1 and changes[0] == 2,
		"explore off: everything earned is sent and the cloud copy written")
	PlayGames.events.changed.disconnect(count_change)

	# The achievements button while signed out.
	stand = _session("")
	PlayGames.show_achievements()
	_check(stand.count("sign_in") == 1 and stand.count("show_achievements") == 0, "signed out, the button signs in first")
	stand.signed_in.emit(true)
	_check(stand.count("show_achievements") == 1, "then shows the achievements")
	stand = _session("")
	PlayGames.show_achievements()
	stand.signed_in.emit(false)
	stand.signed_in.emit(true)
	_check(stand.count("show_achievements") == 0, "a sign-in turned down forgets the screen")
	stand.signed_in.emit(true)
	_check(stand.count("unlock") == 2, "each sign-in sends every earned achievement again")

	# Hidden worlds are shown as they open.
	var worlds_1_to_4: Array[String] = []
	for world in [1, 2, 3, 4]:
		worlds_1_to_4.append_array(_ids_of(world))
	_use(_finished(worlds_1_to_4, 3))
	stand = _session("")
	stand.signed_in.emit(true)
	_check(stand.ids("reveal") == [Achievements.id_of("Blossom Valley Round"), Achievements.id_of("Perfect Blossom Valley")],
		"Blossom Valley open: its two hidden achievements are shown")
	Progress.record(_ids_of(5)[0], 12, 3)
	PlayGames.level_finished()
	_check(stand.count("reveal") == 1, "and not shown again")


## The screens on a 720 x 1280 screen, with the stand-in.
func _check_screens() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(720, 1280)
	_viewport.msaa_3d = root.msaa_3d
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	Settings.set_value(&"explore", false)
	# A phone 40 levels into world 1, signed out.
	var local: Dictionary = _finished(_ids_of(1).slice(0, 40), 3)
	_use(local)
	var stand := _session()
	var menu: Menu = await _open_menu()
	menu.open_settings()
	await _wait(0.5)
	var card: Control = menu.get_node("Ui/Root/Settings/Card")
	var row: Control = card.get_node("PlayGames")
	var button: TouchButton = row.get_node("Button")
	var note: Label = row.get_node("Note")
	var others: int = [Reminders.is_supported(), Analytics.is_supported(), Ads.privacy_options_required()].count(true)
	_check(row.visible and button.text == "Sign in" and button.color == Ui.ACCENT
		and note.text == "Achievements and cloud save" and _fits(note),
		"signed out, Settings' Play Games row offers Sign in (note at %d px)" % note.label_settings.font_size)
	_check(is_equal_approx(card.size.y, SettingsCard.SIZE.y + SettingsCard.ROW_HEIGHT * (1 + others))
		and Rect2(Vector2.ZERO, card.size).encloses(Rect2(row.position, row.size)),
		"the row adds a row's height to the card (%.0f)" % card.size.y)
	_check(is_equal_approx(SettingsCard.SIZE.y + SettingsCard.ROW_HEIGHT * 4, 920.0 + 108.0 * 3),
		"with all four extra rows the card is as tall as before Play Games (%.0f)"
		% (SettingsCard.SIZE.y + SettingsCard.ROW_HEIGHT * 4))
	_capture("games_signed_out.png")
	await _press(button)
	_check(stand.count("sign_in") == 1 and stand.count("show_achievements") == 0, "Sign in signs in, and nothing more")
	stand.signed_in.emit(true)
	stand.flush()
	await _frames(2)
	_check(button.text == "Achievements" and button.color == Ui.CREAM.darkened(0.06)
		and note.text == "Signed in · progress saved" and _fits(note),
		"signed in, the row says so and offers Achievements (note at %d px)" % note.label_settings.font_size)
	_capture("games_signed_in.png")
	await _press(button)
	_check(stand.count("show_achievements") == 1, "Achievements opens Google's achievements screen")
	Settings.set_value(&"explore", true)
	await _frames(2)
	_check(note.text == "Paused while all levels are open" and _fits(note) and button.text == "Achievements",
		"with every level open the row says Play Games is paused (note at %d px)" % note.label_settings.font_size)
	_capture("games_paused.png")
	Settings.set_value(&"explore", false)
	stand.flush()
	await _frames(2)
	_check(note.text == "Signed in · progress saved", "and back again when they lock")

	menu.go_back()
	await _wait(0.3)
	menu.show_screen(&"worlds", false)
	await _wait(0.5)
	var back: Control = menu.get_node("Ui/Root/Safe/Worlds/Back")
	var trophy: TouchButton = menu.get_node("Ui/Root/Safe/Worlds/Achievements")
	var safe: Rect2 = (menu.get_node("Ui/Root/Safe") as Control).get_global_rect()
	_check(trophy.visible and trophy.icon == &"trophy" and trophy.size == back.size
		and is_equal_approx(safe.end.x - trophy.get_global_rect().end.x, back.get_global_rect().position.x - safe.position.x)
		and is_equal_approx(trophy.get_global_rect().position.y, back.get_global_rect().position.y),
		"the world select has a trophy across from Back")
	_capture("games_worlds.png")
	await _press(trophy)
	_check(stand.count("show_achievements") == 2, "which opens the achievements screen too")

	# Another phone went 20 levels further: the next read brings them back.
	menu.show_screen(&"main", false)
	await _wait(0.3)
	var further: Dictionary = local.duplicate(true)
	further.merge(_finished(_ids_of(1).slice(40, 60), 3))
	stand.cloud = PlayGames.cloud_code(further)
	var old_next: String = menu.backdrop.level_path
	_restored.clear()
	stand.signed_in.emit(true)
	stand.flush()
	await _frames(2)
	var next: String = LevelCatalog.next_to_play()
	_check(_restored == [60] and Progress.all_bests() == further and menu._total.text == "180 / %d"
		% (LevelCatalog.all().size() * 3), "progress from the cloud: the stars on the main menu catch up (%s)"
		% menu._total.text)
	_check(next != old_next and menu.backdrop.level_path == next
		and menu._play_caption.text == menu._level_caption(next) and menu.get_node("Backdrop") == menu.backdrop,
		"and so do the next level and its diorama (%s)" % next.get_file())
	_check(menu._toast.visible and menu._toast_label.text == "Progress restored from Play Games",
		"and a note says why")
	await _wait(1.2)
	_capture("games_restored.png")
	stand.show_failed.emit()
	await _frames(2)
	_check(menu._toast_label.text == "Achievements couldn't open. Try again later.",
		"an achievements screen that can't open says so")
	menu.queue_free()
	await _frames(2)

	# A build without the plugin: no row, no trophy, the card as before.
	PlayGames.use_provider(null)
	menu = await _open_menu()
	menu.open_settings()
	await _wait(0.5)
	card = menu.get_node("Ui/Root/Settings/Card")
	_check(not (card.get_node("PlayGames") as Control).visible
		and is_equal_approx(card.size.y, SettingsCard.SIZE.y + SettingsCard.ROW_HEIGHT * others)
		and menu.get_node_or_null("Ui/Root/Safe/Worlds/Achievements") == null,
		"without the plugin there is no Play Games row or trophy (card %.0f)" % card.size.y)
	_capture("games_none.png")
	menu.queue_free()
	await _frames(2)
	_viewport.queue_free()


## The main menu, past the splash.
func _open_menu() -> Menu:
	Game.splash_done = true
	Game.menu_screen = &"main"
	Game.menu_world = 0
	var menu: Menu = (load(Game.MENU) as PackedScene).instantiate()
	_viewport.add_child(menu)
	await _wait(0.6)
	return menu


## Whether [param label]'s text fits its width at its size.
func _fits(label: Label) -> bool:
	return Ui.bold_font().get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		label.label_settings.font_size).x <= label.size.x


## Presses [param control] through the touch path, in its middle.
func _press(control: Control) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = control.get_global_rect().get_center()
		event.pressed = pressed
		_viewport.push_input(event, true)
		await process_frame


func _capture(file_name: String) -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var path: String = _out_dir.path_join(file_name)
	_viewport.get_texture().get_image().save_png(path)
	print("saved ", path)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


## A new session with a stand-in holding [param cloud].
func _session(cloud: String = "") -> StandIn:
	var stand := StandIn.new()
	stand.cloud = cloud
	PlayGames.use_provider(stand)
	PlayGames.start()
	return stand


## Starts the save afresh with [param levels].
func _use(levels: Dictionary) -> void:
	Progress.use_file(SAVE)
	for id: String in levels:
		Progress._levels[id] = levels[id].duplicate()
	Progress.save()


## [param ids] each finished with [param stars].
func _finished(ids: Array[String], stars: int) -> Dictionary:
	var levels: Dictionary = {}
	for id: String in ids:
		levels[id] = {"stars": stars, "moves": 10 + id.length()}
	return levels


## Levels in play order holding exactly [param total] stars.
func _stars(order: Array[String], total: int) -> Dictionary:
	var levels: Dictionary = {}
	var left: int = total
	for id: String in order:
		if left <= 0:
			break
		levels[id] = {"stars": mini(3, left), "moves": 20}
		left -= mini(3, left)
	return levels


func _ids_in_order() -> Array[String]:
	var ids: Array[String] = []
	for path: String in LevelCatalog.all():
		ids.append(Progress.level_id(path))
	return ids


func _ids_of(world: int) -> Array[String]:
	var ids: Array[String] = []
	for path: String in LevelCatalog.levels(world):
		ids.append(Progress.level_id(path))
	return ids


func _amount(rule: StringName, amount: int, offset: int) -> String:
	match rule:
		&"round":
			return "%d of %d" % [_ids_of(amount).size() + offset, _ids_of(amount).size()]
		&"perfect":
			return "%d of %d with three" % [_ids_of(amount).size() + offset, _ids_of(amount).size()]
	return str(amount + offset)


## A cloud copy holding [param payload] as it is.
func _code_for(payload: Dictionary) -> String:
	var unsigned: String = "TC1." + Marshalls.utf8_to_base64(JSON.stringify(payload, "", true)) \
		.replace("+", "-").replace("/", "_").trim_suffix("=").trim_suffix("=")
	return unsigned + "." + PlayGames._fnv1a(unsigned)


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_failures += 1
