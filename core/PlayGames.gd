class_name PlayGames
extends RefCounted
## Google Play Games: sign-in, achievements (see Achievements) and a cloud
## copy of the progress, through the TinyCourierGames Android plugin
## (android-games/, added by addons/tiny_courier_games). Away from Android,
## or in a build without the plugin, there is none: [method is_supported] is
## false, everything here does nothing, and the game is as it was.
##
## The cloud copy holds each level's best ([method Progress.all_bests]) and
## nothing else: not the game in progress, the settings or the consent
## answers. The phone's progress and the cloud copy are merged level by
## level, keeping the better finish of each, so neither side ever loses a
## level and nothing has to be asked. The order is always: read the cloud
## copy, merge it into the phone's progress (which saves it), then write
## back only if the result differs from what was read. Each write names the
## copy it replaces; if another phone wrote in between, the plugin hands
## that copy back instead, and it is merged and written again.
##
## A cloud copy from a newer version of the game is left alone: nothing is
## written for the rest of the session. One that fails its check is
## replaced. A read that fails says nothing about the cloud, so nothing is
## written until one succeeds.
##
## While [member Settings.explore] is on, nothing is unlocked, revealed,
## read or written; signing in and the achievements screen still work.

## The cloud copy's format: "TC1.<base64url of the JSON>.<check>".
const KIND: String = "TC1"
## Least time between two writes after finished levels; the write when the
## app goes to the background doesn't wait.
const CLOUD_GAP_MSEC: int = 180000
## Most writes in a row that find the cloud copy changed by another phone.
const ROUNDS: int = 3

static var events := Events.new()
## Seconds to wait for the plugin to answer a cloud read or write.
static var patience: float = 30.0

static var _provider: Object
static var _provider_found: bool = false
static var _started: bool = false
static var _signed_in: bool = false
## The achievements screen waits for the sign-in the player started with it.
static var _show_pending: bool = false
## Waiting for the plugin to answer a cloud read or write.
static var _busy: bool = false
## Counts the questions to the plugin, so a late timeout knows its own.
static var _asked: int = 0
## A cloud read has answered this session, so _cloud_check says what is
## there.
static var _synced: bool = false
## The cloud copy is from a newer version of the game: hands off it.
static var _held: bool = false
## The check of the cloud copy as last seen ("" when there is none).
static var _cloud_check: String = ""
## The check of the copy being written.
static var _sending: String = ""
## Writes in a row that found the cloud copy changed.
static var _rounds: int = 0
static var _last_write: int = -CLOUD_GAP_MSEC
## Achievements handed to the plugin since the last sign-in.
static var _sent: Dictionary = {}
static var _revealed: Dictionary = {}


class Events:
	extends RefCounted
	## Signed in or out, or the explore switch moved.
	signal changed
	## The cloud copy brought this phone [param stars] more stars.
	signal restored(stars: int)
	## Google's achievements screen could not be shown.
	signal show_failed


## Uses [param provider] instead of the plugin (tests pass a stand-in; null
## for none), starting a fresh session with it.
static func use_provider(provider: Object) -> void:
	_provider_found = true
	if _provider:
		for connection: Array in [
			[&"signed_in", _on_signed_in], [&"cloud_loaded", _on_cloud_loaded],
			[&"cloud_saved", _on_cloud_saved], [&"show_failed", _on_show_failed],
		]:
			if _provider.is_connected(connection[0], connection[1]):
				_provider.disconnect(connection[0], connection[1])
	_provider = provider
	_signed_in = false
	_show_pending = false
	_busy = false
	_synced = false
	_held = false
	_cloud_check = ""
	_rounds = 0
	_last_write = -CLOUD_GAP_MSEC
	_sent.clear()
	_revealed.clear()
	if _provider:
		_provider.connect(&"signed_in", _on_signed_in)
		_provider.connect(&"cloud_loaded", _on_cloud_loaded)
		_provider.connect(&"cloud_saved", _on_cloud_saved)
		_provider.connect(&"show_failed", _on_show_failed)
		if _started:
			_provider.call(&"start")


## Once per launch: Play Games signs in by itself if the player has before.
static func start() -> void:
	if _started:
		return
	_find_provider_once()
	_started = true
	Settings.ensure_loaded()
	Settings.events.changed.connect(_on_setting_changed)
	if _provider:
		_provider.call(&"start")


