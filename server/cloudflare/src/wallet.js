// Coins, shop items, daily gifts, Google accounts and bought goods of one player. The numbers are
// in client/data/shop.json, which the game reads too. docs/SHOP.md explains the rules.
//
// A player record (see index.js) has: coins, owned ["kind/id"], ops {device: last number},
// allow + allow_day (how much offline earning is still believed), gift_day + gift_no,
// refill_day + refills, paid [store receipts], no_ads, premium, google (hashed), save (progress).
import shop from "../../../client/data/shop.json" with { type: "json" };
import cosmetics from "../../../client/data/cosmetics.json" with { type: "json" };

export { shop };

const prices = new Map(Object.entries(cosmetics).flatMap(([kind, list]) => list.map((i) => [`${kind}/${i.id}`, i])));
const MAX_SAVE = 4000;
const SAVED_UP_DAYS = 14; // somebody who played offline for two weeks keeps everything

export function newWallet(rec, today) {
	if (rec.coins !== undefined) return;
	Object.assign(rec, {
		coins: shop.start_coins, owned: [], ops: {}, paid: [], allow: 2 * shop.earn_per_day, allow_day: today,
	});
}

const owns = (rec, item) => {
	const known = prices.get(item);
	if (!known) return false;
	return known.price === 0 || rec.owned.includes(item) || (known.from === "premium" && Boolean(rec.premium));
};

// Only what the player really has is shown to others.
export const wornLooks = (rec) => ({
	outfit: owns(rec, `outfit/${rec.looks.outfit}`) ? rec.looks.outfit : "",
	dice: owns(rec, `dice/${rec.looks.dice}`) ? rec.looks.dice : "ivory",
});

// What happened on the phone since the last time, in order: coins earned offline and things bought.
// Offline coins can be faked, so only a daily amount is believed. The game keeps to the same limit.
export function applyOps(rec, device, ops, today) {
	const perDay = shop.earn_per_day * (rec.premium ? 2 : 1);
	const days = Math.max(0, today - rec.allow_day);
	rec.allow = Math.min(SAVED_UP_DAYS * perDay, rec.allow + days * perDay);
	rec.allow_day = today;
	for (const op of ops) {
		if (!Number.isInteger(op?.n) || op.n <= (rec.ops[device] ?? 0)) continue;
		rec.ops[device] = op.n;
		if (Number.isInteger(op.earn) && op.earn > 0) {
			const believed = Math.min(op.earn, rec.allow);
			rec.allow -= believed;
			rec.coins += believed;
		} else if (typeof op.buy === "string") {
			const price = prices.get(op.buy)?.price ?? -1;
			if (price > 0 && rec.coins >= price && !rec.owned.includes(op.buy)) {
				rec.coins -= price;
				rec.owned.push(op.buy);
			}
		}
	}
}

// Level, results and missions, so that a new phone can continue. Harmless, so only the size is checked.
// Returns what we have when that is further than the phone (a second phone, or a new one).
export function keepSave(rec, save) {
	if (typeof save !== "object" || save === null || Array.isArray(save)) return undefined;
	if ((rec.save?.xp ?? 0) > (Number(save.xp) || 0)) return rec.save;
	if (JSON.stringify(save).length <= MAX_SAVE) rec.save = save;
	return undefined;
}

const nextGift = (rec, today) => (rec.gift_day === today - 1 ? ((rec.gift_no ?? -1) + 1) % shop.daily.length : 0);
const refillsLeft = (rec, today) => shop.refill.per_day - (rec.refill_day === today ? rec.refills : 0);

export function dailyGift(rec, today) {
	if (rec.gift_day === today) return 0;
	rec.gift_no = nextGift(rec, today);
	rec.gift_day = today;
	rec.coins += shop.daily[rec.gift_no];
	return shop.daily[rec.gift_no];
}

export function refill(rec, today) {
	const left = refillsLeft(rec, today);
	if (rec.coins >= shop.refill.below || left <= 0) return 0;
	rec.refills = shop.refill.per_day - left + 1;
	rec.refill_day = today;
	rec.coins += shop.refill.coins;
	return shop.refill.coins;
}

export function describe(rec, device, today) {
	const claimed = rec.gift_day === today;
	return {
		t: "wallet", coins: rec.coins, owned: rec.owned, op: rec.ops[device] ?? 0, no_ads: Boolean(rec.no_ads), premium: Boolean(rec.premium),
		account: Boolean(rec.google), starter: Boolean(rec.starter), refills: refillsLeft(rec, today),
		gift: { ready: !claimed, no: claimed ? rec.gift_no : nextGift(rec, today) },
	};
}

// --- Payments ----------------------------------------------------------------------------

// RevenueCat has already checked the receipts with Google Play. `customer` is its answer about
// this player. Every receipt is paid out once. Returns the coins that were added.
export function grantPurchases(rec, customer) {
	const active = customer?.entitlements ?? {};
	rec.no_ads = "no_ads" in active;
	rec.premium = "premium" in active;
	let added = 0;
	for (const [id, receipts] of Object.entries(customer?.non_subscriptions ?? {})) {
		const product = shop.products[id];
		if (!product?.coins) continue;
		for (const receipt of receipts) {
			if (receipt.store !== "play_store" || typeof receipt.id !== "string" || rec.paid.includes(receipt.id)) continue;
			rec.paid.push(receipt.id);
			if (id === "starter_pack") rec.starter = true;
			rec.coins += product.coins;
			added += product.coins;
			if (product.item && !rec.owned.includes(product.item)) rec.owned.push(product.item);
		}
	}
	return added;
}

// --- Sign in with Google -----------------------------------------------------------------

const KEYS_URL = "https://www.googleapis.com/oauth2/v3/certs";
let keys = { at: 0, list: [] };

const bytes = (part) => Uint8Array.from(atob(part.replaceAll("-", "+").replaceAll("_", "/")), (c) => c.charCodeAt(0));
const json = (part) => JSON.parse(new TextDecoder().decode(bytes(part)));

// The account number from a Google ID token, or "" when the token is wrong, too old or for another app.
export async function googleAccount(token, keysUrl = KEYS_URL) {
	try {
		const [head, body, signature] = token.split(".");
		const { kid, alg } = json(head);
		if (alg !== "RS256") return "";
		const find = () => keys.list.find((k) => k.kid === kid);
		if (Date.now() - keys.at > 3_600_000 || (!find() && Date.now() - keys.at > 60_000)) {
			const answer = await fetch(keysUrl, { signal: AbortSignal.timeout(8000) });
			keys = { at: Date.now(), list: (await answer.json()).keys };
		}
		const jwk = find();
		if (!jwk) return "";
		const rsa = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
		const key = await crypto.subtle.importKey("jwk", { kty: jwk.kty, n: jwk.n, e: jwk.e }, rsa, false, ["verify"]);
		if (!(await crypto.subtle.verify(rsa, key, bytes(signature), new TextEncoder().encode(`${head}.${body}`)))) return "";
		const claims = json(body);
		const ok = ["https://accounts.google.com", "accounts.google.com"].includes(claims.iss)
			&& claims.aud === shop.google_client_id && claims.exp > Date.now() / 1000 && /^\d+$/.test(claims.sub);
		return ok ? claims.sub : "";
	} catch {
		return "";
	}
}
