extends AppScreen

## Spends coins on looks (hats, dice and boards, shown as they appear in the match) and, under
## COINS, gives free coins and sells things for money. docs/SHOP.md has the rules behind it.

const TABS := [["coins", "COINS"], ["outfit", "HATS"], ["dice", "DICE"], ["theme", "BOARDS"]]
const SOURCES := {"premium": "PREMIUM", "starter_pack": "STARTER PACK"}

var _tab := "outfit"
var _scroll_at := 0


func _ready() -> void:
	_tab = AppRouter.shop_tab
	var refresh := func() -> void: rebuild.call_deferred()
	Ads.changed.connect(refresh)
	Store.changed.connect(refresh)
	NetClient.status_changed.connect(func(_on: bool) -> void: rebuild.call_deferred())
	NetClient.wallet_changed.connect(_on_wallet)
	Store.connect_to_server()
	Store.load_prices()
	super()


## Celebrates gifts and purchases.
func _on_wallet(msg: Dictionary) -> void:
	rebuild()
	if int(msg.get("amount", 0)) > 0:
		AudioManager.play_vault_bank()
		var vb := make_modal("THANK YOU!" if String(msg["got"]) == "bought" else "HERE YOU GO!")
		vb.add_child(Icons.make_rect("coin", Vector2(170, 170)))
		vb.add_child(make_label(tr("+%d COINS") % int(msg["amount"]), 80, Color("#7CFF9B"), 12))
		add_close_button(vb, "OK")
	Store.load_prices()


func go_back() -> void:
	NetClient.disconnect_now()
	super()


func _build(body: VBoxContainer) -> void:
	add_header(body, "SHOP", make_coin_pill(ProfileStore.coins))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 14)
	body.add_child(tabs)
	for t in TABS:
		var kind := String(t[0])
		tabs.add_child(make_button(t[1], UIStyle.GOLD if kind == _tab else Color("#2A3766"), 100, 38, func() -> void:
			_tab = kind
			_scroll_at = 0
			rebuild.call_deferred(), kind == _tab))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	if _tab == "coins":
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation", 22)
		scroll.add_child(list)
		_build_coins(list)
	else:
		_build_items(scroll)
	scroll.set_deferred("scroll_vertical", _scroll_at)
	scroll.get_v_scroll_bar().value_changed.connect(func(v: float) -> void: _scroll_at = int(v))


# ------------------------------------------------------------------------------
# Coins and purchases
# ------------------------------------------------------------------------------

