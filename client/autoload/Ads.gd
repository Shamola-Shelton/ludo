extends Node

## AdMob. No ad ever appears during a match:
## - rewarded: the player chooses to watch one for coins (results screen and shop)
## - full-screen after a match, with pauses and a gentle start. Every second one is a "bonus" video
##   that pays coins and can be refused
## - banner at the bottom of the menus (not on the home screen)
## Players who bought "Remove ads" or Premium only keep the rewarded ones.
## The numbers below can be changed for every installed game in Remote Config ("ads").
## data/ads.json holds the ad ids. Test builds show Google's test ads instead, because tapping
## one's own real ads gets an AdMob account closed. Only Android has ads. docs/ADS.md has the plan.

signal changed   # an ad became available or not
signal banner_changed

const DEFAULTS := {
	"on": true,
	"first_match": 3,        # no full-screen ad before this many finished matches
	"every": 2,              # then after every second match
	"gap": 180,              # and never within this many seconds of the last ad
	"bonus": true,           # every second full-screen ad pays coins and can be refused
	"bonus_coins": 40,
	"banner": true,
	"doubles": 10,           # times a day that match coins can be doubled
	"gifts": 5,              # coin gifts a day in the shop
	"gift_coins": 60,
}
const TEST_IDS := {
	"rewarded": "ca-app-pub-3940256099942544/5224354917",
	"interstitial": "ca-app-pub-3940256099942544/1033173712",
	"rewarded_interstitial": "ca-app-pub-3940256099942544/5354046379",
	"banner": "ca-app-pub-3940256099942544/9214589741",
}
const BONUS_COUNTDOWN := 5

var plugin: Object = null     # tests put a stand-in here
var banner_height := 0        # in pixels of the window
var _started := false
var _last_ad_at := -100000.0
var _matches_since := 0
var _bonus_next := false
var _on_reward := Callable()
var _offer: CanvasLayer = null


func _ready() -> void:
	if Engine.has_singleton("LudoAds"):
		use(Engine.get_singleton("LudoAds"))
	LiveConfig.changed.connect(changed.emit)
	DisplayManager.layout_changed.connect(func(_l: bool) -> void:
		if banner_height > 0:
			show_banner())


func use(p: Object) -> void:
	plugin = p
	plugin.connect("ad_reward", _on_ad_reward)
	plugin.connect("ad_closed", _on_ad_closed)
	plugin.connect("ad_ready", func(_kind: String) -> void: changed.emit())
	plugin.connect("banner_height", func(pixels: int) -> void:
		banner_height = pixels
		banner_changed.emit())


func setting(key: String) -> Variant:
	var remote: Variant = JSON.parse_string(LiveConfig.text("ads")) if not LiveConfig.text("ads").is_empty() else null
	var value: Variant = remote.get(key, DEFAULTS[key]) if remote is Dictionary else DEFAULTS[key]
	if DEFAULTS[key] is bool:
		return value if value is bool else DEFAULTS[key]
	return int(value) if value is float or value is int else DEFAULTS[key]


## Nobody asked for these ads, so they can be bought off.
func uninvited() -> bool:
	return plugin != null and _started and bool(setting("on")) and not ProfileStore.no_ads and not ProfileStore.premium


## Called from the home screen. Asks for consent where the law wants it (Google's own form),
## then loads ads. A new player meets the game first.
func start() -> void:
	if plugin == null or _started or not setting("on") or ProfileStore.matches == 0:
		return
	_started = true
	var ids: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ads.json"))
	if OS.is_debug_build():
		ids.merge(TEST_IDS, true)
	plugin.start(JSON.stringify(ids), not ProfileStore.no_ads and not ProfileStore.premium)


# ------------------------------------------------------------------------------
# Rewarded: `kind` is "double" or "gift"
# ------------------------------------------------------------------------------

