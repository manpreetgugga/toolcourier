@tool
extends EditorPlugin
## Adds Google Play Games to Android exports: the TinyCourierGames plugin
## (bin/tiny-courier-games.aar, built from android-games/ with the game's
## Play Games project id) and the Play Games library it needs. Android
## exports must use the Gradle build for any of this to be included.
##
## Without the .aar an export goes ahead as before, with a warning, and the
## game simply has no Play Games (core/PlayGames.gd finds no plugin).

var _export: GamesExport


func _enter_tree() -> void:
	_export = GamesExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null


class GamesExport:
	extends EditorExportPlugin

	## Keep in step with android-games/build.gradle.
	const DEPENDENCIES: Array[String] = ["com.google.android.gms:play-services-games-v2:22.1.0"]
	const LIBRARY: String = "tiny_courier_games/bin/tiny-courier-games.aar"

	static func has_library() -> bool:
		return FileAccess.file_exists("res://addons/" + LIBRARY)

	func _get_name() -> String:
		return "TinyCourierGames"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		if not features.has("android"):
			return
		if not has_library():
			push_warning("Tiny Courier Play Games: no %s, so this export has no Play Games. Build it with ./gradlew copyToAddon in android-games/." % LIBRARY)
		elif not get_option("gradle_build/use_gradle_build"):
			push_warning("Tiny Courier Play Games: turn on Gradle Build in the Android preset, or the export has no Play Games.")

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray([LIBRARY]) if has_library() else PackedStringArray()

	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(DEPENDENCIES) if has_library() else PackedStringArray()
