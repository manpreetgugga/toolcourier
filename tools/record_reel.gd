extends SceneTree
## Records the gameplay for the Instagram Reels in marketing/reels: the game
## plays its own levels (the hint solver picks every step, and each step is
## made the way a player's tap, drag or crank turn makes it) while a scripted
## camera circles, pushes in and follows. No HUD, best quality, no ads.
##
## Run it under Godot's Movie Maker, which renders every frame at a fixed
## 30 fps and writes the game's own sound next to the frames:
##   godot --path . --resolution 1080x1920 --fixed-fps 30 \
##       --write-movie marketing/reels/capture/delivery/f.png \
##       -s res://tools/record_reel.gd -- --reel=delivery
## marketing/reels/record.ps1 runs all four. Reels: delivery, asmr, solve,
## worlds, boards, seven. Each also writes markers.json beside its frames: the time (in
## seconds from the first frame) of every shot and of every pickup, drop,
## mechanism move and fallen board, which make_reels.py cuts on.

const SIZE := Vector2i(1080, 1920)
const FPS: float = 30.0

var _reel: String = "delivery"
var _out_dir: String = ""
var _frame: int = 0
var _markers: Array[Dictionary] = []
## The level being recorded, and what its state looked like last frame (to
## spot events as they happen).
var _level: Level
var _seen: Dictionary = {}
## Camera direction for this frame: a node to keep centred (or null), how
## fast the view circles (degrees per second) and how quickly the centre
## follows.
var _follow: Node3D
var _orbit: float = 0.0
var _follow_rate: float = 4.0
var _focus_radius: float = -1.0
## For the boards reel: keep the courier and the board dropping behind it in
## frame (through [member _anchor]), shake the view a little on every drop
## (a decaying trauma on the camera's h/v offset, on top of the follow) and
## slow time on the next drop when [member _slowmo_next] is set.
var _drop_framing: bool = false
var _drop_juice: bool = false
var _slowmo_next: bool = false
var _anchor: Node3D
var _first_board := Vector3.INF
var _trauma: float = 0.0
var _shake_t: float = 0.0


func _initialize() -> void:
	Settings.use_file("user://record_reel_settings.json")
	Settings.set_value(&"quality", Settings.Quality.HIGH)
	Settings.set_value(&"walkthrough_done", true)
	Settings.set_value(&"explore", true)
	Settings.set_value(&"haptics", false)
	Progress.use_file("user://record_reel_progress.json")
	Ads.enabled = false
	Game.splash_done = true
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--reel="):
			_reel = arg.trim_prefix("--reel=")
		elif arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
	var movie: String = ProjectSettings.get_setting("editor/movie_writer/movie_file", "")
	for arg: String in OS.get_cmdline_args():
		if arg.ends_with(".png") or arg.ends_with(".avi"):
			movie = arg
	if _out_dir.is_empty():
		_out_dir = ProjectSettings.globalize_path(movie).get_base_dir() if not movie.is_empty() \
			else ProjectSettings.globalize_path("res://marketing/reels/capture/" + _reel)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	process_frame.connect(_on_frame)
	_run.call_deferred()


