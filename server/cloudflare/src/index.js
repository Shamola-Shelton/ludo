// The public Ludo Heist server on Cloudflare's free plan: quick matches with strangers, private
// rooms, ranks. Same messages and same behaviour as client/scripts/net/GameServer.gd, which still
// runs same-Wi-Fi matches. docs/ONLINE.md describes the messages.
//
// Everything lives in one Durable Object, because everybody has to meet in the same place. Its
// storage holds the player records and a copy of the running matches, so a new version or a
// restart only looks like a short connection drop to the players.
import { DurableObject } from "cloudflare:workers";
import * as rules from "./rules.js";
import * as wallet from "./wallet.js";

const PROTOCOL = 1;
const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // no 0/O or 1/I
const MAX_MESSAGE = 8192;
const MAX_MESSAGES_PER_SEC = 25;
const MAX_FAILED_JOINS = 12; // per connection, then it is closed
const MAX_DIAGNOSTICS = 100_000;
const FORGET_AFTER_DAYS = 365; // players not seen for this long are erased
const TICK_MS = 200;
const SAVE_EVERY = 5; // seconds; the free plan allows 100,000 stored rows a day
const MAX_DEVICES = 8; // phones on one Google account
const TABLE = "alley"; // the only one open; docs/SHOP.md says when to open the others

export default {
	async fetch(request, env) {
		if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
			return new Response("Ludo Heist server\n");
		}
		return env.GAME.getByName("main").fetch(request);
	},
};

const now = () => Date.now() / 1000;
const today = () => Math.floor(Date.now() / 86_400_000);
const season = () => {
	const d = new Date();
	return `${d.getUTCFullYear()}-S${Math.floor(d.getUTCMonth() / 3) + 1}`;
};

const rng = {
	int(from, to) {
		const span = to - from + 1;
		const limit = 2 ** 32 - (2 ** 32 % span);
		for (;;) {
			const [r] = crypto.getRandomValues(new Uint32Array(1));
			if (r < limit) return from + (r % span);
		}
	},
	float: () => crypto.getRandomValues(new Uint32Array(1))[0] / 2 ** 32,
	shuffle(list) {
		for (let i = list.length - 1; i > 0; i--) {
			const j = rng.int(0, i);
			[list[i], list[j]] = [list[j], list[i]];
		}
		return list;
	},
};

const hex = (buffer) => [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, "0")).join("");
const sha256 = async (text) => hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));

// Nothing from the network is trusted to have the right type.
const text = (msg, key, limit = 64) => (typeof msg?.[key] === "string" ? msg[key].slice(0, limit) : "");
const number = (msg, key, fallback = 0) =>
	(typeof msg?.[key] === "number" && Math.abs(msg[key]) < 1e9 ? Math.trunc(msg[key]) : fallback);
const isObject = (value) => typeof value === "object" && value !== null && !Array.isArray(value);

