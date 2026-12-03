extends "res://tools/record_reel.gd"
## Captures for the Google Play preview video (make_play_video.py edits them).
##
##   --part=wide  landscape (1920x1080), no HUD: the opening (World 1 /
##                Sliding Bridge: tap, pickup, the bridge slides, the drop),
##                one trick each from five more worlds, then the Frost Peaks
##                delivery. The subject sits right of centre (a camera
##                h_offset) so the editor's text has the left side.
##   --part=hud   portrait (1080x1920), the game's real HUD, on World 5 /
##                Willow Ford: what a player sees on the phone.
##
## Preview (fits the screen, no override.cfg):
##   godot --path . --resolution 960x540 --fixed-fps 30 \
##       --write-movie marketing/reels/capture/play_wide_lo/f.png \
##       -s res://marketing/reels/record_play_video.gd -- --part=wide
## Game sounds only; the editor adds one music track under all of it.

const OPENING := "res://levels/world_1/level_21.json"
## [level, trick, which time it happens, spread]: as record_reel.gd SEVEN,
## minus Meadow (the opening shows its slider) and Blossom Valley (no trick
## of its own).
const TRICKS: Array = [
	["res://levels/world_2/level_1.json", "carried", 1, 2.3],
	["res://levels/world_3/level_4.json", "turn_ride", 1, 3.0],
	["res://levels/world_4/level_8.json", "fell", 2, 2.36],
	["res://levels/world_6/level_2.json", "spring", 1, 2.6],
	["res://levels/world_7/level_30.json", "ice", 1, 2.8],
]
const HUD_LEVEL := "res://levels/world_5/level_10.json"
## How far right of centre the subject sits, as a fraction of the frame width.
const SHIFT: float = 0.13
## The opening's zoom (1 = the island fills 75% of the height) and how far
## its framing leans from the island's centre towards the courier.
const OPENING_ZOOM: float = 3.0
const OPENING_LEAN: float = 0.65

var _part: String = "wide"
var _shift: float = 0.0
var _hud: bool = false
## The opening's follow target, between the island's centre and the courier.
var _mid: Node3D


func _place_mid() -> void:
	var center: Vector3 = _level.camera._bounds.get_center()
	_mid.global_position = center.lerp(_level.courier.global_position, OPENING_LEAN)


func _run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--part="):
			_part = arg.trim_prefix("--part=")
	_reel = "play_" + _part
	print("record_play_video: %s, window %s" % [_part, root.size])
	if _part == "hud":
		await _hud_take()
	else:
		await _wide()
	_mark("end")
	var file := FileAccess.open(_out_dir.path_join("markers.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"reel": _reel, "fps": FPS, "frames": _frame,
		"size": [root.size.x, root.size.y], "markers": _markers}, "\t"))
	file.close()
	print("record_play_video: %s, %d frames, %d markers -> %s" % [_part, _frame, _markers.size(), _out_dir])
	quit()


func _wide() -> void:
	_shift = SHIFT
	# Opening: the whole island, the courier followed gently, the view turning
	# slowly; it plays from the first move (no build-up) to the first drop.
	await _open(OPENING, false, false)
	var camera: OrbitCamera = _level.camera
	camera._target_pitch = 36.0
	camera.pitch = 36.0
	camera._target_zoom = OPENING_ZOOM
	camera.zoom = OPENING_ZOOM
	_mid = Node3D.new()
	_level.add_child(_mid)
	_place_mid()
	_follow = _mid
	_follow_rate = 2.0
	_orbit = 4.0
	var want: Vector3 = _mid.global_position + Vector3(0.0, 0.35, 0.0) - camera._bounds.get_center()
	camera._target_pan = want
	camera.pan = want
	_mark("shot", {"level": OPENING, "name": "opening"})
	await _wait(0.2)
	await _autoplay(0.12, func() -> bool: return _level.state.filled.size() >= 1)
	_mark("first_drop")
	await _wait(1.4)
	for clip: Array in TRICKS:
		await _trick_clip(clip[0], clip[1], clip[2], clip[3])
	# Frost Peaks on to its delivery, then ease out to the island and confetti.
	var rest: Array[Dictionary] = _level._plan_from_here()
	_jump(rest.slice(0, rest.size() - 1))
	_snap_close(_zoom_for(2.4), 32.0, 5.0)
	_mark("finale")
	await _wait(0.25)
	await _autoplay(0.1)
	_mark("delivered")
	_follow_rate = 2.5
	_orbit = 7.0
	_level.camera._target_zoom = _zoom_for(3.6)
	await _wait(3.2)


func _hud_take() -> void:
	_hud = true
	await _open(HUD_LEVEL, false, false)
	_mark("shot", {"level": HUD_LEVEL, "name": "hud"})
	await _wait(0.6)
	await _autoplay(0.3)
	_mark("delivered")
	await _wait(3.0)


## Opens [param path] fresh (no game in progress is resumed or saved), not
## interactive, with the HUD only in the hud part.
func _open(path: String, intro: bool, music: bool = true) -> void:
	var id: String = Progress.level_id(path)
	Progress.drop_in_progress(id)
	if is_instance_valid(_level):
		_level.interactive = false
		_level.queue_free()
	_level = (load("res://game/Level.tscn") as PackedScene).instantiate()
	_level.level_path = path
	_level.show_hud = _hud
	_level.interactive = false
	if "intro" in _level:
		_level.set("intro", intro)
	change_scene_to_node(_level)
	await process_frame
	await process_frame
	Progress.drop_in_progress(id)
	_follow = null
	_orbit = 0.0
	_follow_rate = 4.0
	_focus_radius = -1.0
	_seen = {}
	AudioManager.play_music(0)
	if not intro:
		await _until(func() -> bool: return not _level.is_assembling(), 8.0)


## In landscape, the zoom that shows across the frame's height what the
## portrait reels showed across its width (record_reel.gd's spreads were
## tuned in portrait).
func _zoom_for(spread: float) -> float:
	var camera: OrbitCamera = _level.camera
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	if size.x <= size.y:
		return super(spread)
	var landscape: float = camera._compute_fit(camera.pitch, size)
	var portrait: float = camera._compute_fit(camera.pitch, Vector2(size.y, size.x))
	return super(spread) * landscape / portrait


## The shake (record_reel.gd) rides on top of a fixed sideways offset that
## puts the subject right of centre.
func _on_frame() -> void:
	if is_instance_valid(_level) and _level.camera != null:
		_level.camera.h_offset = 0.0
	if is_instance_valid(_mid) and _follow == _mid:
		_place_mid()
	super()
	if not is_instance_valid(_level) or _level.camera == null or _shift == 0.0:
		return
	var camera: OrbitCamera = _level.camera
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	var half_h: float = camera.get_distance() * tan(deg_to_rad(camera.fov) * 0.5)
	var width: float = 2.0 * half_h * size.x / maxf(size.y, 1.0)
	camera.h_offset += -_shift * width