func _run() -> void:
	if root.size != SIZE:
		push_warning("record_reel: the window is %s, not %s" % [root.size, SIZE])
	match _reel:
		"delivery":
			await _reel_delivery()
		"asmr":
			await _reel_asmr()
		"solve":
			await _reel_solve()
		"worlds":
			await _reel_worlds()
		"boards":
			await _reel_boards()
		"seven":
			await _reel_seven()
		"aiworlds":
			await _reel_seven(AI_WORLDS)
		_:
			push_error("record_reel: no reel called %s" % _reel)
	_mark("end")
	var file := FileAccess.open(_out_dir.path_join("markers.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"reel": _reel, "fps": FPS, "frames": _frame, "markers": _markers}, "\t"))
	file.close()
	print("record_reel: %s, %d frames, %d markers -> %s" % [_reel, _frame, _markers.size(), _out_dir])
	quit()


# ------------------------------------------------------------------ reels

## One level from the first block to the delivery, in a single shot: the
## island builds itself while the camera circles, a push-in on the courier,
## then the whole solution with the view turning slowly, and a push-in on
## the celebration.
func _reel_delivery() -> void:
	await _open("res://levels/world_6/level_5.json", true)
	_level.camera._target_zoom = 1.08
	_orbit = 9.0
	_mark("assembly")
	await _until(func() -> bool: return not _level.is_assembling(), 8.0)
	await _wait(0.3)
	_mark("hello")
	_follow_rate = 6.0
	_push_in(_level.courier, 3.0)
	await _wait(1.0)
	_level.courier.emote(_level.camera.global_position)
	AudioManager.play(&"pickup")
	await _wait(1.5)
	_mark("play")
	_pull_back(1.1)
	_orbit = 5.0
	await _wait(0.5)
	await _autoplay(0.18)
	_mark("delivered")
	# Centre on the courier first, then move in.
	_follow_rate = 7.0
	_push_in(_level.courier, 1.3)
	_orbit = 7.0
	await _wait(0.5)
	_level.camera._target_zoom = 2.3
	await _wait(3.2)


## Close-ups of the game's mechanisms, each level played through with the
## camera low and close on the courier and a shallow focus; make_reels.py
## keeps the moments around the markers. No music: only the game's sounds.
func _reel_asmr() -> void:
	var shots: Array[Dictionary] = [
		{"level": "res://levels/world_2/level_10.json", "zoom": 2.6, "pitch": 24.0},
		{"level": "res://levels/world_4/level_27.json", "zoom": 2.3, "pitch": 26.0},
		{"level": "res://levels/world_6/level_21.json", "zoom": 2.2, "pitch": 26.0},
		{"level": "res://levels/world_7/level_5.json", "zoom": 2.4, "pitch": 28.0},
	]
	for shot: Dictionary in shots:
		await _open(shot["level"], false)
		_mark("shot", {"level": shot["level"]})
		_level.camera._target_pitch = shot["pitch"]
		_push_in(_level.courier, shot["zoom"], true)
		_follow_rate = 3.0
		_focus_radius = 1.6
		_orbit = 4.0
		await _wait(0.6)
		await _autoplay(0.3)
		await _wait(1.2)
	_focus_radius = -1.0


## A puzzle held still for the question, then the solution at speed.
func _reel_solve() -> void:
	await _open("res://levels/world_1/level_12.json", true, false)
	_level.camera._target_zoom = 1.05
	_level.camera._target_pitch = 44.0
	_orbit = 1.5
	_mark("question")
	await _wait(3.4)
	_mark("solve")
	Engine.time_scale = 2.2
	_orbit = 6.0
	await _autoplay(0.05)
	Engine.time_scale = 1.0
	_mark("delivered")
	_push_in(_level.courier, 2.0)
	await _wait(2.4)


## A tour of the seven worlds: each island turning in its own light.
func _reel_worlds() -> void:
	var levels: Array[String] = [
		"res://levels/world_1/level_40.json", "res://levels/world_2/level_40.json",
		"res://levels/world_3/level_40.json", "res://levels/world_4/level_39.json",
		"res://levels/world_5/level_30.json", "res://levels/world_6/level_40.json",
		"res://levels/world_7/level_47.json",
	]
	for i in levels.size():
		await _open(levels[i], false)
		AudioManager.play_music(i + 1)
		_level.camera._target_zoom = 1.0
		_level.camera._target_pitch = 30.0
		_orbit = 22.0
		await _wait(0.4)
		_mark("world", {"world": i + 1, "level": levels[i]})
		await _wait(2.6)


## Boards break: close on the courier while each board it steps off drops
## away (the first in slow motion), in the Orchard (world 4, level 17: the
## best solution drops four boards in its first eight moves); then the thin
## ice of Frost Peaks (world 7, level 4), played on at double speed to the
## delivery and a push-in on the courier. Only the game's sounds.
func _reel_boards() -> void:
	_drop_juice = true
	await _open("res://levels/world_4/level_8.json", false, false)
	_mark("shot", {"level": "res://levels/world_4/level_8.json"})
	_close_on_courier(4.2, 30.0)
	_slowmo_next = true
	await _wait(0.2)
	await _autoplay(0.12, func() -> bool: return _level.state.fallen.size() >= 4)
	await _wait(1.0)
	await _open("res://levels/world_7/level_4.json", false, false)
	_mark("shot", {"level": "res://levels/world_7/level_4.json"})
	_close_on_courier(3.8, 30.0)
	await _wait(0.2)
	await _autoplay(0.12, func() -> bool: return _level.state.fallen.size() >= 3)
	await _wait(0.4)
	_mark("speed")
	_drop_framing = false
	_follow = _level.courier
	Engine.time_scale = 2.0
	await _autoplay(0.05)
	Engine.time_scale = 1.0
	_mark("delivered")
	_follow_rate = 7.0
	_level.camera._target_zoom = 4.6
	await _wait(2.6)
	_drop_juice = false


## Seven worlds, one trick each, close on the courier: each level jumps
## straight to the solver's move that shows its world's trick and plays just
## that move. [level, trick, which time it happens (1 = first), how much of
## the level shows: zoom = the level's ground diagonal / this (2.3 frames
## like the boards reel)]. Frost Peaks then jumps to its last move and the
## delivery. Game sounds only: the editor lays one music track under all of
## it, so the music runs on across the cuts.
const SEVEN: Array = [
	["res://levels/world_1/level_21.json", "slide_ride", 1, 2.3],
	["res://levels/world_2/level_1.json", "carried", 1, 2.3],
	["res://levels/world_3/level_4.json", "turn_ride", 1, 3.0],
	["res://levels/world_4/level_8.json", "fell", 2, 2.36],
	["res://levels/world_5/level_23.json", "carried", 1, 2.6],
	["res://levels/world_6/level_2.json", "spring", 1, 2.6],
	["res://levels/world_7/level_30.json", "ice", 1, 2.8],
]
## The same, on levels no other reel shows, for the "made with AI" worlds
## Short (marketing/reels/make_ai_reel.py "aiworlds").
const AI_WORLDS: Array = [
	["res://levels/world_1/level_23.json", "slide_ride", 1, 2.3],
	["res://levels/world_2/level_14.json", "carried", 1, 2.6],
	["res://levels/world_3/level_44.json", "turn_ride", 1, 3.0],
	["res://levels/world_4/level_13.json", "fell", 1, 2.36],
	["res://levels/world_5/level_24.json", "carried", 1, 2.6],
	["res://levels/world_6/level_14.json", "spring", 1, 2.6],
	["res://levels/world_7/level_50.json", "ice", 1, 2.8],
]


func _reel_seven(clips: Array = SEVEN) -> void:
	for clip: Array in clips:
		await _trick_clip(clip[0], clip[1], clip[2], clip[3])
	var rest: Array[Dictionary] = _level._plan_from_here()
	_jump(rest.slice(0, rest.size() - 1))
	_snap_close(_zoom_for(2.4), 32.0, 5.0)
	_mark("finale")
	await _wait(0.25)
	await _autoplay(0.1)
	_mark("delivered")
	_follow_rate = 7.0
	_level.camera._target_zoom = _zoom_for(2.0)
	await _wait(2.4)


func _trick_clip(path: String, trick: String, nth: int, spread: float) -> void:
	await _open(path, false, false)
	var plan: Array[Dictionary] = _level._solver.solve(_level.state.snapshot())
	var k: int = _trick_index(trick, plan, nth)
	if k < 0:
		push_error("record_reel: no %s in %s" % [trick, path])
		return
	_jump(plan.slice(0, k))
	var next: Array[Dictionary] = _level._plan_from_here()
	if next.is_empty() or not _same_action(next[0], plan[k]):
		push_error("record_reel: the plan changed after the jump in %s" % path)
	if trick == "fell":
		_drop_juice = true
		_close_on_courier(_zoom_for(spread), 30.0)
	else:
		_snap_close(_zoom_for(spread), 32.0, 7.0 if trick in ["spring", "ice"] else 5.0)
	_mark("clip", {"level": path, "trick": trick, "move": k + 1})
	await _wait(0.25)
	var before: String = Solver.key_of(_level.state)
	await _autoplay(0.1, func() -> bool: return Solver.key_of(_level.state) != before)
	_mark("trick_done")
	await _wait(1.0)
	_drop_juice = false
	_drop_framing = false


# ------------------------------------------------------------------ helpers

## Applies [param actions] to the level's state at once and redraws it all,
## the way undo does.
func _jump(actions: Array[Dictionary]) -> void:
	for action: Dictionary in actions:
		Solver.apply_to(_level.state, action)
	_level._sync()
	_seen = {}


## Starts a shot already close on the courier (snapped, not eased).
func _snap_close(zoom: float, pitch: float, rate: float) -> void:
	var camera: OrbitCamera = _level.camera
	_follow = _level.courier
	_follow_rate = rate
	_focus_radius = 1.7
	_orbit = 3.0
	camera._target_zoom = zoom
	camera.zoom = zoom
	camera._target_pitch = pitch
	camera.pitch = pitch
	var want: Vector3 = _level.courier.global_position + Vector3(0.0, 0.35, 0.0) - camera._bounds.get_center()
	camera._target_pan = want
	camera.pan = want


## A zoom that shows about the same few cells whatever the level's size
## (the portrait camera fits the whole level at zoom 1).
func _zoom_for(spread: float) -> float:
	var size: Vector3 = _level.camera._bounds.size
	return Vector2(size.x, size.z).length() / spread


## Index of the [param nth] action in [param plan] that shows [param trick]:
## slide_ride / turn_ride (a slider or rotator moves the courier), carried
## (a step onto a lift or belt that moves it), fell (a board or thin ice
## drops), spring (the route bounces off a spring), ice (it slides on ice).
func _trick_index(trick: String, plan: Array[Dictionary], nth: int) -> int:
	var state := LevelState.new(_level.data)
	var seen: int = 0
	for k in plan.size():
		var action: Dictionary = plan[k]
		var tricks: Array[String] = []
		if action["action"] == Solver.Action.STEP:
			var finder := Pathfinder.new(state.build_grid())
			for cell: Vector3i in finder.find_path(state.courier, action["cell"]):
				if finder.is_spring(cell):
					tricks.append("spring")
				if finder.is_ice(cell):
					tricks.append("ice")
		var events: Array = Solver.apply_to(state, action, true).map(
				func(e: Dictionary) -> int: return e.get("event", -1))
		var carried: bool = events.has(LevelState.Event.CARRIED)
		if action["action"] == Solver.Action.SLIDE and carried:
			tricks.append("slide_ride")
		if action["action"] == Solver.Action.TURN and carried:
			tricks.append("turn_ride")
		if action["action"] == Solver.Action.STEP and carried:
			tricks.append("carried")
		if events.has(LevelState.Event.FELL):
			tricks.append("fell")
		if tricks.has(trick):
			seen += 1
			if seen == nth:
				return k
	return -1


func _same_action(a: Dictionary, b: Dictionary) -> bool:
	if a["action"] != b["action"]:
		return false
	match a["action"]:
		Solver.Action.STEP:
			return a["cell"] == b["cell"]
		Solver.Action.SLIDE:
			return a["id"] == b["id"] and a["to"] == b["to"]
	return a["id"] == b["id"]


## Opens [param path] as the current scene with no HUD. With
## [param intro] the island builds itself in front of the camera; with
## [param music] its world's music plays.
func _open(path: String, intro: bool, music: bool = true) -> void:
	if is_instance_valid(_level):
		_level.queue_free()
	_level = (load("res://game/Level.tscn") as PackedScene).instantiate()
	_level.level_path = path
	_level.show_hud = false
	if "intro" in _level:
		_level.set("intro", intro)
	change_scene_to_node(_level)
	await process_frame
	await process_frame
	_follow = null
	_orbit = 0.0
	_follow_rate = 4.0
	_focus_radius = -1.0
	_seen = {}
	if music and _reel != "asmr":
		AudioManager.play_music(LevelCatalog.world_of(path))
	else:
		AudioManager.play_music(0)
	if not intro:
		await _until(func() -> bool: return not _level.is_assembling(), 8.0)


## Plays the level to the end the way a player would, one solver step at a
## time, with [param pause] seconds between steps. Stops early once
## [param stop] (if given) returns true.
func _autoplay(pause: float, stop: Callable = Callable()) -> void:
	var guard: int = 0
	while not _level.state.completed and guard < 400 and not (stop.is_valid() and stop.call()):
		guard += 1
		await _until(func() -> bool: return _level._is_settled() and not _level.courier.is_moving(), 10.0)
		if _level.state.completed or (stop.is_valid() and stop.call()):
			break
		var plan: Array[Dictionary] = _level._plan_from_here()
		if plan.is_empty():
			push_error("record_reel: no plan from here in %s" % _level.level_path)
			return
		var first: Dictionary = plan[0]
		match first["action"]:
			Solver.Action.TURN:
				await _level._turn(first["id"])
			Solver.Action.SLIDE:
				await _slide(first["id"], first["to"])
			_:
				var route: Array[Vector3i] = _level._hint_route(plan)
				var target: Vector3i = route[-1]
				var path: Array[Vector3i] = _level.pathfinder.find_path(_level.courier.path_origin(), target)
				if path.size() < 2:
					push_error("record_reel: no path to %s in %s" % [target, _level.level_path])
					return
				_level._clear_hint()
				_level._record()
				TapRipple.spawn(_level, _level.pathfinder.floor_position(target), Vector3.UP)
				AudioManager.play(&"tap")
				path.remove_at(0)
				_level.courier.walk(path)
				await _level.courier.arrived
		await _wait(pause)
	await _until(func() -> bool: return _level._is_settled(true), 6.0)


## Drags slider [param id] to [param to] like a finger would, then lets go.
func _slide(id: String, to: int) -> void:
	var mechanism: Mechanism = _level.state.mechanisms[id]
	var node: MechanismBlocks = _level._mechanism_nodes[id]
	var start: int = _level.state.values[id]
	var riders: Array[Node3D] = []
	if mechanism.cells_at(start).has(_level.state.courier - Vector3i.UP):
		riders.append(_level.courier)
	for cell: Vector3i in _level._packages:
		if mechanism.cells_at(start).has(cell - Vector3i.UP):
			riders.append(_level._packages[cell])
	for rider: Node3D in riders:
		rider.reparent(node)
	_level._clear_hint()
	_level._busy += 1
	AudioManager.play(&"slide", -6.0)
	_level._grab = {
		"id": id, "start": start, "range": _level.state.slide_range(id), "track": Vector3.ZERO,
		"axis": Vector3(mechanism.axis), "press": 0.0, "riders": riders,
	}
	var tween: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_method(node.set_pose, float(start), float(to), 0.3 + 0.16 * absi(to - start))
	await tween.finished
	await _wait(0.08)
	await _level._on_grab_released(Vector2.ZERO)


## Eases the view in on [param target] to [param zoom].
func _push_in(target: Node3D, zoom: float, keep_following: bool = true) -> void:
	_follow = target if keep_following else null
	_level.camera._target_zoom = zoom


## Starts a shot already close (the camera snaps there instead of easing in),
## framing the courier and the nearest board or ice block, the first it will
## step off; from then on the frame keeps the courier and any board dropping
## behind it (see [method _frame_drop]).
func _close_on_courier(zoom: float, pitch: float) -> void:
	var camera: OrbitCamera = _level.camera
	var courier: Vector3 = _level.courier.global_position
	_first_board = Vector3.INF
	var best: float = INF
	for cell: Vector3i in _level._boards._boards:
		var at: Vector3 = _board_position(cell)
		if at.distance_to(courier) < best:
			best = at.distance_to(courier)
			_first_board = at
	_anchor = Node3D.new()
	_level.add_child(_anchor)
	_anchor.global_position = courier if _first_board == Vector3.INF else (courier + _first_board) * 0.5
	_drop_framing = true
	_follow = _anchor
	_follow_rate = 5.0
	_focus_radius = 1.7
	_orbit = 3.0
	camera._target_zoom = zoom
	camera.zoom = zoom
	camera._target_pitch = pitch
	camera.pitch = pitch
	var want: Vector3 = _anchor.global_position + Vector3(0.0, 0.35, 0.0) - camera._bounds.get_center()
	camera._target_pan = want
	camera.pan = want


## Moves the framing anchor to the courier, or halfway to the board now
## dropping behind it (before the first drop: halfway to the first board).
func _frame_drop() -> void:
	if not is_instance_valid(_anchor):
		return
	var courier: Vector3 = _level.courier.global_position
	var point: Vector3 = courier
	var falls: Dictionary = _level._boards._falls
	for cell: Vector3i in falls:
		var tween: Tween = falls[cell]
		if tween.is_valid() and tween.is_running():
			point = (courier + _board_position(cell)) * 0.5
	if point == courier and _first_board != Vector3.INF and _level.state.fallen.is_empty():
		point = (courier + _first_board) * 0.5
	_anchor.global_position = point


func _board_position(cell: Vector3i) -> Vector3:
	return _level._boards.to_global(Vector3(cell) + Vector3(0.5, 0.75, 0.5))


## A drop: a small shake, and slow motion if it was asked for.
func _on_drop() -> void:
	if not _drop_juice:
		return
	if _slowmo_next:
		_slowmo_next = false
		_trauma = minf(_trauma + 0.55, 1.0)
		_slow_motion(0.3, 0.9, 0.35)
	else:
		_trauma = minf(_trauma + 0.35, 1.0)


## Holds time at [param scale] for [param hold] seconds of video, then eases
## back to full speed over [param ease_time] seconds (timers and tween run
## on unscaled time, so they end while the game is slowed).
func _slow_motion(scale: float, hold: float, ease_time: float) -> void:
	Engine.time_scale = scale
	await create_timer(hold, true, false, true).timeout
	var tween: Tween = create_tween().set_ignore_time_scale(true)
	tween.tween_method(func(v: float) -> void: Engine.time_scale = v, scale, 1.0, ease_time) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


## Applies the decaying shake (trauma squared, so small drops barely move the
## view) as the camera's h/v offset, which rides on top of its framing.
func _shake(camera: OrbitCamera) -> void:
	var dt: float = 1.0 / FPS
	_trauma = maxf(_trauma - 1.4 * dt, 0.0)
	_shake_t += dt * 30.0
	var s: float = _trauma * _trauma
	camera.h_offset = 0.07 * s * sin(_shake_t * 1.7)
	camera.v_offset = 0.05 * s * sin(_shake_t * 2.3)


## Eases the view back out to the whole island at [param zoom].
func _pull_back(zoom: float) -> void:
	_follow = null
	_level.camera._target_zoom = zoom
	_level.camera._target_pan = Vector3.ZERO


func _on_frame() -> void:
	_frame += 1
	if not is_instance_valid(_level) or _level.camera == null or _level.state == null:
		return
	var delta: float = 1.0 / FPS * Engine.time_scale
	var camera: OrbitCamera = _level.camera
	camera._target_yaw += _orbit * delta
	if _drop_framing:
		_frame_drop()
	if _follow and is_instance_valid(_follow):
		var want: Vector3 = _follow.global_position + Vector3(0.0, 0.35, 0.0) - camera._bounds.get_center()
		camera._target_pan = camera._target_pan.lerp(want, 1.0 - exp(-_follow_rate * delta))
	elif _follow == null and camera._target_pan.length() > 0.001:
		camera._target_pan = camera._target_pan.lerp(Vector3.ZERO, 1.0 - exp(-2.5 * delta))
	if _focus_radius > 0.0:
		_level._stage.set_tilt_shift(true, camera.get_distance(), _focus_radius)
	_watch_state()
	if _drop_juice or _trauma > 0.0:
		_shake(camera)


## Notes pickups, drops, mechanism moves and fallen boards as they happen.
func _watch_state() -> void:
	var state: LevelState = _level.state
	var now: Dictionary = {
		"carried": state.carried.size(), "filled": state.filled.size(),
		"fallen": state.fallen.size(), "values": state.values.duplicate(),
		"completed": state.completed, "moves": state.moves,
	}
	if not _seen.is_empty():
		if now["carried"] > _seen["carried"]:
			_mark("pickup")
		if now["filled"] > _seen["filled"]:
			_mark("drop")
		if now["fallen"] > _seen["fallen"]:
			_mark("fall")
			_on_drop()
		if now["values"] != _seen["values"]:
			_mark("mechanism")
		if now["completed"] and not _seen["completed"]:
			_mark("completed")
	_seen = now


func _mark(kind: String, extra: Dictionary = {}) -> void:
	var marker: Dictionary = {"t": snappedf(_frame / FPS, 0.001), "kind": kind}
	marker.merge(extra)
	_markers.append(marker)


## Waits until [param done] holds, at most [param limit] seconds.
func _until(done: Callable, limit: float) -> void:
	var waited: float = 0.0
	while not done.call() and waited < limit:
		await process_frame
		waited += 1.0 / FPS * Engine.time_scale
	if waited >= limit:
		push_warning("record_reel: gave up waiting after %.1f s" % limit)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout
