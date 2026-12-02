extends SceneTree
## Renders the Play Games achievement icons from the game itself: a clay
## close-up for each, like the app icon (tools/make_icon.gd). Writes into
## res://docs/play-games/achievements/:
##
##   <name>.png   512 x 512, opaque, one per achievement (the import's icons)
##   preview.png  every icon with its name, points and whether it is hidden,
##                then all of them at list size cropped round, and in grey
##                (as a locked one may show); not part of the import
##
## The level milestones are the courier and a growing pile of parcels, the
## star counts gold stars, and each world's two the courier on its ground,
## under its sky, among its props, with three gold stars above for Perfect.
##
## Needs a renderer (not --headless):
##   godot --path . -s res://tools/make_achievement_icons.gd

const SIZE: int = 512
## Drawn at twice the size and scaled down, for smooth edges.
const RENDER: int = 1024
const OUT: String = "res://docs/play-games/achievements"
const LEVEL_FILE: String = "user://achievement_icon.json"
## Where the camera looks from (towards the subject), a little higher than
## the app icon's.
const VIEW := Vector3(-0.42, 0.36, 1.0)
## Lower for Perfect, so its stars stand against the sky, not the ground.
const LOW_VIEW := Vector3(-0.42, 0.2, 1.0)
## The subject's bounds span at most this share of the picture, measured as a
## circle round its middle, so the icon stays whole if it is shown round.
const FILL: float = 0.9
## The stars' gold: a shade deeper than the menus' flat stars, which clay
## shading under the sun would wash out.
const GOLD := Color("#F4B23A")
const CREAM := Color("#FFF1DC")
const LILAC := Color("#B9AEE0")
const BACKDROP := Color("#2B2838")
const PARCEL_COLORS: Array[StringName] = [&"red", &"blue", &"yellow", &"green"]
## Parcels' footprint and stacking height (PropFactory.parcel).
const PARCEL_STEP: float = 0.37
const PARCEL_HEIGHT: float = 0.285

## Name, points, hidden until its world opens, and the picture: what it shows
## and for which size or world.
const ACHIEVEMENTS: Array = [
	["First Delivery", 5, false, "pile", 1],
	["On the Round", 10, false, "pile", 2],
	["Regular Route", 20, false, "pile", 3],
	["Seasoned Courier", 35, false, "pile", 4],
	["Postmaster", 50, false, "summit", 5],
	["First Class", 5, false, "podium", 0],
	["Star Stamps", 10, false, "stamps", 0],
	["Sack of Stars", 25, false, "heap", 0],
	["Special Delivery", 45, false, "giant", 0],
	["Meadow Round", 30, false, "round", 1],
	["Harbour Round", 30, false, "round", 2],
	["Old Town Round", 30, false, "round", 3],
	["Orchard Round", 35, false, "round", 4],
	["Blossom Valley Round", 35, true, "round", 5],
	["Sunflower Fields Round", 40, true, "round", 6],
	["Frost Peaks Round", 45, true, "round", 7],
	["Perfect Meadow", 40, false, "perfect", 1],
	["Perfect Harbour", 40, false, "perfect", 2],
	["Perfect Old Town", 40, false, "perfect", 3],
	["Perfect Orchard", 45, false, "perfect", 4],
	["Perfect Blossom Valley", 45, true, "perfect", 5],
	["Perfect Sunflower Fields", 50, true, "perfect", 6],
	["Perfect Frost Peaks", 55, true, "perfect", 7],
]
## The ground for the milestones and star counts: plain meadow grass.
const PLAIN: Dictionary = {"palette": "meadow", "top": "grass", "under": "dirt"}
## Each world's ground, sky and the props its levels use most, round the
## courier (which stands at [1, 1, 2]); "perfect_props" in their place for
## Perfect, where tall gold or orange props behind the courier would hide its
## stars; "blocks" replace or add to the ground,
## and "water_from" turns the ground from that row forwards to water.
const WORLDS: Dictionary = {
	1: {
		"palette": "meadow", "top": "grass", "under": "dirt",
		"props": [[2, 1, 1, "tree_tall"], [0, 1, 1, "bush"], [-1, 1, 0, "tree_small", 20], [2, 1, 2, "rock"]],
	},
	2: {
		"palette": "harbor", "top": "stone", "under": "stone", "water_from": 3,
		"props": [[2, 1, 1, "lamp_post"], [0, 1, 1, "crate"], [-1, 1, 1, "crate", 20], [1, 1, 0, "flag"]],
	},
	3: {
		"palette": "old_town", "top": "stone", "under": "brick",
		"blocks": [
			[-2, 1, -2, "brick"], [-1, 1, -2, "brick"], [0, 1, -2, "brick"], [1, 1, -2, "brick"],
			[2, 1, -2, "brick"], [3, 1, -2, "brick"], [4, 1, -2, "brick"],
		],
		"props": [[2, 1, 1, "lamp_post"], [0, 1, 1, "bush"], [1, 2, -2, "flag"]],
	},
	4: {
		"palette": "orchard", "top": "autumn_grass", "under": "dirt",
		"props": [[2, 1, 1, "tree_small", 30], [0, 1, 1, "pumpkin"], [0, 1, 2, "leaf_pile"], [1, 1, 0, "tree_tall"]],
		"perfect_props": [
			[3, 1, 1, "tree_small", 30], [-1, 1, 0, "tree_tall"], [0, 1, 1, "pumpkin"], [0, 1, 2, "leaf_pile"],
			[2, 1, 1, "pumpkin", 40],
		],
	},
	5: {
		"palette": "blossom_valley", "top": "grass", "under": "dirt",
		"props": [[2, 1, 1, "tree_small"], [0, 1, 1, "fence"], [1, 1, 0, "tree_tall", 40], [0, 1, 2, "bush"]],
	},
	6: {
		"palette": "sunflower_fields", "top": "grass", "under": "dirt",
		"props": [
			[2, 1, 1, "sunflower"], [0, 1, 1, "hay_bale"], [1, 1, 0, "sunflower", 30],
			[2, 1, 2, "sunflower", 60], [-1, 1, 1, "sunflower", 15],
		],
		"perfect_props": [
			[3, 1, 1, "sunflower"], [0, 1, 1, "hay_bale"], [0, 1, 2, "sunflower", 30],
			[3, 1, 2, "sunflower", 60], [-1, 1, 1, "sunflower", 15], [2, 1, 1, "hay_bale", 90],
		],
	},
	7: {
		"palette": "frost_peaks", "top": "snow", "under": "slate",
		"props": [[2, 1, 1, "tree_tall"], [0, 1, 1, "snowman"], [2, 1, 2, "ice_crystal"], [0, 1, 0, "igloo"]],
	},
}
## The contact sheet's layout.
const COLUMNS: int = 6
const CARD := Vector2i(200, 222)
const THUMB: int = 160
const SMALL: int = 46
const MARGIN: int = 24

var _viewport: SubViewport
var _level: Level
var _camera: Camera3D
## Turn about the vertical that faces the camera, and the camera's right and
## the way towards it along the ground: rows of parcels and standing stars
## face it square on.
var _yaw: float
var _right: Vector3
var _forward: Vector3
## Where the camera looks from for the picture being made.
var _view: Vector3 = VIEW


func _initialize() -> void:
	Settings.use_file("user://test_settings.json")
	Progress.use_file("user://test_progress.json")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_forward = Vector3(VIEW.x, 0.0, VIEW.z).normalized()
	_yaw = atan2(_forward.x, _forward.z)
	_right = Vector3(_forward.z, 0.0, -_forward.x)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(RENDER, RENDER)
	_viewport.msaa_3d = Viewport.MSAA_8X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	_run()


func _run() -> void:
	var icons: Array[Image] = []
	for entry: Array in ACHIEVEMENTS:
		var image: Image = await _render(entry)
		if image == null:
			quit(1)
			return
		var path: String = ProjectSettings.globalize_path(OUT.path_join(file_name(entry[0])))
		print("%s: %s" % [path, error_string(image.save_png(path))])
		icons.append(image)
	_viewport.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LEVEL_FILE))
	await _contact_sheet(icons)
	quit()


## The icon's file name: "First Delivery" -> "first-delivery.png".
static func file_name(achievement: String) -> String:
	return achievement.to_lower().replace(" ", "-") + ".png"


