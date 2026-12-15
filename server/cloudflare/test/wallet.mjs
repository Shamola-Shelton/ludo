// Coins, entry and prizes, gifts, Google accounts and payments against a local server.
// 1. npm run dev:test     2. node test/wallet.mjs
// Google and RevenueCat are played by fakes.mjs.
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { ruleset } from "../src/rules.js";
import { shop } from "../src/wallet.js";
import { idToken, revenueCat, stranger } from "./fakes.mjs";

const SERVER = process.argv[2] ?? "ws://127.0.0.1:8787";
const step = (text) => console.log(`[ok]   ${text}`);

class Phone {
	constructor() {
		this.id = randomBytes(12).toString("hex");
		this.secret = randomBytes(24).toString("hex");
		this.inbox = [];
	}
	async connect() {
		this.ws = new WebSocket(SERVER);
		await new Promise((done, failed) => Object.assign(this.ws, { onopen: done, onerror: failed }));
		this.ws.onmessage = (e) => this.inbox.push(JSON.parse(e.data));
		this.send({
			t: "hello", v: 1, ruleset: ruleset.ruleset_version, id: this.id, secret: this.secret, name: "Tester", looks: { outfit: "king", dice: "ruby" },
		});
		await this.next("welcome");
		return this;
	}
	send(msg) {
		this.ws.send(JSON.stringify(msg));
	}
	// The next message of this kind; everything before it is dropped.
	async next(kind, seconds = 10) {
		for (const end = Date.now() + seconds * 1000; Date.now() < end; await new Promise((r) => setTimeout(r, 10))) {
			const i = this.inbox.findIndex((m) => m.t === kind);
			if (i >= 0) return this.inbox.splice(0, i + 1)[i];
		}
		throw new Error(`no "${kind}", got ${JSON.stringify(this.inbox).slice(0, 400)}`);
	}
	async ask(msg, kind = "wallet") {
		this.inbox = [];
		this.send(msg);
		return this.next(kind);
	}
}
const wait = (s) => new Promise((r) => setTimeout(r, s * 1000));

// --- Balance
const a = await new Phone().connect();
let w = await a.ask({ t: "sync", ops: [] });
assert.equal(w.coins, 300);
w = await a.ask({ t: "sync", ops: [{ n: 1, earn: 120 }, { n: 2, buy: "dice/ruby" }, { n: 3, earn: 30 }] });
assert.deepEqual([w.coins, w.owned, w.op], [250, ["dice/ruby"], 3]);
w = await a.ask({ t: "sync", ops: [{ n: 1, earn: 120 }, { n: 2, buy: "dice/ruby" }, { n: 3, earn: 30 }, { n: 4, buy: "outfit/king" }, { n: 5, buy: "outfit/gold_fedora" }, { n: 6, buy: "x" }] });
assert.deepEqual([w.coins, w.owned, w.op], [250, ["dice/ruby"], 6]);
step("coins earned offline and bought items count once; what costs too much or is not for sale is refused");
w = await a.ask({ t: "sync", ops: [{ n: 7, earn: 1e8 }, { n: 8, earn: -500 }, { n: 9, earn: "x" }, null, 5] });
assert.equal(w.coins, 300 - 200 + 2 * shop.earn_per_day);
step("invented coins stop at the daily limit");

const b = await new Phone().connect();
w = await b.ask({ t: "gift" });
assert.deepEqual([w.coins, w.got, w.amount, w.gift.ready], [350, "gift", 50, false]);
w = await b.ask({ t: "gift" });
assert.deepEqual([w.coins, w.got], [350, undefined]);
w = await b.ask({ t: "refill" });
assert.deepEqual([w.coins, w.refills], [350, 3]);
step("one gift a day, no refill while there are enough coins");

// --- Entry and prizes
const before = [(await a.ask({ t: "sync" })).coins, 350];
a.send({ t: "quick", size: 2 });
assert.deepEqual((({ entry, prizes }) => [entry, prizes])(await a.next("room")), [50, [90]]);
b.send({ t: "quick", size: 2 });
const start = await a.next("match_start");
const worn = Object.values(start.players).map((p) => `${p.looks.outfit}/${p.looks.dice}`).sort();
assert.deepEqual(worn, ["/ivory", "/ruby"]);
assert.equal((await b.next("wallet")).coins, 300);
const [pa, pb] = [await a.next("prize", 120), await b.next("prize", 120)];
const after = [(await a.ask({ t: "sync" })).coins, (await b.ask({ t: "sync" })).coins];
if (pa.draw) assert.deepEqual(after, before);
else {
	assert.deepEqual([pa.coins, pb.coins].sort((x, y) => x - y), [0, 90]);
	assert.deepEqual(after, [before[0] - 50 + pa.coins, before[1] - 50 + pb.coins]);
}
step(`1 v 1: both paid 50, places ${pa.place} and ${pb.place} got ${pa.coins} and ${pb.coins}; unowned hats are not shown`);

