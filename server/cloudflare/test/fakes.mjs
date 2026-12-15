// Plays Google and RevenueCat for the tests, on port 8799 (see dev:test in package.json).
// node test/fakes.mjs keeps running for client/tests/store_test.gd. It adds two addresses:
// GET /token/<account number> gives a sign-in, POST /customer sets what RevenueCat answers.
import { createServer } from "node:http";
import { shop } from "../src/wallet.js";

const KID = `k${Date.now()}`; // new keys each start; the server notices a new kid
const b64 = (data) => Buffer.from(data).toString("base64url");
const rsa = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
const newPair = () => crypto.subtle.generateKey({ ...rsa, modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]) }, true, ["sign", "verify"]);
const pair = await newPair();
export const stranger = await newPair();
const jwk = { ...(await crypto.subtle.exportKey("jwk", pair.publicKey)), kid: KID };

export const revenueCat = { customer: { entitlements: {}, non_subscriptions: {} }, buyers: new Set() };

export async function idToken(sub, change = {}, key = pair.privateKey) {
	const claims = { iss: "https://accounts.google.com", aud: shop.google_client_id, exp: Date.now() / 1000 + 600, sub, ...change };
	const signed = `${b64(JSON.stringify({ alg: "RS256", kid: KID }))}.${b64(JSON.stringify(claims))}`;
	return `${signed}.${b64(await crypto.subtle.sign(rsa, key, new TextEncoder().encode(signed)))}`;
}

createServer(async (req, res) => {
	const last = req.url.split("/").pop();
	if (req.url === "/keys") return res.end(JSON.stringify({ keys: [jwk] }));
	if (req.url.startsWith("/token/")) return res.end(await idToken(last));
	if (req.url === "/customer") {
		let body = "";
		for await (const part of req) body += part;
		revenueCat.customer = JSON.parse(body);
		return res.end("ok");
	}
	revenueCat.buyers.add(last);
	if (!revenueCat.customer) res.statusCode = 500;
	return res.end(JSON.stringify({ subscriber: revenueCat.customer }));
}).listen(8799);
