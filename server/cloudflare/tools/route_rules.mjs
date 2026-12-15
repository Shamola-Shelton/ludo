// Rule ideas about routes, for skill_sim.mjs only. Writes a changed copy of src/rules.js to
// build/route_rules.mjs; the real rules stay as they are. The copy reads `route`:
//   crown  a thief with the crown can't leave the middle by its own lane
//   gates  N: two opposite lanes are open, the other two closed; they swap every N rounds.
//          A thief already in a lane may go on.
//   tour   before a thief can bank it must cross the middle and pass two other crews' hatches.
//          Its own lane and the one opposite are closed to it.
//   plan   the bots know the real way home under these rules
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";

const here = (path) => new URL(path, import.meta.url);

export function writeRouteRules() {
	let code = readFileSync(here("../src/rules.js"), "utf8").replaceAll("\r\n", "\n");
	const swap = (from, to, times = 1) => {
		const found = code.split(from).length - 1;
		if (found !== times) throw new Error(`src/rules.js changed: found ${found} of ${times}: ${from}`);
		code = code.replaceAll(from, to);
	};
	swap('"../../../client/data/', `"${here("../../../client/data/").href}`, 2);
	swap('start, steps, spokeDir = "none") {', 'start, steps, spokeDir = "none", ban = NONE) {');
	swap('zone === "spoke" && next !== noEnter)', 'zone === "spoke" && next !== noEnter && !ban.in.has(next))');
	swap("if (exit !== from) outward", "if (exit !== from && !ban.out.has(exit)) outward");
	swap("for (const first of nodes.get(start).next ?? []) outward(", "for (const first of nodes.get(start).next ?? []) if (!ban.out.has(first)) outward(");
	swap("legalPaths(t.space_id, roll, t.spoke_dir)", "legalPaths(t.space_id, roll, t.spoke_dir, banFor(st, t))", 2);
	swap("crosses_vault_gate: p.path.includes(gate),", "crosses_vault_gate: p.path.includes(gate) && mayBank(t, p.path),");
	swap("if (move.path.includes(gate) && token.carried_loot.length > 0) {",
		"const banks = move.path.includes(gate) && mayBank(token, move.path);\n\twalk(token, move.path, banks || move.type === \"deploy\");\n\tif (banks && token.carried_loot.length > 0) {");
	swap("legalPaths(space, roll, dir).some(", "legalPaths(space, roll, dir, banFor(st, t)).some(");
	swap("if (loot.length > 0) score += Math.max(0, 30 - distance(dest, gate) * 2.5);",
		`if (route.plan && (loot.length > 0 || route.tour) && move.type === "move") {
			const ban = banFor(st, token);
			const before = stepsHome(token.space_id, token.spoke_dir, token.tour ?? 0, gate, ban);
			const after = move.crosses_vault_gate ? 0 : stepsHome(dest, move.end_spoke_dir, tourAfter(token.tour ?? 0, move.path), gate, ban);
			score += (before - after) * (loot.length > 0 ? 2.5 : 1);
		}
		if (loot.length > 0) score += route.plan ? 0 : Math.max(0, 30 - distance(dest, gate) * 2.5);`);
	code += `
// --- Routes ---
export const route = {};
var NONE = { in: new Set(), out: new Set(), key: "" };
const GATES = [...seats.values()].map((p) => p.vault_gate_tile).sort((a, b) => a - b);
// For each hatch, the first lane tile and the one next to the middle
const LANES = new Map(GATES.map((g) => {
	const first = nodes.get(g).next.find((n) => zoneOf(n) === "spoke");
	let last = first;
	while (nodes.get(last).next[0] !== CENTER) last = nodes.get(last).next[0];
	return [g, { first, last }];
}));
const bans = new Map();
function banFor(st, t) {
	const own = GATES.indexOf(seats.get(t.seat).vault_gate_tile);
	const closed = new Set(), noExit = new Set();
	if (route.gates) { const off = (Math.floor((st.round_number - 1) / route.gates) % 2) ^ 1; closed.add(off); closed.add(off + 2); }
	if (route.tour) { closed.add(own); closed.add((own + 2) % 4); }
	if (route.crown && t.carried_loot.includes("royal_treasure")) noExit.add(own);
	const key = [...closed].join("") + "/" + [...noExit].join("");
	if (key === "/") return NONE;
	if (!bans.has(key)) {
		const lane = (i) => LANES.get(GATES[i]);
		bans.set(key, { key, in: new Set([...closed].map((i) => lane(i).first)), out: new Set([...closed, ...noExit].map((i) => lane(i).last)) });
	}
	return bans.get(key);
}
// What a thief has done since it last banked: bit 4 the middle, bits 0-3 the hatches it passed
function tourAfter(tour, path) {
	for (const s of path) {
		if (s === CENTER) tour |= 16;
		const g = GATES.indexOf(s);
		if (g !== -1) tour |= 1 << g;
	}
	return tour;
}
const toured = (tour, gate) => {
	if (!route.tour) return true;
	const others = tour & 15 & ~(1 << GATES.indexOf(gate));
	return Boolean(tour & 16) && (others & (others - 1)) !== 0;
};
function mayBank(t, path) {
	const gate = seats.get(t.seat).vault_gate_tile;
	return toured(tourAfter(t.tour ?? 0, path.slice(0, path.indexOf(gate))), gate);
}
function walk(t, path, reset) {
	if (!route.tour) return;
	t.tour = reset ? 0 : tourAfter(t.tour ?? 0, path);
}
// Fewest steps until this thief can bank, if the lanes stay as they are now
const homes = new Map();
export function stepsHome(space, dir, tour, gate, ban) {
	if (!route.tour) tour = 0;
	const key = [space, dir, tour, gate, ban.key, route.tour].join();
	if (homes.has(key)) return homes.get(key);
	const seen = new Set([[space, dir, tour].join()]);
	let edge = [[space, dir, tour]], answer = 60;
	search: for (let n = 1; n < 60 && edge.length; n++) {
		const next = [];
		for (const [s, d, t] of edge) {
			for (const p of legalPaths(s, 1, d, ban)) {
				if (p.destination === gate && toured(t, gate)) { answer = n; break search; }
				const to = [p.destination, p.end_spoke_dir, route.tour ? tourAfter(t, p.path) : 0];
				if (!seen.has(to.join())) { seen.add(to.join()); next.push(to); }
			}
		}
		edge = next;
	}
	homes.set(key, answer);
	return answer;
}
export const homeSteps = (st, t) => stepsHome(t.space_id, t.spoke_dir, t.tour ?? 0, seats.get(t.seat).vault_gate_tile, banFor(st, t));
export const pathsFor = (st, t, roll) => legalPaths(t.space_id, roll, t.spoke_dir, banFor(st, t));
`;
	mkdirSync(here("../../../build/"), { recursive: true });
	writeFileSync(here("../../../build/route_rules.mjs"), code);
	return here("../../../build/route_rules.mjs").href;
}
