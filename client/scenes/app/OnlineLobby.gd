extends AppScreen

## Play with friends. Two ways in, one set of rooms:
## - same Wi-Fi: this phone hosts and the 7-letter code is its local address (always available)
## - internet: 5-letter room codes and ranked quick match (shown once a server address is set)

var _size := 4
var _busy := ""            # what we are waiting for, shown instead of the buttons
var _typed := ""
var _countdown_lbl: Label = null
var _starts_at := 0.0


func _ready() -> void:
	NetClient.room_changed.connect(_on_room)
	NetClient.failed.connect(func(text: String) -> void:
		# Without internet the same Wi-Fi still works, so the first connection may fail quietly
		if not _busy.is_empty() or not NetClient.room.is_empty():
			_on_failed(text))
	NetClient.status_changed.connect(func(_on: bool) -> void: rebuild.call_deferred())
	NetClient.wallet_changed.connect(func(_msg: Dictionary) -> void: rebuild.call_deferred())
	if NetClient.room.is_empty():
		Store.connect_to_server()   # shows the real balance
	super()


func _on_room(room: Dictionary) -> void:
	_busy = ""
	_starts_at = Time.get_ticks_msec() / 1000.0 + float(room.get("starts_in", 0.0))
	rebuild.call_deferred()


func _on_failed(text: String) -> void:
	_busy = ""
	if NetClient.room.is_empty() and NetClient.local_server != null:
		NetClient.stop_hosting()
	rebuild()
	var vb := make_modal("OOPS!")
	vb.add_child(make_text(text, 38))
	add_close_button(vb, "OK")


func go_back() -> void:
	if not NetClient.room.is_empty() or not _busy.is_empty():
		NetClient.leave_room()
		NetClient.disconnect_now()
		_busy = ""
		rebuild.call_deferred()
	else:
		NetClient.disconnect_now()
		AppRouter.go_to_main_menu()


func _build(body: VBoxContainer) -> void:
	_countdown_lbl = null
	if not NetClient.room.is_empty():
		_build_room(body)
	elif not _busy.is_empty():
		add_header(body, "PLAY ONLINE")
		body.add_child(_gap())
		body.add_child(make_label(_busy, 46))
		body.add_child(_gap())
	else:
		_build_entry(body)


func _gap() -> Control:
	var g := Control.new()
	g.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return g


func _build_entry(body: VBoxContainer) -> void:
	add_header(body, "PLAY ONLINE", make_coin_pill(ProfileStore.coins))
	var who := HBoxContainer.new()
	who.add_theme_constant_override("separation", 16)
	body.add_child(who)
	who.add_child(Icons.make_rect("avatar_blue", Vector2(110, 110)))
	var field := make_field("Your name", ProfileStore.player_name, 14, 44)
	field.text_changed.connect(func(t: String) -> void:
		ProfileStore.player_name = GameServer.clean_name(t) if not t.strip_edges().is_empty() else ""
		ProfileStore.save()
	)
	who.add_child(field)

	var sizes := HBoxContainer.new()
	sizes.add_theme_constant_override("separation", 16)
	body.add_child(sizes)
	for s in [[4, "4 CREWS"], [2, "1 V 1"]]:
		var n := int(s[0])
		sizes.add_child(make_button(s[1], UIStyle.COBALT if _size == n else Color("#2A3766"), 96, 40, func() -> void:
			_size = n
			rebuild.call_deferred()))

	var columns := BoxContainer.new()
	columns.vertical = not wide
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 24)
	body.add_child(columns)

	var has_server := not NetClient.public_url().is_empty()
	if has_server:
		var open := LiveConfig.online_open()
		var net := _panel(columns, "INTERNET", "Closed for maintenance. Please come back soon." if not open else "Season rank: %s  %d" % [tr(ProfileStore.rank_name()), ProfileStore.rating])
		if open:
			var quick := make_button(tr("QUICK MATCH") + "   %d" % Wallet.entry(), UIStyle.GOLD, 130, 52, _quick, true)
			quick.icon = Icons.get_icon("coin")
			quick.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			quick.add_theme_constant_override("icon_max_width", 60)
			net.add_child(quick)
			net.add_child(make_text(_prize_text(Wallet.prizes(_size)), 30, UIStyle.GOLD))
			net.add_child(make_button("CREATE ROOM", UIStyle.EMERALD, 110, 42, func() -> void:
				_begin("Opening a room...", func() -> void: NetClient.create_room(_size))))

	var wifi := _panel(columns, "SAME WI-FI", "One phone hosts. Friends on the same Wi-Fi join with its code.")
	wifi.add_child(make_button("HOST ON THIS DEVICE", UIStyle.ORANGE, 120, 44, func() -> void:
		_busy = "Opening a room..."
		if NetClient.host_on_wifi(_size):
			rebuild.call_deferred()))

	var join := _panel(columns, "JOIN A FRIEND", "Type the code from your friend's screen.")
	var code := make_field("CODE", _typed, 7, 60)
	code.text_changed.connect(func(t: String) -> void:
		_typed = t.to_upper()
		var caret := code.caret_column
		code.text = _typed
		code.caret_column = caret
	)
	var go := func() -> void:
		var c := _typed.strip_edges()
		if c.length() == 7:
			if NetClient.join_on_wifi(c):
				_busy = "Joining..."
				rebuild.call_deferred()
			else:
				_on_failed(tr("That is not a valid code."))
		elif c.length() == 5 and has_server:
			_begin("Joining...", func() -> void: NetClient.join_room(c))
		else:
			_on_failed(tr("That is not a valid code."))
	code.text_submitted.connect(func(_t: String) -> void: go.call())
	join.add_child(code)
	join.add_child(make_button("JOIN", UIStyle.COBALT, 110, 46, go))


