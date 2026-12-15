extends Node

## Signing in with Google and buying things with money. Only Android can do both; elsewhere
## available() is false and the buttons don't appear. The phone decides nothing: our server checks
## the sign-in with Google and the payments with RevenueCat, then sends the new balance.
## docs/SHOP.md describes the whole path.

signal changed                                  # prices arrived, a purchase started or ended
signal notice(title: String, text: String)      # something to tell the player

var plugin: Object = null                       # tests put a stand-in here
var prices: Dictionary = {}                     # product -> "$0.99", as Google Play shows it
var busy := false                               # Google's window is open, or the server is checking
var _token := ""
var _buy_after_sign_in := ""
var _asked := 0
var _joining := false


func _ready() -> void:
	if Engine.has_singleton("LudoShop"):
		use(Engine.get_singleton("LudoShop"))
	NetClient.wallet_changed.connect(_on_wallet)
	NetClient.failed.connect(func(_text: String) -> void: _set_busy(false))


func use(p: Object) -> void:
	plugin = p
	plugin.connect("google_token", _on_token)
	plugin.connect("prices", func(json: String) -> void:
		prices = JSON.parse_string(json)
		changed.emit())
	plugin.connect("purchase_ended", _on_purchase_ended)
	plugin.connect("restored", func(ok: bool) -> void:
		if ok:
			_ask_server()
		else:
			_set_busy(false)
			notice.emit("OOPS!", "Google Play can't be reached. Please try again later."))


func available() -> bool:
	return plugin != null


func _set_busy(value: bool) -> void:
	if busy != value:
		busy = value
		changed.emit()


## Connects to the server for the balance, gifts and purchases. Called by the screens that show them.
func connect_to_server() -> void:
	if DisplayServer.get_name() != "headless" and LiveConfig.online_open() and not NetClient.public_url().is_empty() and NetClient.local_server == null:
		NetClient.connect_to(NetClient.public_url())


# ------------------------------------------------------------------------------
# Google account
# ------------------------------------------------------------------------------

func sign_in() -> void:
	if plugin == null or busy:
		return
	_set_busy(true)
	plugin.signIn(String(Wallet.data()["google_client_id"]))


func _on_token(token: String) -> void:
	if token.is_empty() or token == "cancelled":
		_set_busy(false)
		_buy_after_sign_in = ""
		if token.is_empty():
			notice.emit("OOPS!", "Signing in with Google didn't work. Please try again.")
		return
	_token = token
	connect_to_server()
	NetClient.send({"t": "google", "token": token})


## The player wants the thief that this Google account already has (NetClient.account_found).
func use_found_account() -> void:
	_joining = true
	NetClient.send({"t": "google", "token": _token, "use": true})


func refuse_found_account() -> void:
	_buy_after_sign_in = ""
	_set_busy(false)
	if plugin != null:
		plugin.signOut()


## A new guest starts on this phone. The account keeps everything.
func sign_out() -> void:
	NetClient.disconnect_now()
	NetClient.player_id = ""
	ProfileStore.reset()
	prices = {}
	if plugin != null:
		plugin.signOut()


# ------------------------------------------------------------------------------
# Purchases
# ------------------------------------------------------------------------------

func load_prices() -> void:
	if plugin != null and prices.is_empty():
		plugin.openShop(String(Wallet.data()["revenuecat_key"]), _buyer(), ",".join(Wallet.data()["products"].keys()))


## The id that RevenueCat and Google see. The server works out the same one.
func _buyer() -> String:
	return ("buyer:" + ProfileStore.player_id).sha256_text().left(32)


## What is bought must survive a lost phone, so buying needs an account.
func buy(product: String) -> void:
	if plugin == null or busy:
		return
	if not ProfileStore.account:
		_buy_after_sign_in = product
		sign_in()
		return
	_set_busy(true)
	Telemetry.track("purchase_start", {"item": product})
	plugin.buy(product)


func restore() -> void:
	if plugin != null and not busy:
		_set_busy(true)
		plugin.restore()


func _on_purchase_ended(product: String, result: String) -> void:
	Telemetry.track("purchase_end", {"item": product, "result": result})
	match result:
		"ok", "owned":
			_ask_server()
		"pending":
			_set_busy(false)
			ProfileStore.payment_open = true
			ProfileStore.save()
			notice.emit("ALMOST DONE", "Google is still checking your payment. Your purchase arrives as soon as it is done.")
		"cancelled":
			_set_busy(false)
		_:
			_set_busy(false)
			notice.emit("OOPS!", "The purchase didn't work. You have not been charged.")


## Remembered until the server has answered, also when the game is closed in between.
func _ask_server() -> void:
	ProfileStore.payment_open = true
	ProfileStore.save()
	_asked = 0
	connect_to_server()
	NetClient.send({"t": "paid"})


func _on_wallet(msg: Dictionary) -> void:
	if bool(msg.get("signed_in", false)):
		_set_busy(false)
		if _buy_after_sign_in.is_empty():
			notice.emit("SIGNED IN", "Your coins and items are safe, even if you lose this phone.")
		else:
			var product := _buy_after_sign_in
			_buy_after_sign_in = ""
			load_prices()
			buy(product)
	elif String(msg.get("payment", "")) == "checked":
		_set_busy(false)
		if String(msg.get("got", "")) != "bought":
			changed.emit()
	elif String(msg.get("payment", "")) == "later":
		_asked += 1
		if _asked > 5:
			_set_busy(false)
			notice.emit("ALMOST DONE", "Your purchase arrives as soon as the server answers.")
			return
		await get_tree().create_timer(3.0).timeout
		NetClient.send({"t": "paid"})
	elif _joining and ProfileStore.account:
		_joining = false
		_buy_after_sign_in = ""   # that thief may already own it
		prices = {}               # Google's window must know the new buyer
		_set_busy(false)
		notice.emit("WELCOME BACK!", "Your coins and items are here again.")
