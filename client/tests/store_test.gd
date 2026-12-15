extends SceneTree

## Signing in, buying and changing phones, with the real Store, NetClient and ProfileStore against
## a local server. Google's windows are played by a stand-in, Google and RevenueCat by fakes.mjs.
## In server/cloudflare: npm run dev:test, and node test/fakes.mjs. Then:
## godot --headless --path client -s res://tests/store_test.gd -- ws://127.0.0.1:8787

const FAKES := "http://127.0.0.1:8799"

class FakeShop extends Object:
	signal google_token(token: String)
	signal prices(json: String)
	signal purchase_ended(product: String, result: String)
	signal restored(ok: bool)
	var token := ""
	var result := "ok"
	var buyer := ""
	var bought: Array[String] = []
	func signIn(_client: String) -> void: google_token.emit(token)
	func signOut() -> void: pass
	func openShop(_key: String, id: String, _ids: String) -> void:
		buyer = id
		prices.emit('{"premium": "$7.99", "coins_500": "$0.99"}')
	func buy(product: String) -> void:
		bought.append(product)
		purchase_ended.emit(product, result)
	func restore() -> void: restored.emit(true)

var _failed := 0
var _notices: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("[ok]   " if ok else "[FAIL] ") + what)
	_failed += 0 if ok else 1


func _until(cond: Callable, what: String) -> void:
	var t := 0.0
	while t < 12.0 and not cond.call():
		await process_frame
		t += root.get_process_delta_time()
	_check(cond.call(), what)


func _ask(path: String, body: String = "") -> String:
	var http := HTTPRequest.new()
	root.add_child(http)
	http.request(FAKES + path, [], HTTPClient.METHOD_GET if body.is_empty() else HTTPClient.METHOD_POST, body)
	var answer: Array = await http.request_completed
	http.queue_free()
	return (answer[3] as PackedByteArray).get_string_from_utf8()


func _run() -> void:
	var url := OS.get_cmdline_user_args()[0]
	var store := root.get_node("Store")
	var net := root.get_node("NetClient")
	var me := root.get_node("ProfileStore")
	var shop := FakeShop.new()
	store.use(shop)
	store.notice.connect(func(title: String, _text: String) -> void: _notices.append(title))
	await _ask("/customer", '{"entitlements": {}, "non_subscriptions": {}}')
	var number := str(Time.get_ticks_usec()) + "77"
	shop.token = await _ask("/token/" + number)

	me.path = "user://store_test.cfg"   # reset() erases the file
	me.reset()
	me.add_coins(120)
	net.connect_to(url)
	await _until(func() -> bool: return net.online and me.ops.is_empty(), "the server has the first coins")
	_check(me.coins == 420, "300 to start and 120 earned")
	me.xp = 500
	me.buy_or_equip("dice", "ruby")
	await _until(func() -> bool: return me.ops.is_empty(), "a hat bought with coins is reported by itself")
	_check(me.coins == 220 and me.owns("dice", "ruby"), "the price is paid once")

	store.load_prices()
	_check(store.prices.has("premium"), "prices arrive")
	await _ask("/customer", '{"entitlements": {}, "non_subscriptions": {"coins_500": [{"id": "%s-1", "store": "play_store"}]}}' % number)
	store.buy("coins_500")
	_check(shop.bought.is_empty() and store.busy, "buying as a guest starts with signing in")
	await _until(func() -> bool: return me.coins == 720, "then the purchase goes on and the coins arrive")
	_check(me.account and not me.payment_open and not store.busy and shop.bought.size() == 1, "signed in, paid, finished")
	var first_buyer := shop.buyer

	shop.result = "cancelled"
	store.buy("premium")
	_check(not store.busy and not me.premium, "closing Google's window changes nothing")
	shop.result = "failed"
	store.buy("premium")
	_check(_notices[-1] == "OOPS!" and not store.busy, "a failed payment is explained")

	# The connection breaks right after paying
	shop.result = "ok"
	await create_timer(2.1).timeout
	await _ask("/customer", "null")
	store.buy("premium")
	await create_timer(0.5).timeout
	_check(me.payment_open and not me.premium, "the server can't check the payment yet")
	net.disconnect_now()
	await create_timer(2.1).timeout
	await _ask("/customer", '{"entitlements": {"premium": {}, "no_ads": {}}, "non_subscriptions": {}}')
	net.connect_to(url)
	await _until(func() -> bool: return me.premium and me.no_ads and not me.payment_open, "Premium arrives with the next connection")
	_check(me.buy_or_equip("outfit", "gold_fedora"), "the golden hat can be worn")
	await create_timer(0.5).timeout

	# A new phone
	var old_id: String = me.player_id
	store.sign_out()
	_check(me.player_id != old_id and me.coins == 300 and not me.premium and not me.account, "signing out leaves a new guest")
	net.connect_to(url)
	await _until(func() -> bool: return net.online, "the guest connects")
	var found: Array[Dictionary] = []
	net.account_found.connect(func(msg: Dictionary) -> void: found.append(msg))
	store.sign_in()
	await _until(func() -> bool: return not found.is_empty(), "the account is recognised")
	_check(int(found[0]["coins"]) == 720 and me.coins == 300, "it asks before replacing anything")
	store.use_found_account()
	await _until(func() -> bool: return me.player_id == old_id and me.coins == 720 and me.premium, "the old thief is back")
	await _until(func() -> bool: return me.xp == 500 and String(me.equipped.get("outfit", "")) == "gold_fedora", "with level and hat")
	_check(not store.busy and _notices[-1] == "WELCOME BACK!", "and a welcome")
	store.load_prices()
	_check(shop.buyer == first_buyer and shop.buyer != old_id, "Google Play knows the same buyer, but not our id")
	me.add_coins(10)
	await _until(func() -> bool: return me.ops.is_empty() and me.coins == 730, "earning goes on there")

	net.send({"t": "forget"})
	await _until(func() -> bool: return not net.online, "erased")
	print("[OK] store" if _failed == 0 else "[FAIL] store: %d" % _failed)
	quit(mini(_failed, 1))