## Builds [param entry]'s scene and returns its picture (null if its level
## does not load).
func _render(entry: Array) -> Image:
	var kind: String = entry[3]
	var argument: int = entry[4]
	var themed: bool = kind in ["round", "perfect"]
	var file := FileAccess.open(LEVEL_FILE, FileAccess.WRITE)
	file.store_string(JSON.stringify(_level_json(WORLDS[argument] if themed else PLAIN, kind == "perfect")))
	file.close()
	_level = (load("res://game/Level.tscn") as PackedScene).instantiate()
	_level.level_path = LEVEL_FILE
	_level.show_hud = false
	_level.interactive = false
	_viewport.add_child(_level)
	await _frames(10)
	if _level.data == null or not _level.data.is_valid():
		push_error("%s: %s" % [entry[0], "; ".join(_level.data.errors) if _level.data else "did not load"])
		return null
	_level._exit.visible = false
	for particles: Node in _level.find_children("*", "CPUParticles3D", true, false):
		(particles as Node3D).visible = false
	_camera = Camera3D.new()
	_camera.fov = 30.0
	_camera.attributes = CameraAttributesPractical.new()
	_level.add_child(_camera)
	_camera.make_current()

	var extras := Node3D.new()
	extras.name = "Extras"
	_level.add_child(extras)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(entry[0])
	var courier: Courier = _level.courier
	courier.set_carried([&"red"])
	var at: Vector3 = courier.position
	match kind:
		"pile":
			_pile(extras, at + _right * (0.55 + 0.185 * argument) - _forward * 0.2, argument, rng)
		"summit":
			courier.position.y = _pile(extras, at, argument, rng)
		"podium":
			courier.visible = false
			_podium(extras, at)
		"stamps":
			courier.visible = false
			_stamps(extras, at)
		"heap":
			courier.visible = false
			_heap(extras, at, rng)
		"giant":
			_giant(extras, at + _right * 0.95 - _forward * 0.35)
		"perfect":
			_crown(extras, _bounds([courier]))
	_view = LOW_VIEW if kind == "perfect" else VIEW
	var box: AABB = _bounds([courier, extras])
	if kind == "round":
		# Room for the props behind.
		box = box.grow(0.3).expand(box.get_center() + Vector3.UP * 1.2)
	_aim(box.grow(0.08))
	var image: Image = await _capture()
	_level.queue_free()
	await _frames(2)
	return image


## A 7 x 7 island of [param island]'s ground and props (wider than the
## picture; its Perfect ones if [param perfect]), the courier near its middle
## and the exit (hidden) behind.
func _level_json(island: Dictionary, perfect: bool) -> Dictionary:
	var cells: Dictionary = {}
	for x in range(-2, 5):
		for z in range(-2, 5):
			cells[Vector3i(x, -1, z)] = island["under"]
			cells[Vector3i(x, 0, z)] = &"water" if z >= island.get("water_from", 99) else island["top"]
	for block: Array in island.get("blocks", []):
		cells[Vector3i(block[0], block[1], block[2])] = block[3]
	var blocks: Array = []
	for cell: Vector3i in cells:
		blocks.append([cell.x, cell.y, cell.z, cells[cell]])
	return {
		"name": "Achievement icon", "world": 1, "palette": island["palette"], "blocks": blocks,
		"props": island.get("perfect_props" if perfect and island.has("perfect_props") else "props", []), "start": [1, 1, 2], "exit": [4, 1, -1], "stars": [1, 1, 1],
	}


## A pyramid of parcels one deep and [param rows] wide at the bottom, the
## middle of its base at [param base], its face to the camera. Returns the
## height of its top.
func _pile(extras: Node3D, base: Vector3, rows: int, rng: RandomNumberGenerator) -> float:
	var count: int = 0
	for row in rows:
		var across: int = rows - row
		for i in across:
			var parcel := _parcel(PARCEL_COLORS[count % PARCEL_COLORS.size()])
			count += 1
			parcel.position = base + _right * (i - (across - 1) * 0.5) * PARCEL_STEP + Vector3.UP * row * PARCEL_HEIGHT
			parcel.rotation.y = _yaw + rng.randf_range(-0.12, 0.12)
			extras.add_child(parcel)
	return base.y + rows * PARCEL_HEIGHT


## Three gold stars standing at [param at], the middle one biggest.
func _podium(extras: Node3D, at: Vector3) -> void:
	for i in 3:
		var size: float = 1.0 if i == 1 else 0.72
		var star := _gold_star(size, 0.2)
		star.position = at + _right * (i - 1) * 0.8 - _forward * absf(i - 1) * 0.15 + Vector3.UP * size * 0.45
		star.rotation.y = _yaw
		extras.add_child(star)