export function cleanName(raw) {
	let out = "";
	for (const c of raw.trim()) {
		if (c.toUpperCase() !== c.toLowerCase() || /[0-9 \-_.']/.test(c)) out += c;
	}
	return out.slice(0, 14).trim() || "Thief";
}

// Rebuilds the action from known fields only, so nothing unexpected reaches the rules.
function cleanAction(raw) {
	switch (text(raw, "a")) {
		case "roll": return { a: "roll" };
		case "move": return { a: "move", index: number(raw, "index", -1) };
		case "gadget": {
			if (!isObject(raw.gadget)) return {};
			const gadget = { gadget: text(raw.gadget, "gadget", 20) };
			for (const key of ["source_token_id", "target_token_id", "target_space_id"]) {
				if (key in raw.gadget) gadget[key] = number(raw.gadget, key, -1);
			}
			return { a: "gadget", gadget };
		}
	}
	return {};
}

// Roughly how long phones need to show these events, in seconds.
const SLOW_EVENTS = new Set([
	"LOOT_BANKED", "TOKEN_ELIMINATED", "GRAND_HEIST_OPENED", "GRAND_HEIST_ANNOUNCED", "DOUBLE_LOOT_STARTED", "PLAYER_ELIMINATED",
]);
const animationTime = (events) =>
	events.reduce((t, ev) => t + (ev.type === "TOKEN_MOVED" ? 0.2 * ev.path.length : SLOW_EVENTS.has(ev.type) ? 0.9 : 0), 0);

export class Game extends DurableObject {
	players = new Map(); // id -> {hashes, rating, season, games, seen, name, looks} and the wallet (wallet.js)
	rooms = new Map(); // code -> room (plain data, see create())
	playerRoom = new Map(); // player id -> room code
	sockets = new Map(); // player id -> WebSocket
	traffic = new WeakMap(); // WebSocket -> {window, count, fails}
	ticker = null;
	changed = false;
	savedAt = 0;
	cleanedOn = 0;

	constructor(ctx, env) {
		super(ctx, env);
		this.sql = ctx.storage.sql;
		this.turnSeconds = Number(env.TURN_SECONDS ?? 25);
		this.offlineGrace = Number(env.OFFLINE_GRACE ?? 8); // a dropped player's thieves wait this long
		this.botPace = Number(env.BOT_PACE ?? 1); // 0 in tests: bots don't wait for the animations
		this.quickWait = Number(env.QUICK_WAIT ?? 20); // a quick match fills up with bots after this
		this.maxRooms = Number(env.MAX_ROOMS ?? 250);
		this.emptyRoomTtl = Number(env.EMPTY_ROOM_TTL ?? 120);
		this.sql.exec("CREATE TABLE IF NOT EXISTS players (id TEXT PRIMARY KEY, seen INTEGER, record TEXT)");
		this.sql.exec("CREATE TABLE IF NOT EXISTS diagnostics (no INTEGER PRIMARY KEY AUTOINCREMENT, event TEXT)");
		this.sql.exec("CREATE TABLE IF NOT EXISTS saved (key TEXT PRIMARY KEY, value TEXT)");
		this.sql.exec("CREATE TABLE IF NOT EXISTS accounts (google TEXT PRIMARY KEY, player TEXT)");
		this.payments = env.PAYMENTS_URL ?? "https://api.revenuecat.com/v1/subscribers/"; // tests use their own
		this.googleKeys = env.GOOGLE_KEYS_URL;

		// Back after a restart or a sleep: pick up the matches and the connections again
		for (const ws of ctx.getWebSockets()) {
			const id = ws.deserializeAttachment()?.player;
			if (id) this.sockets.set(id, ws);
		}
		const [saved] = this.sql.exec("SELECT value FROM saved WHERE key = 'rooms'").toArray();
		for (const room of saved ? JSON.parse(saved.value) : []) {
			this.rooms.set(room.code, room);
			for (const [id, m] of Object.entries(room.members)) {
				this.playerRoom.set(id, room.code);
				if (!this.sockets.has(id)) m.left_at ||= now();
			}
		}
		this.keepTicking();
	}

	// --- Connections ---------------------------------------------------------------------

	async fetch() {
		const [client, server] = Object.values(new WebSocketPair());
		this.ctx.acceptWebSocket(server);
		return new Response(null, { status: 101, webSocket: client });
	}

	async webSocketMessage(ws, raw) {
		const t = this.traffic.get(ws) ?? { window: 0, count: 0, fails: 0 };
		this.traffic.set(ws, t);
		if (now() - t.window >= 1) Object.assign(t, { window: now(), count: 0 });
		t.count++;
		if (typeof raw !== "string" || raw.length > MAX_MESSAGE || t.count > MAX_MESSAGES_PER_SEC) {
			ws.close(1008, "limit");
			return;
		}
		let msg;
		try {
			msg = JSON.parse(raw);
		} catch {
			return;
		}
		if (isObject(msg)) await this.handle(ws, msg);
	}

	webSocketClose(ws) {
		this.dropSocket(ws);
		try {
			ws.close(1000); // answers the goodbye, or the other side waits for it
		} catch {
			// Already closed
		}
	}

	webSocketError(ws) {
		this.dropSocket(ws);
	}

	dropSocket(ws) {
		const id = ws.deserializeAttachment()?.player;
		if (!id || this.sockets.get(id) !== ws) return;
		this.sockets.delete(id);
		const room = this.roomOf(id);
		if (!room) return;
		room.members[id].left_at = now();
		if (room.state) this.sendRoom(room);
		else this.leave(id);
	}

	send(id, msg) {
		this.sendTo(this.sockets.get(id), msg);
	}

	sendTo(ws, msg) {
		try {
			ws?.send(typeof msg === "string" ? msg : JSON.stringify(msg));
		} catch {
			// Closing right now. webSocketClose() follows.
		}
	}

	broadcast(room, msg) {
		const online = Object.keys(room.members).filter((id) => this.sockets.has(id));
		if (online.length === 0) return;
		const once = JSON.stringify(msg);
		for (const id of online) this.send(id, once);
	}

	async handle(ws, msg) {
		const kind = text(msg, "t");
		if (kind === "hello") return this.hello(ws, msg);
		const id = ws.deserializeAttachment()?.player;
		if (!id) return;
		const size = number(msg, "size", 4) === 2 ? 2 : 4;
		const room = this.roomOf(id);
		switch (kind) {
			case "create": return this.create(id, size, false);
			case "quick": return this.quick(id, size);
			case "join": return this.join(ws, id, text(msg, "code", 8).toUpperCase());
			case "start":
				if (room?.host === id && !room.quick) this.startMatch(room);
				return;
			case "leave": return this.leave(id);
			case "act": return this.act(id, msg);
			case "back": return this.markPresent(id);
			case "emote": {
				const emote = number(msg, "id", -1);
				const m = room?.members[id];
				if (room?.state && emote >= 0 && emote < 6 && now() - (m.emote_at ?? 0) > 2) {
					m.emote_at = now();
					this.broadcast(room, { t: "emote", seat: m.seat, id: emote });
				}
				return;
			}
			case "diag": return this.diagnostics(msg);
			case "sync": return this.sync(ws, id, msg);
			case "gift": return this.giveCoins(id, wallet.dailyGift, "gift");
			case "refill": return this.giveCoins(id, wallet.refill, "refill");
			case "google": return this.google(ws, id, msg);
			case "paid": return this.checkPayments(ws, id);
			case "forget":
				this.leave(id);
				this.players.delete(id);
				this.sql.exec("DELETE FROM players WHERE id = ?", id);
				this.sql.exec("DELETE FROM accounts WHERE player = ?", id);
				this.sockets.delete(id);
				ws.serializeAttachment(null);
				this.sendTo(ws, { t: "forgotten" });
		}
	}

	async hello(ws, msg) {
		if (ws.deserializeAttachment()?.player) return;
		if (number(msg, "v") !== PROTOCOL || text(msg, "ruleset") !== rules.ruleset.ruleset_version) {
			return this.sendTo(ws, { t: "error", code: "update_needed" });
		}
		const id = text(msg, "id");
		const secret = text(msg, "secret", 128);
		const hash = await sha256(secret);
		const known = this.player(id);
		if (!/^[0-9a-f]{16,}$/i.test(id) || secret.length < 32 || (known && !known.hashes.includes(hash))) {
			return this.sendTo(ws, { t: "error", code: "bad_identity" });
		}
		const rec = known ?? { hashes: [hash], rating: 1000, season: season(), games: 0 };
		const before = JSON.stringify(rec);
		wallet.newWallet(rec, today());
		if (rec.season !== season()) {
			rec.season = season();
			rec.rating = 1000 + Math.trunc((rec.rating - 1000) * 0.5);
		}
		rec.seen = today();
		rec.name = cleanName(text(msg, "name", 40));
		rec.looks = { outfit: text(msg.looks, "outfit", 24), dice: text(msg.looks, "dice", 24) };
		this.players.set(id, rec);
		if (JSON.stringify(rec) !== before) this.savePlayer(id);

		// One connection per player: a newer one replaces the old one.
		const old = this.sockets.get(id);
		if (old && old !== ws) {
			old.serializeAttachment(null);
			old.close(1000, "replaced");
		}
		ws.serializeAttachment({ player: id, device: hash.slice(0, 12) });
		this.sockets.set(id, ws);
		const room = this.roomOf(id);
		this.sendTo(ws, {
			t: "welcome", rating: rec.rating, season: rec.season, lan: false, in_room: Boolean(room), playing: Boolean(room?.state),
		});
		if (room) {
			Object.assign(room.members[id], { name: rec.name, looks: wallet.wornLooks(rec), gold: Boolean(rec.premium) });
			this.markPresent(id);
			this.sendRoom(room);
			if (room.state) this.send(id, this.matchStart(room, id));
		}
		// Once a day: payments that took longer, and money that Google gave back (Premium ends then)
		if (rec.google && rec.checked !== today()) await this.checkPayments(ws, id);
	}

	// --- Player records ------------------------------------------------------------------

	player(id) {
		if (!this.players.has(id)) {
			const [row] = this.sql.exec("SELECT record FROM players WHERE id = ?", id).toArray();
			if (row) {
				const rec = JSON.parse(row.record);
				rec.hashes ??= [rec.hash];
				delete rec.hash;
				this.players.set(id, rec);
			}
		}
		return this.players.get(id);
	}

	savePlayer(id) {
		const rec = this.players.get(id);
		this.sql.exec("INSERT OR REPLACE INTO players (id, seen, record) VALUES (?, ?, ?)", id, rec.seen, JSON.stringify(rec));
	}

	// --- Coins ---------------------------------------------------------------------------

	sendWallet(id, extra = {}) {
		const ws = this.sockets.get(id);
		if (ws) this.sendTo(ws, { ...wallet.describe(this.player(id), ws.deserializeAttachment().device, today()), ...extra });
	}

	sync(ws, id, msg) {
		const rec = this.player(id);
		if (Array.isArray(msg.ops)) wallet.applyOps(rec, ws.deserializeAttachment().device, msg.ops.slice(0, 50), today());
		const further = wallet.keepSave(rec, msg.save);
		this.savePlayer(id);
		this.sendWallet(id, further && { save: further });
	}

	giveCoins(id, rule, got) {
		const amount = rule(this.player(id), today());
		if (amount > 0) this.savePlayer(id);
		this.sendWallet(id, amount > 0 ? { got, amount } : {});
	}

	// Payments are kept under another id, so RevenueCat never learns the one that plays.
	buyerId(id) {
		return sha256(`buyer:${id}`).then((h) => h.slice(0, 32));
	}

	async checkPayments(ws, id) {
		const t = this.traffic.get(ws);
		if (now() - (t.paid_at ?? 0) < 2) return;
		t.paid_at = now();
		const buyer = await this.buyerId(id);
		let customer;
		try {
			const answer = await fetch(this.payments + buyer, {
				headers: { Authorization: `Bearer ${wallet.shop.revenuecat_key}` }, signal: AbortSignal.timeout(8000),
			});
			if (answer.ok) customer = (await answer.json()).subscriber;
		} catch {
			// RevenueCat can't be reached: the game asks again
		}
		const rec = this.player(id);
		if (!rec) return; // erased in the meantime
		if (!isObject(customer)) return this.sendWallet(id, { payment: "later" });
		const amount = wallet.grantPurchases(rec, customer);
		rec.checked = today();
		this.savePlayer(id);
		this.sendWallet(id, { payment: "checked", ...(amount > 0 && { got: "bought", amount }) });
	}

	// Links this player to a Google account. Only a scrambled account number is kept, no name or address.
	async google(ws, id, msg) {
		const sub = await wallet.googleAccount(text(msg, "token", 4096), this.googleKeys);
		if (!sub) return this.send(id, { t: "error", code: "google_failed" });
		const account = await sha256(`google:${sub}`);
		const rec = this.player(id);
		if (!rec) return;
		const [linked] = this.sql.exec("SELECT player FROM accounts WHERE google = ?", account).toArray();
		const owner = linked && this.player(linked.player) ? linked.player : null;
		if (owner === null) {
			if (rec.google) return this.send(id, { t: "error", code: "other_account" });
			rec.google = account;
			this.sql.exec("INSERT OR REPLACE INTO accounts (google, player) VALUES (?, ?)", account, id);
			this.savePlayer(id);
		}
		if (owner === null || owner === id) return this.sendWallet(id, { signed_in: true });

		// The account already has a player, from another phone
		const other = this.player(owner);
		if (msg.use !== true) return this.send(id, { t: "account_found", coins: other.coins, name: other.name });
		if (rec.google) return this.send(id, { t: "error", code: "other_account" });
		const hash = rec.hashes.find((h) => h.startsWith(ws.deserializeAttachment().device));
		other.hashes = [...other.hashes.filter((h) => h !== hash), hash].slice(-MAX_DEVICES);
		this.savePlayer(owner);
		this.leave(id);
		this.players.delete(id);
		this.sql.exec("DELETE FROM players WHERE id = ?", id);
		this.sockets.delete(id);
		ws.serializeAttachment(null);
		this.sendTo(ws, { t: "account", id: owner });
	}

	// Opt-in diagnostics (docs/PRIVACY.md), stored without the player id.
	diagnostics(msg) {
		if (!Array.isArray(msg.events)) return;
		const events = msg.events.slice(0, 50).filter(isObject);
		if (events.length === 0) return;
		this.sql.exec("INSERT INTO diagnostics (event) VALUES (?)", JSON.stringify(events));
		this.sql.exec("DELETE FROM diagnostics WHERE no <= (SELECT MAX(no) FROM diagnostics) - ?", MAX_DIAGNOSTICS);
	}

	// --- Rooms ---------------------------------------------------------------------------

	roomOf(id) {
		return this.rooms.get(this.playerRoom.get(id));
	}

	create(id, size, quick) {
		this.leave(id);
		if (this.rooms.size >= this.maxRooms) return this.send(id, { t: "error", code: "server_full" });
		let code;
		do {
			code = Array.from({ length: 5 }, () => ALPHABET[rng.int(0, 31)]).join("");
		} while (this.rooms.has(code));
		const room = {
			code, size, quick, host: id, members: {}, quitters: {}, state: null, names: {}, personas: {},
			next_at: 0, deadline: 0, auto_turn: false, opened: now(), empty_since: 0,
			table: quick ? TABLE : "", // strangers play for coins, friends for free
		};
		this.rooms.set(code, room);
		this.addMember(id, room);
		this.keepTicking();
	}

	quick(id, size) {
		this.leave(id);
		if (this.player(id).coins < wallet.shop.tables[TABLE].entry) return this.refuseEntry(id);
		for (const room of this.rooms.values()) {
			if (room.quick && !room.state && room.size === size && Object.keys(room.members).length < size) {
				return this.addMember(id, room);
			}
		}
		this.create(id, size, true);
	}

	refuseEntry(id) {
		this.send(id, { t: "error", code: "no_coins" });
		this.sendWallet(id);
	}

	join(ws, id, code) {
		const room = this.rooms.get(code);
		if (!room || room.quick) {
			this.sendTo(ws, { t: "error", code: "no_such_room" });
			if (++this.traffic.get(ws).fails >= MAX_FAILED_JOINS) ws.close(1008, "too many tries");
			return;
		}
		if (room.members[id]) return;
		if (room.state) return this.sendTo(ws, { t: "error", code: "already_started" });
		if (Object.keys(room.members).length >= room.size) return this.sendTo(ws, { t: "error", code: "room_full" });
		this.leave(id);
		this.addMember(id, room);
	}

	addMember(id, room) {
		const rec = this.player(id);
		room.members[id] = { name: rec.name, looks: wallet.wornLooks(rec), gold: Boolean(rec.premium), seat: -1, missed: 0, away: false, left_at: 0 };
		this.playerRoom.set(id, room.code);
		this.sendRoom(room);
	}

	leave(id) {
		const room = this.roomOf(id);
		this.playerRoom.delete(id);
		if (!room) return;
		this.send(id, { t: "left" });
		if (room.state) {
			// The crew stays in the match and a bot plays it.
			room.state.players[room.members[id].seat].is_bot = true;
			room.quitters[id] = room.members[id].seat;
		}
		delete room.members[id];
		this.changed = true;
		const left = Object.keys(room.members);
		if (left.length === 0) {
			this.rooms.delete(room.code);
			return;
		}
		if (room.host === id) room.host = left[0];
		this.sendRoom(room);
	}

	// Strangers never see a typed name, only a nickname. Typed names show in private rooms.
	shownName(room, id) {
		return room.quick ? room.members[id].nick ?? "Thief" : room.members[id].name;
	}

	sendRoom(room) {
		this.changed = true;
		for (const [id, m] of Object.entries(room.members)) m.nick ??= `Thief ${nickname(id)}`;
		const members = Object.entries(room.members).map(([id, m]) => ({
			name: this.shownName(room, id), host: room.host === id, online: this.sockets.has(id), outfit: m.looks.outfit, gold: m.gold,
		}));
		for (const id of Object.keys(room.members)) {
			this.send(id, {
				t: "room", code: room.code, size: room.size, quick: room.quick, members, host: room.host === id,
				playing: Boolean(room.state), ...tableOf(room), starts_in: room.quick ? Math.max(0, this.quickWait - (now() - room.opened)) : 0,
			});
		}
	}

	// --- Matches -------------------------------------------------------------------------

	startMatch(room) {
		if (room.state) return;
		if (room.table && !this.takeEntries(room)) return;
		const free = rng.shuffle([...rules.ruleset.room_configs[room.size].active_seats]);
		room.quitters = {};
		room.names = {};
		for (const [id, m] of Object.entries(room.members)) {
			Object.assign(m, { seat: free.pop(), missed: 0, away: false });
			room.names[m.seat] = { name: this.shownName(room, id), looks: m.looks, gold: m.gold };
		}
		const habits = rng.shuffle(Object.keys(rules.PERSONAS));
		room.personas = {};
		for (const seat of free) {
			room.personas[seat] = habits.pop();
			const name = `BOT ${rules.PERSONAS[room.personas[seat]].name.split(" ")[1].toUpperCase()}`;
			room.names[seat] = { name, looks: { outfit: "", dice: "ivory" } };
		}
		room.state = rules.createMatch(room.size, Object.values(room.members).map((m) => m.seat), rng);
		room.auto_turn = false;
		this.armTurn(room, 2.5);
		for (const id of Object.keys(room.members)) this.send(id, this.matchStart(room, id));
		if (room.table) this.saveRooms(); // together with the entries, or a restart could take them twice
		this.changed = true;
		this.keepTicking();
	}

	// False when somebody could not pay after all: that player is sent out and the others wait on.
	takeEntries(room) {
		const { entry } = wallet.shop.tables[room.table];
		const poor = Object.keys(room.members).filter((id) => this.player(id).coins < entry);
		for (const id of poor) {
			this.leave(id);
			this.refuseEntry(id);
		}
		if (poor.length > 0) return false;
		for (const id of Object.keys(room.members)) {
			this.player(id).coins -= entry;
			this.savePlayer(id);
			this.sendWallet(id);
		}
		return true;
	}

	payPrizes(room) {
		const { entry, prizes } = wallet.shop.tables[room.table];
		const places = standings(room.state);
		for (const [id, m] of Object.entries(room.members)) {
			const place = places.indexOf(m.seat);
			const coins = room.state.is_draw ? entry : prizes[room.size][place] ?? 0;
			this.player(id).coins += coins;
			if (coins > 0) this.savePlayer(id);
			this.send(id, { t: "prize", place: place + 1, coins, entry, draw: room.state.is_draw });
			this.sendWallet(id);
		}
	}

	matchStart(room, id) {
		return {
			t: "match_start", ...tableOf(room), seat: room.members[id].seat, state: room.state, players: room.names, turn_seconds: this.secondsLeft(room),
		};
	}

	secondsLeft(room) {
		return Math.max(0, room.deadline - now());
	}

	// Sets the clock for whoever acts next. `lead` is extra time for the animation on the phones.
	armTurn(room, lead) {
		const pause = room.state.phase === rules.AWAITING_ROLL ? 1 : 1.9;
		room.next_at = now() + (lead + pause) * this.botPace;
		room.deadline = now() + lead * this.botPace + this.turnSeconds;
	}

	act(id, msg) {
		const room = this.roomOf(id);
		if (!room?.state) return;
		const st = room.state;
		let ok = rules.currentSeat(st) === room.members[id].seat && number(msg, "version", -1) === st.match_version;
		if (ok) {
			this.markPresent(id);
			ok = this.apply(room, cleanAction(msg.action));
		}
		if (!ok) this.send(id, { t: "sync", state: st, turn_seconds: this.secondsLeft(room) });
	}

	apply(room, action) {
		const st = room.state;
		const seat = rules.currentSeat(st);
		const events = rules.applyAction(st, action, rng);
		if (events.length === 0) return false;
		if (rules.currentSeat(st) !== seat) room.auto_turn = false;
		this.armTurn(room, animationTime(events));
		this.broadcast(room, { t: "update", events, state: st, turn_seconds: this.secondsLeft(room) });
		this.changed = true;
		if (st.phase === rules.MATCH_OVER) this.finishMatch(room);
		return true;
	}

	markPresent(id) {
		const m = this.roomOf(id)?.members[id];
		if (m) Object.assign(m, { away: false, missed: 0, left_at: 0 });
	}

	finishMatch(room) {
		if (room.quick) this.updateRatings(room);
		if (room.table) this.payPrizes(room);
		Object.assign(room, { state: null, opened: now() });
		for (const id of Object.keys(room.members)) {
			if (room.quick || !this.sockets.has(id)) {
				this.playerRoom.delete(id);
				delete room.members[id];
			}
		}
		const left = Object.keys(room.members);
		if (left.length === 0) {
			this.rooms.delete(room.code);
			if (room.table) this.saveRooms(); // together with the prizes
			return;
		}
		if (!room.members[room.host]) room.host = left[0];
		this.sendRoom(room);
	}

	// --- Clock ---------------------------------------------------------------------------

	// Runs only while there are rooms. Without them the object sleeps and uses no allowance.
	// The alarm is the safety net that wakes it again if Cloudflare moves it mid-match.
	keepTicking() {
		if (this.ticker !== null || this.rooms.size === 0) return;
		this.ticker = setInterval(() => this.tick(), TICK_MS);
		void this.ctx.storage.setAlarm(Date.now() + 60_000);
	}

	async alarm() {
		if (this.cleanedOn !== today()) {
			// Once a day, because it reads the whole list
			this.cleanedOn = today();
			this.sql.exec("DELETE FROM players WHERE seen < ?", today() - FORGET_AFTER_DAYS);
		}
		clearInterval(this.ticker);
		this.ticker = null;
		this.keepTicking();
	}

	tick() {
		for (const room of [...this.rooms.values()]) {
			try {
				this.stepRoom(room);
			} catch (error) {
				// One broken match must not stop the others
				console.error("room closed after an error", error);
				this.closeRoom(room);
			}
		}
		if (this.changed && now() - this.savedAt >= SAVE_EVERY) this.saveRooms();
		if (this.rooms.size === 0) {
			if (this.changed) this.saveRooms();
			clearInterval(this.ticker);
			this.ticker = null;
			void this.ctx.storage.deleteAlarm();
		}
	}

	saveRooms() {
		this.changed = false;
		this.savedAt = now();
		this.sql.exec("INSERT OR REPLACE INTO saved (key, value) VALUES ('rooms', ?)", JSON.stringify([...this.rooms.values()]));
	}

	// Something went wrong, so whoever is still in the match gets the entry back.
	closeRoom(room) {
		for (const id of Object.keys(room.members)) {
			if (room.table && room.state) {
				this.player(id).coins += wallet.shop.tables[room.table].entry;
				this.savePlayer(id);
				this.sendWallet(id);
			}
			this.playerRoom.delete(id);
			this.send(id, { t: "left" });
		}
		this.rooms.delete(room.code);
		this.changed = true;
	}

	stepRoom(room) {
		const ids = Object.keys(room.members);
		if (ids.some((id) => this.sockets.has(id))) {
			room.empty_since = 0;
		} else if (!room.empty_since) {
			room.empty_since = now();
		} else if (now() - room.empty_since > this.emptyRoomTtl) {
			// A match for coins is always played to the end: bots finish it at once.
			for (let turn = 0; room.table && room.state && turn < 5000; turn++) this.playBot(room);
			if (this.rooms.get(room.code) === room) this.closeRoom(room);
			return;
		}
		if (!room.state) {
			if (room.quick && (ids.length >= room.size || now() - room.opened >= this.quickWait)) this.startMatch(room);
			return;
		}
		if (now() < room.next_at) return;
		const seat = rules.currentSeat(room.state);
		const id = ids.find((i) => room.members[i].seat === seat);
		const m = room.members[id];
		if (m && !m.away && !room.auto_turn) {
			const gone = !this.sockets.has(id) && now() - m.left_at > this.offlineGrace;
			if (!gone && now() < room.deadline) return;
			if (!gone) {
				// Out of time: a bot finishes this turn. Twice in a row and it keeps playing for them.
				room.auto_turn = true;
				if (++m.missed >= 2) {
					m.away = true;
					this.send(id, { t: "away" });
				}
			}
		}
		this.playBot(room);
	}

	playBot(room) {
		const habit = room.personas[rules.currentSeat(room.state)] ?? "";
		const gadget = rules.chooseGadget(room.state, habit);
		if (gadget) this.apply(room, { a: "gadget", gadget });
		else if (room.state.phase === rules.AWAITING_ROLL) this.apply(room, { a: "roll" });
		else this.apply(room, { a: "move", index: rules.chooseMove(room.state, rng, habit) });
	}

	// --- Ranks: Elo against the other people in a quick match. Bots never count. ---------

	updateRatings(room) {
		const st = room.state;
		const quit = room.quitters; // walking out counts as losing to everyone who stayed
		const ids = [...new Set([...Object.keys(room.members), ...Object.keys(quit)])].filter((id) => this.player(id));
		if (ids.length < 2) return;
		const deltas = new Map();
		for (const a of ids) {
			let total = 0;
			for (const b of ids) {
				if (a === b) continue;
				const expected = 1 / (1 + 10 ** ((this.player(b).rating - this.player(a).rating) / 400));
				let score = 0.5;
				if (a in quit !== b in quit) score = a in quit ? 0 : 1;
				else if (!(a in quit)) score = beats(st, room.members[a].seat, room.members[b].seat);
				total += score - expected;
			}
			const delta = (32 * total) / (ids.length - 1);
			deltas.set(a, Math.sign(delta) * Math.round(Math.abs(delta)));
		}
		for (const [id, delta] of deltas) {
			const rec = this.player(id);
			rec.rating = Math.max(100, rec.rating + delta);
			rec.games++;
			this.savePlayer(id);
			if (room.members[id]) this.send(id, { t: "rating", value: rec.rating, delta, season: rec.season });
		}
	}
}

// What the game shows about the entry and the prizes of a match for coins.
const tableOf = (room) => {
	if (!room.table) return {};
	const { entry, prizes } = wallet.shop.tables[room.table];
	return { entry, prizes: prizes[room.size] };
};

// Seats from first to last: the winner, then the rest like the results screen sorts them.
function standings(st) {
	const key = (seat) => {
		const p = st.players[seat];
		return [seat === st.winner_seat ? 1 : 0, p.secured_loot, rules.aliveCount(st, seat), p.total_collected];
	};
	return [...st.active_seats].sort((a, b) => {
		const [x, y] = [key(a), key(b)];
		const i = x.findIndex((v, n) => v !== y[n]);
		return i < 0 ? 0 : y[i] - x[i];
	});
}

function beats(st, a, b) {
	if (st.winner_seat === a) return 1;
	if (st.winner_seat === b) return 0;
	const diff = st.players[a].secured_loot - st.players[b].secured_loot;
	return diff === 0 ? 0.5 : diff > 0 ? 1 : 0;
}

// Four characters made from the id, which nobody can turn back into the id (FNV-1a).
function nickname(id) {
	let h = 0x811c9dc5;
	for (const c of id) h = Math.imul(h ^ c.charCodeAt(0), 0x01000193) >>> 0;
	return (h & 0xffff).toString(16).toUpperCase().padStart(4, "0");
}