func rewards_left(kind: String) -> int:
	return maxi(0, int(setting(kind + "s")) - ProfileStore.ads_watched_today(kind))


func can_reward(kind: String) -> bool:
	return plugin != null and _started and setting("on") and rewards_left(kind) > 0 and plugin.isReady("rewarded")


## `on_reward` runs only when the ad was watched to the end.
func show_reward(kind: String, on_reward: Callable) -> void:
	if not can_reward(kind):
		return
	_on_reward = func() -> void:
		ProfileStore.count_ad(kind)
		Telemetry.track("ad_reward", {"kind": kind})
		on_reward.call()
	_before_ad()
	plugin.show("rewarded")


func _on_ad_reward() -> void:
	if _on_reward.is_valid():
		_on_reward.call()
	_on_reward = Callable()


# ------------------------------------------------------------------------------
# Full-screen
# ------------------------------------------------------------------------------

## A match has just ended and its results are about to be read.
func match_ended() -> void:
	_matches_since += 1
	if not uninvited() or ProfileStore.matches < int(setting("first_match")):
		return
	if _matches_since < int(setting("every")) or _now() - _last_ad_at < float(setting("gap")):
		return
	var bonus: bool = _bonus_next and bool(setting("bonus")) and plugin.isReady("rewarded_interstitial")
	if not bonus and not plugin.isReady("interstitial"):
		return
	_matches_since = 0
	_bonus_next = not bonus
	if bonus:
		_offer_bonus()
		return
	Telemetry.track("ad_break")
	_before_ad()
	plugin.show("interstitial")


## Google's rule for this kind of ad: say what is coming and let the player refuse.
func _offer_bonus() -> void:
	var coins := int(setting("bonus_coins"))
	_offer = CanvasLayer.new()
	_offer.layer = 50
	add_child(_offer)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.01, 0.02, 0.06, 0.88)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_offer.add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(820, 0)
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1B2547"), UIStyle.GOLD, 34, 5, 10, 40, 34))
	center.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 26)
	card.add_child(vb)
	vb.add_child(AppScreen.make_label("BONUS VIDEO", 60, UIStyle.GOLD, 12))
	vb.add_child(AppScreen.make_label(tr("+%d COINS") % coins, 80, Color("#7CFF9B"), 12))
	var countdown := AppScreen.make_text("", 34)
	vb.add_child(countdown)
	vb.add_child(AppScreen.make_button("NO THANKS", Color("#3A4670"), 120, 42, _close_offer))
	var offer := _offer
	for left in range(BONUS_COUNTDOWN, 0, -1):
		countdown.text = tr("The video starts in %d") % left
		await get_tree().create_timer(1.0, true, false, true).timeout
		if not is_instance_valid(offer) or offer != _offer:
			return
	_close_offer()
	_on_reward = func() -> void:
		Telemetry.track("ad_reward", {"kind": "bonus"})
		ProfileStore.add_coins(coins)
	_before_ad()
	plugin.show("rewarded_interstitial")


func _close_offer() -> void:
	if _offer != null:
		_offer.queue_free()
		_offer = null


func _before_ad() -> void:
	_last_ad_at = _now()
	AudioServer.set_bus_mute(0, true)


func _on_ad_closed(_kind: String) -> void:
	_last_ad_at = _now()
	AudioServer.set_bus_mute(0, false)
	_on_reward = Callable()
	changed.emit()


# ------------------------------------------------------------------------------
# Banner
# ------------------------------------------------------------------------------

func show_banner() -> void:
	if uninvited() and bool(setting("banner")):
		plugin.showBanner()


## On every change of screen; the next menu asks for it again.
func hide_banner() -> void:
	_close_offer()
	if plugin != null and _started:
		plugin.hideBanner()


## Europe and some US states: players must be able to change their ad choices.
func has_choices() -> bool:
	return plugin != null and _started and plugin.hasChoices()


func show_choices() -> void:
	plugin.showChoices()


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