## A big blue parcel at [param at] with three gold stars stuck on its front.
func _stamps(extras: Node3D, at: Vector3) -> void:
	var scale: float = 3.0
	var box := _parcel(&"blue")
	box.scale = Vector3.ONE * scale
	box.position = at
	box.rotation.y = _yaw
	extras.add_child(box)
	var front: Vector3 = _forward * (0.17 * scale + 0.025)
	for i in 3:
		var size: float = 0.34 if i == 1 else 0.26
		var star := _gold_star(size, 0.05)
		star.position = at + front + _right * (i - 1) * 0.33 + Vector3.UP * (0.14 * scale + (0.08 if i == 1 else -0.02))
		star.rotation.y = _yaw
		extras.add_child(star)


## A pile of gold stars at [param at], four wide at the bottom, each leaning
## its own way.
func _heap(extras: Node3D, at: Vector3, rng: RandomNumberGenerator) -> void:
	var size: float = 0.44
	for row in 4:
		var across: int = 4 - row
		for i in across:
			var star := _gold_star(size, 0.12)
			star.position = at + _right * (i - (across - 1) * 0.5) * size * 0.82 \
					- _forward * row * 0.08 + Vector3.UP * (size * 0.45 + row * size * 0.62)
			star.basis = Basis(Vector3.UP, _yaw + rng.randf_range(-0.3, 0.3)) \
					* Basis(Vector3.BACK, rng.randf_range(-0.35, 0.35)) * Basis(Vector3.RIGHT, rng.randf_range(-0.2, 0.2))
			extras.add_child(star)


## A giant gold star standing at [param at].
func _giant(extras: Node3D, at: Vector3) -> void:
	var size: float = 1.3
	var star := _gold_star(size, 0.26, 0.08)
	star.position = at + Vector3.UP * size * 0.45
	star.rotation.y = _yaw
	extras.add_child(star)


## Three gold stars in a fan just above [param below] (the courier), a
## little in front of it so the props behind do not cross them.
func _crown(extras: Node3D, below: AABB) -> void:
	var middle := Vector3(below.get_center().x, below.end.y + 0.4, below.get_center().z) + _forward * 0.35
	for i in 3:
		var size: float = 0.56 if i == 1 else 0.44
		# Lit from within and casting no shadow: an award over the scene, which
		# stands out even against Orchard's gold.
		var star := _gold_star(size, 0.13, 0.3)
		star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		star.position = middle + _right * (i - 1) * 0.56 + Vector3.UP * (0.12 if i == 1 else -0.02)
		star.basis = Basis(Vector3.UP, _yaw) * Basis(Vector3.BACK, -(i - 1) * 0.28)
		extras.add_child(star)


func _parcel(color: StringName) -> MeshInstance3D:
	var parcel := MeshInstance3D.new()
	parcel.mesh = PropFactory.parcel(color)
	return parcel


## A clay star [param size] across, standing in the XY plane (its face
## towards +Z), its lowest points [code]0.45 * size[/code] below its middle.
func _gold_star(size: float, depth: float, glow: float = 0.0) -> MeshInstance3D:
	var profile := PackedVector2Array()
	for point: Vector2 in ParcelSymbol.outline(&"star"):
		profile.append(point * size)
	var star := MeshInstance3D.new()
	# A bevel wider than the rounded tips would fold the faces over (and
	# leave the star hollow), so it keeps to a share of the size.
	star.mesh = ClayShapes.extrusion(profile, depth, minf(depth * 0.4, size * 0.025), 3)
	star.material_override = ClayShapes.material(GOLD, glow)
	return star


## The world-space bounds of what is shown under [param holders] (hidden
## parts, particles and contact shadows left out).
func _bounds(holders: Array[Node]) -> AABB:
	var box := AABB()
	var first: bool = true
	for holder: Node in holders:
		var shapes: Array[Node] = holder.find_children("*", "GeometryInstance3D", true, false)
		if holder is GeometryInstance3D:
			shapes.append(holder)
		for shape: Node in shapes:
			var instance := shape as GeometryInstance3D
			if not instance.is_visible_in_tree() or instance is CPUParticles3D or instance.name == &"BlobShadow":
				continue
			var shape_box: AABB = instance.global_transform * instance.get_aabb()
			box = shape_box if first else box.merge(shape_box)
			first = false
	return box


## Points the camera along [member _view] at [param box]'s middle, as close
## as keeps every corner within [constant FILL] of the picture.
func _aim(box: AABB) -> void:
	var center: Vector3 = box.get_center()
	var near: float = 0.5
	var far: float = 80.0
	for i in 40:
		var distance: float = (near + far) * 0.5
		_point(center, distance)
		if _reach(box) > FILL * 0.5 * RENDER:
			near = distance
		else:
			far = distance
	_point(center, far)