static func is_supported() -> bool:
	_find_provider_once()
	return _provider != null


static func is_signed_in() -> bool:
	return is_supported() and _signed_in


## Whether the explore switch has Play Games paused.
static func is_paused() -> bool:
	Settings.ensure_loaded()
	return Settings.explore


## Signs in with Google's own sign-in screen; [signal Events.changed] follows.
static func sign_in() -> void:
	if is_supported():
		_provider.call(&"sign_in")


## Shows Google's achievements screen, signing in first if need be.
static func show_achievements() -> void:
	if not is_supported():
		return
	if _signed_in:
		_provider.call(&"show_achievements")
	else:
		_show_pending = true
		_provider.call(&"sign_in")


## After [method Progress.record]: sends what the finish earned, and the
## progress to the cloud (at most every [constant CLOUD_GAP_MSEC]).
static func level_finished() -> void:
	if not _can_send():
		return
	_send_achievements()
	if Time.get_ticks_msec() - _last_write < CLOUD_GAP_MSEC:
		return
	if _synced:
		_write()
	else:
		_load()


## The app is going to the background: writes the progress if the cloud
## copy is behind, in one call the plugin finishes on its own.
static func app_paused() -> void:
	if _can_send():
		_write()


## The cloud copy for [param levels] (id -> {"stars", "moves"}).
static func cloud_code(levels: Dictionary) -> String:
	var json: String = JSON.stringify({"version": Progress.VERSION, "levels": levels}, "", true)
	var unsigned: String = KIND + "." + Marshalls.utf8_to_base64(json).replace("+", "-").replace("/", "_") \
		.trim_suffix("=").trim_suffix("=")
	return unsigned + "." + _fnv1a(unsigned)


## What the cloud copy [param text] holds: {"kind": &"none"} when there is
## none, &"held" when it is from a newer version of the game, &"damaged"
## when it fails its check or makes no sense, or &"ok" with "levels" (moved
## to where those levels are now) and the "version" that wrote it.
static func read_code(text: String) -> Dictionary:
	var trimmed: String = text.strip_edges()
	if trimmed.is_empty():
		return {"kind": &"none"}
	var parts: PackedStringArray = trimmed.split(".")
	if parts[0] != KIND:
		var newer: RegExMatch = RegEx.create_from_string("^TC([0-9]{1,6})$").search(parts[0])
		return {"kind": &"held" if newer and newer.get_string(1).to_int() > 1 else &"damaged"}
	if parts.size() != 3 or parts[2] != _fnv1a(parts[0] + "." + parts[1]):
		return {"kind": &"damaged"}
	var base64: String = parts[1].replace("-", "+").replace("_", "/")
	base64 += "=".repeat((4 - base64.length() % 4) % 4)
	var json := JSON.new()
	if json.parse(Marshalls.base64_to_utf8(base64)) != OK:
		return {"kind": &"damaged"}
	var parsed: Variant = json.data
	if typeof(parsed) != TYPE_DICTIONARY or typeof(parsed.get("levels")) != TYPE_DICTIONARY \
			or typeof(parsed.get("version")) not in [TYPE_INT, TYPE_FLOAT]:
		return {"kind": &"damaged"}
	var version: int = int(parsed["version"])
	if version > Progress.VERSION:
		return {"kind": &"held"}
	if version < 1:
		return {"kind": &"damaged"}
	return {"kind": &"ok", "version": version,
		"levels": Progress.migrated(Progress.clean_levels(parsed["levels"]), version)}


## The part of [param text] that stands for all of it when the plugin
## compares cloud copies: the check at its end ("" for no copy). The plugin
## takes the same part (TinyCourierGames.checkOf).
static func check_of(text: String) -> String:
	var trimmed: String = text.strip_edges()
	return trimmed.get_slice(".", trimmed.get_slice_count(".") - 1) if not trimmed.is_empty() else ""


## 32-bit FNV-1a of [param text]'s UTF-8 bytes, as 8 hex digits (No
## Paddle's backup check).
static func _fnv1a(text: String) -> String:
	var value: int = 0x811c9dc5
	for byte: int in text.to_utf8_buffer():
		value = ((value ^ byte) * 0x01000193) & 0xFFFFFFFF
	return "%08x" % value