static func _prize_text(prizes: Array) -> String:
	if prizes.size() == 1:
		return TranslationServer.translate("The winner gets %d coins") % int(prizes[0])
	return TranslationServer.translate("1st place gets %d coins, 2nd place %d") % [int(prizes[0]), int(prizes[1])]


func _quick() -> void:
	if ProfileStore.coins >= Wallet.entry():
		_begin("Finding rivals...", func() -> void: NetClient.quick_match(_size))
		return
	var vb := make_modal("NOT ENOUGH COINS")
	vb.add_child(make_text(tr("A quick match costs %d coins. You can get free coins in the shop. Rooms with friends and bot matches are always free.") % Wallet.entry(), 38, Color.WHITE))
	vb.add_child(make_button("GET COINS", UIStyle.GOLD, 120, 46, func() -> void: AppRouter.go_to_shop("coins"), true))
	vb.add_child(make_button("CLOSE", Color("#3A4670"), 84, 32, close_modal))


func _begin(wait_text: String, what: Callable) -> void:
	_busy = wait_text
	NetClient.connect_to(NetClient.public_url())
	what.call()
	rebuild.call_deferred()


func _panel(parent: Control, title: String, text: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#1F2B55"), Color("#33437A"), 30, 3, 8, 26, 20))
	parent.add_child(card)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 16)
	card.add_child(vb)
	vb.add_child(make_label(title, 44, UIStyle.GOLD, 9))
	vb.add_child(make_text(text, 30))
	return vb


func _build_room(body: VBoxContainer) -> void:
	var room := NetClient.room
	var quick := bool(room["quick"])
	var size := int(room["size"])
	var members: Array = room["members"]
	add_header(body, "QUICK MATCH" if quick else "YOUR ROOM")
	if quick:
		_countdown_lbl = make_label("", 40)
		body.add_child(_countdown_lbl)
		if room.has("entry"):
			body.add_child(make_text(tr("Entry: %d coins") % int(room["entry"]) + ".  " + _prize_text(room["prizes"]), 32, UIStyle.GOLD))
	else:
		var code := NetClient.lan_code() if NetClient.local_server != null else String(room["code"])
		if code != "LAN":
			body.add_child(make_text("Friends join with this code:", 34))
			var row := HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			row.add_theme_constant_override("separation", 24)
			body.add_child(row)
			row.add_child(make_label(code, 110, UIStyle.GOLD, 18))
			var copy := make_button("COPY", UIStyle.COBALT, 90, 34, func() -> void: DisplayServer.clipboard_set(code))
			copy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			copy.custom_minimum_size.x = 170
			row.add_child(copy)
		if NetClient.local_server != null:
			body.add_child(make_text("Keep the game open on this device: it runs the match.", 28))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	body.add_child(grid)
	for i in range(size):
		var filled := i < members.size()
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UIStyle.make_panel_style(Color("#24386E") if filled else Color("#192247"), Color("#4A68B8") if filled else Color("#2A3766"), 30, 4, 8, 18, 14))
		grid.add_child(card)
		var vb := VBoxContainer.new()
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(vb)
		if filled:
			var m: Dictionary = members[i]
			vb.add_child(Icons.make_rect("avatar_blue", Vector2(130, 130)))
			vb.add_child(make_label(String(m["name"]), 42, UIStyle.GOLD if bool(m.get("gold", false)) else UIStyle.TEXT_PRIMARY))
			vb.add_child(make_text("Host" if bool(m["host"]) else ("Ready" if bool(m["online"]) else "Offline"), 28))
		else:
			vb.add_child(make_text("Waiting for a player..." if quick else "Empty: a bot will play", 30, Color("#8D9CCB")))

	if not quick:
		if bool(room["host"]):
			body.add_child(make_button("START THE HEIST", UIStyle.GOLD, 150, 58, func() -> void: NetClient.start_match(), true))
		else:
			body.add_child(make_label("Waiting for the host to start", 40))


func _process(_delta: float) -> void:
	if _countdown_lbl != null:
		var left := maxi(0, ceili(_starts_at - Time.get_ticks_msec() / 1000.0))
		_countdown_lbl.text = tr("Starting in %d") % left if left > 0 else tr("Starting...")