const c = await new Phone().connect();
for (let round = 0; round < 6; round++) {
	c.inbox = [];
	c.send({ t: "quick", size: 2 });
	await c.next("match_start", 15);
	c.send({ t: "leave" });
	await c.next("left");
}
w = await c.ask({ t: "sync" });
assert.equal(w.coins, 0);
assert.equal((await c.ask({ t: "quick", size: 4 }, "error")).code, "no_coins");
step("leaving loses the entry, and without coins there is no match");
w = await c.ask({ t: "refill" });
assert.deepEqual([w.coins, w.got, w.refills], [100, "refill", 2]);
w = await c.ask({ t: "refill" });
assert.equal(w.coins, 100);
step("a free refill helps");

c.send({ t: "create", size: 2 });
assert.equal((await c.next("room")).entry, undefined);
c.send({ t: "start" });
await c.next("match_start");
assert.equal((await c.ask({ t: "sync" })).coins, 100);
c.send({ t: "leave" });
await c.next("left");
step("private rooms are free");

// Alone against a bot, the phone disappears: the match is finished without it
c.send({ t: "quick", size: 2 });
const bots = await c.next("match_start", 15);
assert.match(Object.values(bots.players).map((p) => p.name).join(), /BOT [A-Z]+/);
c.ws.close();
await wait(8);
c.inbox = [];
await c.connect();
w = await c.ask({ t: "sync" });
assert.ok([50, 140, 100].includes(w.coins), String(w.coins));
assert.equal((await c.ask({ t: "create", size: 2 }, "room")).playing, false);
step(`switching the phone off does not save the entry (${w.coins} coins)`);

// --- Accounts
const me = String(Date.now());
for (const bad of ["", "x.y.z", await idToken(me, { aud: "other-app" }), await idToken(me, { exp: 5 }), await idToken(me, { iss: "evil" }), await idToken(me, {}, stranger.privateKey)]) {
	assert.equal((await a.ask({ t: "google", token: bad }, "error")).code, "google_failed");
}
step("wrong, old and foreign Google tokens are refused");
await a.ask({ t: "sync", ops: [], save: { xp: 777 } });
w = await a.ask({ t: "google", token: await idToken(me) });
assert.ok(w.account && w.signed_in);
assert.equal((await a.ask({ t: "google", token: await idToken("99") }, "error")).code, "other_account");
const d = await new Phone().connect();
const found = await d.ask({ t: "google", token: await idToken(me) }, "account_found");
assert.equal(found.coins, w.coins);
const moved = await d.ask({ t: "google", token: await idToken(me), use: true }, "account");
assert.equal(moved.id, a.id);
d.ws.close();
d.id = moved.id;
await d.connect();
const both = await d.ask({ t: "sync", save: { xp: 3 }, ops: [{ n: 1, earn: 0 }] });
assert.deepEqual([both.coins, both.save, both.op, both.account], [w.coins, { xp: 777 }, 1, true]);
step("a new phone finds the account, its coins and its progress");
await a.connect(); // the first phone still works
step("the first phone stays signed in");

// --- Payments
revenueCat.customer = {
	entitlements: { no_ads: {} },
	non_subscriptions: { coins_500: [{ id: "r1", store: "play_store" }, { id: "r2", store: "test_store" }], starter_pack: [{ id: "r3", store: "play_store" }], coins_x: [{ id: "r4", store: "play_store" }] },
};
const had = (await b.ask({ t: "sync" })).coins;
w = await b.ask({ t: "paid" });
assert.deepEqual([w.coins - had, w.got, w.amount, w.no_ads, w.premium, w.starter, w.owned], [1500, "bought", 1500, true, false, true, ["outfit/fedora"]]);
await wait(2.1);
w = await b.ask({ t: "paid" });
assert.deepEqual([w.coins - had, w.got], [1500, undefined]);
revenueCat.customer = null;
await wait(2.1);
w = await b.ask({ t: "paid" });
assert.deepEqual([w.payment, w.no_ads], ["later", true]);
revenueCat.customer = { entitlements: {}, non_subscriptions: {} };
await wait(2.1);
assert.equal((await b.ask({ t: "paid" })).no_ads, false);
assert.ok(![...revenueCat.buyers].includes(b.id));
step("payments are added once, only from Google Play; money back ends 'remove ads'; our player id stays private");

for (const p of [a, b, c]) await p.ask({ t: "forget" }, "forgotten");
await d.connect();
assert.equal((await d.ask({ t: "sync" })).account, false);
await d.ask({ t: "forget" }, "forgotten");
step("erasing a player erases the account link too");
console.log("[OK] wallet");
process.exit(0);
