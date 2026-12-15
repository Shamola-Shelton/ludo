extends SceneTree

## When are ads shown, and what does watching one pay? Uses a stand-in for the Android plugin.
## Usage: godot --headless --path client -s res://tests/ads_test.gd

class FakeAds extends Object:
	signal ad_ready(kind: String)
	signal ad_reward
	signal ad_closed(kind: String)
	signal banner_height(pixels: int)
	var banner := false
	var ids: Dictionary = {}
	var shown: Array[String] = []
	var started := 0
	var finish := true
	func start(json: String, _full_screen: bool) -> void:
		started += 1
		ids = JSON.parse_string(json)
	func showBanner() -> void: banner = true
	func hideBanner() -> void: banner = false
	func isReady(_kind: String) -> bool: return true
	func hasChoices() -> bool: return false
	func show(kind: String) -> void:
		shown.append(kind)
		if kind.begins_with("rewarded") and finish:
			ad_reward.emit()
		ad_closed.emit(kind)

var _failed := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("[ok]   " if ok else "[FAIL] ") + what)
	_failed += 0 if ok else 1


func _run() -> void:
	var ads := root.get_node("Ads")
	var profile := root.get_node("ProfileStore")
	var live := root.get_node("LiveConfig")
	var fake := FakeAds.new()
	ads.use(fake)
	for key in ["matches", "coins", "ads_day", "ads_watched", "earned_today"]:
		profile.set(key, {} if key == "ads_watched" else 0)
	profile.no_ads = false
	profile.premium = false

	ads.start()
	_check(fake.started == 0, "a new player gets no ads and no consent question")
	for m in range(2):
		profile.matches += 1
		ads.start()
		ads.match_ended()
	_check(fake.started == 1, "ads load once, after the first match")
	_check(String(fake.ids["app_id"]).contains("7925163364817373"), "our own AdMob app")
	_check(["rewarded", "interstitial", "rewarded_interstitial", "banner"].all(func(k: String) -> bool: return String(fake.ids[k]).contains("3940256099942544")), "test builds only show Google's test ads")
	_check(fake.shown.is_empty(), "no full-screen ad after the first two matches")
	profile.matches += 1
	ads.match_ended()
	_check(fake.shown == ["interstitial"], "the first one comes after match 3")
	for m in range(4):
		profile.matches += 1
		ads.match_ended()
	_check(fake.shown.size() == 1, "not again within three minutes")
	ads._last_ad_at -= 1000.0
	ads.match_ended()
	_check(ads._offer != null and fake.shown.size() == 1, "the second one asks first")
	ads._close_offer()
	await create_timer(1.2).timeout
	_check(fake.shown.size() == 1 and profile.coins == 0, "NO THANKS means no ad")
	ads._last_ad_at -= 1000.0
	ads.match_ended()
	ads.match_ended()
	_check(fake.shown.size() == 2, "again after the pause")
	ads._last_ad_at -= 1000.0
	ads.match_ended()
	ads.match_ended()
	await create_timer(5.5).timeout
	_check(fake.shown[-1] == "rewarded_interstitial" and profile.coins == 40, "the bonus video pays coins")
	profile.coins = 0
	fake.shown.pop_back()
	ads._last_ad_at -= 1000.0
	ads.match_ended()
	_check(fake.shown.size() == 2, "only after every second match")

	fake.shown.clear()
	ads.show_reward("gift", func() -> void: profile.add_coins(60))
	_check(profile.coins == 60 and ads.rewards_left("gift") == 4, "a watched ad pays once and counts")
	fake.finish = false
	ads.show_reward("gift", func() -> void: profile.add_coins(60))
	_check(profile.coins == 60 and ads.rewards_left("gift") == 4, "an ad closed early pays nothing")
	fake.finish = true
	for i in range(9):
		ads.show_reward("gift", func() -> void: profile.add_coins(60))
	ads.show_banner()
	_check(fake.banner, "menus have a banner")
	ads.hide_banner()
	_check(not fake.banner, "and it goes away")
	profile.no_ads = true
	fake.shown.clear()
	ads.show_banner()
	ads._last_ad_at -= 1000.0
	ads.match_ended()
	ads.match_ended()
	_check(not fake.banner and fake.shown.is_empty() and ads.can_reward("double"), "'Remove ads' keeps only the ads that players choose")
	profile.no_ads = false
	_check(profile.coins == 300 and not ads.can_reward("gift"), "five gifts a day, not more")
	_check(ads.can_reward("double"), "doubling has its own count")
	ads._last_ad_at = ads._now()
	ads.match_ended()
	_check(not fake.shown.has("interstitial"), "no full-screen ad right after a watched one")
	profile.ads_day -= 1
	_check(ads.rewards_left("gift") == 5, "the count starts again the next day")

	live.values = {"ads": '{"gifts": 1, "gap": 0, "every": 1, "on": true}'}
	_check(ads.setting("gifts") == 1 and ads.setting("doubles") == 10, "Remote Config changes single numbers")
	live.values = {"ads": "broken"}
	_check(ads.setting("gifts") == 5, "a broken setting is ignored")
	live.values = {"ads": '{"on": false}'}
	ads._last_ad_at -= 1000.0
	fake.shown.clear()
	ads.match_ended()
	ads.match_ended()
	_check(fake.shown.is_empty() and not ads.can_reward("gift"), "one switch turns all ads off")
	_check(not AudioServer.is_bus_mute(0), "sound is back")
	print("[OK] ads" if _failed == 0 else "[FAIL] ads: %d" % _failed)
	quit(mini(_failed, 1))
