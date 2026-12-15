@tool
extends EditorPlugin

## Puts Firebase, AdMob, sign-in and purchases into Android builds. See docs/FIREBASE.md, ADS.md and SHOP.md.

var _export: AndroidExport


func _enter_tree() -> void:
	_export = AndroidExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null


class AndroidExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "LudoFirebase"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(["ludo_firebase/ludo-firebase.aar"])

	## Keep in step with firebase/android/build.gradle
	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"com.google.firebase:firebase-analytics:24.0.0",
			"com.google.firebase:firebase-crashlytics:21.1.1",
			"com.google.firebase:firebase-crashlytics-ndk:21.1.1",
			"com.google.firebase:firebase-messaging:26.0.3",
			"com.google.android.libraries.ads.mobile.sdk:ads-mobile-sdk:1.7.0",
			"com.google.android.ump:user-messaging-platform:4.0.0",
			"com.revenuecat.purchases:purchases:11.9.0",
			"androidx.credentials:credentials:1.6.0",
			"androidx.credentials:credentials-play-services-auth:1.6.0",
			"com.google.android.libraries.identity.googleid:googleid:1.2.1",
		])