func _point(center: Vector3, distance: float) -> void:
	_camera.global_position = center + _view.normalized() * distance
	_camera.look_at(center)


## How far [param box]'s furthest corner falls from the picture's middle, in
## pixels.
func _reach(box: AABB) -> float:
	var middle := Vector2(RENDER, RENDER) * 0.5
	var reach: float = 0.0
	for i in 8:
		reach = maxf(reach, _camera.unproject_position(box.get_endpoint(i)).distance_to(middle))
	return reach


func _capture() -> Image:
	# No blink in the picture.
	_level.courier._blink_in = 100.0
	await _frames(30)
	var image: Image = _viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return image


## Every icon with its name, points and whether it is hidden, then all of
## them at list size, round, and the same in grey.
func _contact_sheet(icons: Array[Image]) -> void:
	var rows: int = ceili(icons.size() / float(COLUMNS))
	var strips: int = 70 + rows * CARD.y + 6
	var sheet := SubViewport.new()
	sheet.size = Vector2i(MARGIN * 2 + COLUMNS * CARD.x, strips + 2 * (34 + SMALL) + MARGIN)
	sheet.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(sheet)
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP
	backdrop.size = Vector2(sheet.size)
	sheet.add_child(backdrop)
	var total: int = 0
	for entry: Array in ACHIEVEMENTS:
		total += entry[1]
	_text(sheet, "Tiny Courier achievements: %d icons, %d points" % [icons.size(), total], Vector2(MARGIN, 18), 22, CREAM)
	for i in icons.size():
		var entry: Array = ACHIEVEMENTS[i]
		var corner := Vector2(MARGIN + (i % COLUMNS) * CARD.x, 70 + floori(float(i) / COLUMNS) * CARD.y)
		_picture(sheet, _scaled(icons[i], THUMB), corner)
		_text(sheet, entry[0], corner + Vector2(0, THUMB + 6), 14, CREAM)
		_text(sheet, "%d pts, %s" % [entry[1], "hidden" if entry[2] else "revealed"], corner + Vector2(0, THUMB + 26), 13, LILAC)
	_text(sheet, "At list size (%d px), cropped round" % SMALL, Vector2(MARGIN, strips), 14, CREAM)
	_text(sheet, "In grey, as a locked one may show", Vector2(MARGIN, strips + 34 + SMALL), 14, CREAM)
	for i in icons.size():
		var small: Image = _round(_scaled(icons[i], SMALL))
		var x: float = MARGIN + i * (SMALL + 4)
		_picture(sheet, small, Vector2(x, strips + 26))
		_picture(sheet, _grey(small), Vector2(x, strips + 60 + SMALL))
	await _frames(4)
	var image: Image = sheet.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var path: String = ProjectSettings.globalize_path(OUT.path_join("preview.png"))
	print("%s: %s" % [path, error_string(image.save_png(path))])


func _text(parent: Node, text: String, at: Vector2, size: int, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.position = at
	label.add_theme_font_override(&"font", Ui.bold_font())
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_color", color)
	parent.add_child(label)


func _picture(parent: Node, image: Image, at: Vector2) -> void:
	var rect := TextureRect.new()
	rect.texture = ImageTexture.create_from_image(image)
	rect.position = at
	parent.add_child(rect)


func _scaled(image: Image, size: int) -> Image:
	var copy: Image = image.duplicate()
	copy.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return copy


## [param image] inside a circle, its corners clear (the edge smoothed).
func _round(image: Image) -> Image:
	var copy: Image = image.duplicate()
	copy.convert(Image.FORMAT_RGBA8)
	var radius: float = copy.get_width() * 0.5
	for y in copy.get_height():
		for x in copy.get_width():
			var distance: float = Vector2(x + 0.5, y + 0.5).distance_to(Vector2(radius, radius))
			var color: Color = copy.get_pixel(x, y)
			color.a = clampf(radius - distance, 0.0, 1.0)
			copy.set_pixel(x, y, color)
	return copy


func _grey(image: Image) -> Image:
	var copy: Image = image.duplicate()
	for y in copy.get_height():
		for x in copy.get_width():
			var color: Color = copy.get_pixel(x, y)
			var value: float = color.get_luminance()
			copy.set_pixel(x, y, Color(value, value, value, color.a))
	return copy


func _frames(count: int) -> void:
	for i in count:
		await process_frame