func _build_coins(list: VBoxContainer) -> void:
	list.add_child(_section("FREE COINS"))
	if NetClient.online and not NetClient.wallet.is_empty():
		var gift: Dictionary = NetClient.wallet["gift"]
		var day := int(gift["no"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		list.add_child(row)
		for i in range(7):
			row.add_child(_gift_day(i, i < day or (i == day and not bool(gift["ready"])), i == day and bool(gift["ready"])))
		if bool(gift["ready"]):
			list.add_child(make_button(tr("TODAY'S GIFT: +%d COINS") % int(Wallet.data()["daily"][day]), UIStyle.GOLD, 120, 44, func() -> void: NetClient.send({"t": "gift"}), true))
		var refill: Dictionary = Wallet.data()["refill"]
		if ProfileStore.coins < int(refill["below"]) and int(NetClient.wallet["refills"]) > 0:
			list.add_child(make_button(tr("FREE REFILL: +%d COINS") % int(refill["coins"]), UIStyle.ORANGE, 110, 40, func() -> void: NetClient.send({"t": "refill"})))
	else:
		list.add_child(make_text("Connect to the internet for your daily gift.", 32))
	if Ads.can_reward("gift"):
		var coins := int(Ads.setting("gift_coins"))
		list.add_child(make_button(tr("WATCH AN AD: +%d COINS") % coins + "   (%d)" % Ads.rewards_left("gift"), UIStyle.EMERALD, 110, 40, func() -> void:
			Ads.show_reward("gift", func() -> void:
				ProfileStore.add_coins(coins)
				AudioManager.play_vault_bank())))

	if not Store.available():
		return
	if not ProfileStore.premium:
		list.add_child(_section("PREMIUM"))
		var upgrade := ProfileStore.no_ads
		list.add_child(_offer("premium_upgrade" if upgrade else "premium", "MASTER THIEF",
			"No full-screen ads or banners. Golden hat, dice and board. Your name in gold. Double loot in bot matches.", "icon_royal_treasure", UIStyle.GOLD))
		if not upgrade:
			list.add_child(_offer("remove_ads", "REMOVE ADS", "No full-screen ads or banners. Videos for coins stay, because you choose them.", "icon_shield", UIStyle.COBALT))
	else:
		list.add_child(make_label("YOU ARE A MASTER THIEF", 44, UIStyle.GOLD, 9))

	list.add_child(_section("COINS"))
	if not ProfileStore.starter_bought and ProfileStore.matches >= 5:
		list.add_child(_offer("starter_pack", "STARTER PACK", "1000 coins and the Master Detective hat. Only once.", "icon_gadget_crate", UIStyle.EMERALD))
	var packs := HBoxContainer.new()
	packs.add_theme_constant_override("separation", 16)
	list.add_child(packs)
	for p in [["coins_500", "icon_coin"], ["coins_3000", "icon_gold_bag"], ["coins_8000", "icon_diamond_chest"]]:
		packs.add_child(_coin_pack(String(p[0]), String(p[1])))

	if not ProfileStore.account:
		list.add_child(make_button("SIGN IN WITH GOOGLE", UIStyle.COBALT, 100, 38, Store.sign_in))
		list.add_child(make_text("Keeps your coins and items safe if you lose this phone.", 28))
	else:
		list.add_child(make_button("RESTORE PURCHASES", Color("#3A4670"), 84, 30, Store.restore))
	list.add_child(make_text("Coins are only for this game. They can't be turned into money or given away.", 26, Color("#8D9CCB")))


func _section(title: String) -> Label:
	return make_label(title, 44, UIStyle.GOLD, 9)


func _gift_day(i: int, done: bool, today: bool) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#24386E") if today else Color("#1F2B55"), UIStyle.GOLD if today else Color("#33437A"), 18, 4 if today else 2, 4, 6, 10))
	card.modulate.a = 0.45 if done else 1.0
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vb)
	vb.add_child(make_text(tr("Day %d") % (i + 1), 24))
	vb.add_child(Icons.make_rect("coin", Vector2(54, 54)))
	vb.add_child(make_label(str(int(Wallet.data()["daily"][i])), 34))
	return card


func _price_button(product: String, color: Color) -> Button:
	var b := make_button(String(Store.prices.get(product, "...")), color, 96, 40, Store.buy.bind(product), color == UIStyle.GOLD)
	b.disabled = Store.busy or not Store.prices.has(product)
	return b


func _offer(product: String, title: String, text: String, icon: String, color: Color) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1F2B55"), color, 28, 4, 8, 22, 18))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	card.add_child(row)
	row.add_child(Icons.make_rect(icon.trim_prefix("icon_"), Vector2(140, 140)))
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(vb)
	var heading := make_label(title, 42, color.lightened(0.2), 8)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vb.add_child(heading)
	var details := make_text(text, 29)
	details.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vb.add_child(details)
	var buy := _price_button(product, color)
	buy.size_flags_horizontal = Control.SIZE_SHRINK_END
	buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy.custom_minimum_size.x = 220
	row.add_child(buy)
	return card


func _coin_pack(product: String, icon: String) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1F2B55"), Color("#33437A"), 28, 3, 8, 16, 16))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)
	vb.add_child(Icons.make_rect(icon.trim_prefix("icon_"), Vector2(150, 150)))
	vb.add_child(make_label(str(int(Wallet.data()["products"][product]["coins"])), 52, UIStyle.GOLD, 9))
	vb.add_child(_price_button(product, UIStyle.EMERALD))
	return card


# ------------------------------------------------------------------------------
# Looks
# ------------------------------------------------------------------------------

func _build_items(scroll: ScrollContainer) -> void:
	var grid := GridContainer.new()
	grid.columns = 4 if wide else 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	scroll.add_child(grid)
	for item in Cosmetics.list(_tab):
		# What only money buys is left out where nothing can be bought
		if int(item["price"]) >= 0 or Store.available() or ProfileStore.owns(_tab, String(item["id"])):
			grid.add_child(_item_card(item))


func _item_card(item: Dictionary) -> Control:
	var id := String(item["id"])
	var worn := ProfileStore.equipped_id(_tab) == id
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1F2B55"), UIStyle.GOLD if worn else Color("#33437A"), 28, 5 if worn else 3, 8, 16, 14))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)
	vb.add_child(_preview(item))
	vb.add_child(make_label(item["name"], 30, UIStyle.TEXT_PRIMARY, 7))

	var price := int(item["price"])
	if worn:
		var b := make_button("EQUIPPED", UIStyle.EMERALD, 88, 32, func() -> void: pass)
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(b)
	elif ProfileStore.owns(_tab, id):
		vb.add_child(make_button("USE", UIStyle.COBALT, 88, 34, _take.bind(id)))
	elif price < 0:
		vb.add_child(make_button(String(SOURCES[item["from"]]), Color("#7B4FD0"), 88, 30, func() -> void:
			_tab = "coins"
			_scroll_at = 0
			rebuild.call_deferred()))
	else:
		var b := make_button(str(price), UIStyle.GOLD, 88, 36, _take.bind(id), true)
		b.icon = Icons.get_icon("coin")
		b.add_theme_constant_override("icon_max_width", 46)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = ProfileStore.coins < price
		vb.add_child(b)
	return card


func _take(id: String) -> void:
	var bought := not ProfileStore.owns(_tab, id)
	if ProfileStore.buy_or_equip(_tab, id):
		if bought:
			AudioManager.play_vault_bank()
			Telemetry.track("shop_buy", {"item": _tab + "/" + id})
		rebuild.call_deferred()


## Small live 3D view of the item.
func _preview(item: Dictionary) -> Control:
	var box := SubViewportContainer.new()
	box.stretch = true
	box.custom_minimum_size = Vector2(0, 250)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _tab == "theme":
		return _theme_swatch(item)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	box.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	vp.add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, 28, 0)
	vp.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#C8D2EA")
	env.environment.ambient_light_energy = 0.5
	vp.add_child(env)
	if _tab == "outfit":
		var thief := ThiefModel.create("blue", String(item["id"]))
		thief.rotation.y = 0.35
		vp.add_child(thief)
		cam.size = 1.65
		cam.look_at_from_position(Vector3(0, 1.1, 4), Vector3(0, 0.78, 0))
	else:
		var die := Dice3D.new()
		die.skin = String(item["id"])
		vp.add_child(die)
		die.show_value(6)
		cam.size = 2.0
		cam.look_at_from_position(Vector3(1.6, 3.4, 2.6), Vector3.ZERO)
	return box


func _theme_swatch(item: Dictionary) -> Control:
	var floor_panel := PanelContainer.new()
	floor_panel.custom_minimum_size = Vector2(0, 250)
	var fs := UIStyle.make_panel_style(Color(String(item["floor_b"])), Color(String(item["line"])), 20, 4, 4, 60, 26)
	floor_panel.add_theme_stylebox_override("panel", fs)
	var slab := PanelContainer.new()
	slab.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(String(item["slab"])), Color(String(item["trim"])), 40, 8, 10, 18, 16))
	floor_panel.add_child(slab)
	var homes := GridContainer.new()
	homes.columns = 2
	homes.add_theme_constant_override("h_separation", 10)
	homes.add_theme_constant_override("v_separation", 10)
	slab.add_child(homes)
	for hex in ["#2ECC71", "#F1C40F", "#2E86DE", "#E74C3C"]:
		var home := Panel.new()
		home.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		home.size_flags_vertical = Control.SIZE_EXPAND_FILL
		home.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color(hex), Color(hex).darkened(0.3), 12, 2, 4))
		homes.add_child(home)
	return floor_panel