static func _can_send() -> bool:
	return is_supported() and _signed_in and not is_paused()


## Hands the plugin every earned achievement and hidden one to show that it
## hasn't had since the last sign-in.
static func _send_achievements() -> void:
	var unlock := PackedStringArray()
	for id: String in Achievements.earned():
		if not _sent.has(id):
			_sent[id] = true
			unlock.append(id)
	if not unlock.is_empty():
		_provider.call(&"unlock", unlock)
	var reveal := PackedStringArray()
	for id: String in Achievements.to_reveal():
		if not _revealed.has(id):
			_revealed[id] = true
			reveal.append(id)
	if not reveal.is_empty():
		_provider.call(&"reveal", reveal)


static func _load() -> void:
	if _busy or _held:
		return
	_busy = true
	_provider.call(&"cloud_load")
	_wait_for_answer()


## Writes the phone's progress over the cloud copy last seen, unless that
## copy already says the same.
static func _write(retry: bool = false) -> void:
	if not _can_send() or _busy or _held or not _synced:
		return
	if not retry:
		_rounds = 0
	var code: String = cloud_code(Progress.all_bests())
	if check_of(code) == _cloud_check:
		return
	_busy = true
	_sending = check_of(code)
	_provider.call(&"cloud_save", code, _about(), _cloud_check)
	_wait_for_answer()


## What Google's list of saved games shows for the copy.
static func _about() -> String:
	var levels: int = 0
	for path: String in LevelCatalog.all():
		if not Progress.best(Progress.level_id(path)).is_empty():
			levels += 1
	return "%d stars, %d levels finished" % [Progress.total_stars(), levels]


## Takes the cloud copy [param text] in: returns false if it is to be left
## alone (from a newer version of the game).
static func _take(text: String) -> bool:
	var copy: Dictionary = read_code(text)
	if copy["kind"] == &"held":
		_held = true
		push_warning("PlayGames: the cloud copy is from a newer version of the game; leaving it alone")
		return false
	_cloud_check = check_of(text)
	if copy["kind"] == &"ok":
		var before: int = Progress.total_stars()
		if Progress.merge(copy["levels"]) > 0:
			_send_achievements()
			events.restored.emit(Progress.total_stars() - before)
	return true


static func _wait_for_answer() -> void:
	_asked += 1
	(Engine.get_main_loop() as SceneTree).create_timer(patience).timeout.connect(_on_patience_over.bind(_asked))


static func _on_patience_over(asked: int) -> void:
	if _busy and asked == _asked:
		push_warning("PlayGames: no answer from Play Games in %s s" % patience)
		_busy = false


static func _on_signed_in(ok: bool) -> void:
	_signed_in = ok
	if ok and _show_pending:
		_provider.call(&"show_achievements")
	_show_pending = false
	events.changed.emit()
	if ok:
		_after_sign_in()


## Every earned achievement again (one earned while signed out, or on
## another phone, is sent now), then the cloud copy.
static func _after_sign_in() -> void:
	if not _can_send():
		return
	_sent.clear()
	_revealed.clear()
	_send_achievements()
	_load()


static func _on_cloud_loaded(ok: bool, text: String) -> void:
	_busy = false
	if not ok or not _can_send() or not _take(text):
		return
	_synced = true
	_write()


static func _on_cloud_saved(ok: bool, changed: bool, text: String) -> void:
	_busy = false
	if not ok:
		return
	if not changed:
		_cloud_check = _sending
		_last_write = Time.get_ticks_msec()
		return
	if not _can_send():
		return
	_rounds += 1
	if _take(text) and _rounds < ROUNDS:
		_write(true)


static func _on_show_failed() -> void:
	events.show_failed.emit()


static func _on_setting_changed(key: StringName) -> void:
	if key != &"explore":
		return
	events.changed.emit()
	if _signed_in:
		_after_sign_in()


static func _find_provider_once() -> void:
	if _provider_found:
		return
	_provider_found = true
	if Engine.has_singleton("TinyCourierGames"):
		use_provider(Engine.get_singleton("TinyCourierGames"))
