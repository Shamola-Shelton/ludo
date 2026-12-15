"""Generates the canonical 49-tile Ludo: Heist board (board.json).

Topology (node ids, types, next/links, spawns, seats) is the locked Phase 0 spec.
This script owns the *presentation geometry*: a tall rounded track that hugs the edges of a
phone screen, a cross of straight coloured lanes, and one crew home filling each quadrant.

Coordinates are in tile units, origin at the board centre, Godot axes:
  pos = [x, z]   (+x = east / screen right, +z = south / screen bottom, at view yaw 0)

Gates (clockwise): blue = north, green = east, yellow = south, red = west.
Homes sit in the quadrant clockwise of the gate, next to the crew's Deploy Tile:
blue = NE, green = SE, yellow = SW, red = NW.

Run:  python tools/board/generate_board.py
Writes board.json to: repo root, shared/ruleset-spec/, client/data/.
"""
import json
import math
import os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_PATHS = [
    os.path.join(ROOT, "board.json"),
    os.path.join(ROOT, "shared", "ruleset-spec", "board.json"),
    os.path.join(ROOT, "client", "data", "board.json"),
]

HALF_X = 4.5                  # board centre -> track centreline, short axis
HALF_Z = 7.2                  # board centre -> track centreline, long axis
CORNER_R = 1.7                # centreline corner radius
TRACK_W = 1.06                # tile width across the track
GAP = 0.07                    # gap between neighbouring tiles
LANE_TILES = 3
DAIS_HALF = (1.2, 1.9)        # Royal Vault dais half extents (x, z)
SLAB_MARGIN = 0.42            # board slab beyond the outer edge of the track

QUARTER = HALF_X + HALF_Z - (2.0 - math.pi / 2.0) * CORNER_R   # gate -> next gate along the track
TILE_PITCH = QUARTER / 9.0

HOME_INSET = 0.16             # home plate clearance from track and lanes
HOME_X = (TRACK_W * 0.5 + HOME_INSET, HALF_X - TRACK_W * 0.5 - HOME_INSET)
HOME_Z = (TRACK_W * 0.5 + HOME_INSET, HALF_Z - TRACK_W * 0.5 - HOME_INSET)
PAD_CENTRE = (2.52, 2.15)     # pad cluster sits at the inner end of the home, clear of the dais...
PAD_OFFSET = (0.66, 0.68)
CARD_Z = (3.65, HOME_Z[1] - 0.12)   # ...and the outer end is kept free for the crew card

SEATS = [
    # key, colour, side normal (outward), travel dir (clockwise)
    ("blue", "#2E86DE", (0.0, -1.0), (1.0, 0.0)),
    ("green", "#2ECC71", (1.0, 0.0), (0.0, 1.0)),
    ("yellow", "#F1C40F", (0.0, 1.0), (-1.0, 0.0)),
    ("red", "#E74C3C", (-1.0, 0.0), (0.0, -1.0)),
]
SPAWNS = {
    "gold_bag": [4, 13, 22, 31],
    "diamond_chest": [7, 16, 25, 34],
    "gadget_crate": [37, 40, 43, 46],
    "grand_heist": [48],
}


def r4(v):
    return round(v, 4)


def quarter_point(s):
    """Point + heading on the NE quarter of the track, s = distance from the north gate."""
    top = HALF_X - CORNER_R
    arc = CORNER_R * math.pi / 2.0
    if s <= top:
        return (s, -HALF_Z), (1.0, 0.0)
    if s <= top + arc:
        th = (s - top) / CORNER_R
        return ((top + CORNER_R * math.sin(th), -HALF_Z + CORNER_R - CORNER_R * math.cos(th)),
                (math.cos(th), math.sin(th)))
    return (HALF_X, -HALF_Z + CORNER_R + (s - top - arc)), (0.0, 1.0)


def track_point(s):
    """Point + heading anywhere on the clockwise track, s = 0 at the north gate."""
    s = s % (4.0 * QUARTER)
    k = int(s // QUARTER)
    t = s - k * QUARTER
    if k % 2 == 0:
        (x, z), (hx, hz) = quarter_point(t)
    else:                       # mirror of the NE quarter, walked the other way round
        (x, z), (hx, hz) = quarter_point(QUARTER - t)
        z, hx = -z, -hx
    if k >= 2:                  # the second half is the first half turned by 180 degrees
        x, z, hx, hz = -x, -z, -hx, -hz
    return (x, z), (hx, hz)


def track_tile_outline(s0, s1, steps=8):
    h = TRACK_W * 0.5
    left, right = [], []
    for i in range(steps + 1):
        (x, z), (hx, hz) = track_point(s0 + (s1 - s0) * i / steps)
        left.append((x + hz * h, z - hx * h))      # outside of the clockwise track
        right.append((x - hz * h, z + hx * h))
    return left + right[::-1]


def rect_outline(cx, cz, hx, hz):
    return [(cx - hx, cz - hz), (cx + hx, cz - hz), (cx + hx, cz + hz), (cx - hx, cz + hz)]


def build():
    nodes = {}

    def put(nid, pos, yaw, shape):
        nodes[nid] = {"id": nid, "pos": [r4(pos[0]), r4(pos[1])], "yaw": r4(yaw), "shape": shape}

    def poly(pts, pos):
        return {"kind": "poly", "outline": [[r4(x - pos[0]), r4(z - pos[1])] for x, z in pts]}

    # ---- Outer loop 0..35 (tile 35 is centred on the north gate) ----
    for nid in range(36):
        s = ((nid + 1) % 36) * TILE_PITCH
        pos, (hx, hz) = track_point(s)
        half = (TILE_PITCH - GAP) * 0.5
        put(nid, pos, math.atan2(hx, hz), poly(track_tile_outline(s - half, s + half), pos))

    # ---- Lanes 36..47 (inward from each Vault Gate) ----
    for k, (_key, _col, n, _d) in enumerate(SEATS):
        along_z = abs(n[1]) > 0.5
        outer = (HALF_Z if along_z else HALF_X) - TRACK_W * 0.5
        inner = DAIS_HALF[1] if along_z else DAIS_HALF[0]
        step = (outer - inner) / LANE_TILES
        for i in range(LANE_TILES):
            dist = outer - step * (i + 0.5)
            pos = (n[0] * dist, n[1] * dist)
            hl, hw = (step - GAP) * 0.5, (TRACK_W - 0.06) * 0.5
            pts = rect_outline(pos[0], pos[1], hw if along_z else hl, hl if along_z else hw)
            put(36 + k * 3 + i, pos, math.atan2(-n[0], -n[1]), poly(pts, pos))

    put(48, (0.0, 0.0), 0.0, {"kind": "center", "half": list(DAIS_HALF)})

    # ---- Topology / metadata (locked spec) ----
    gate_of = {}
    deploy_of = {}
    for k, (key, _c, _n, _d) in enumerate(SEATS):
        gate_of[(9 * k - 1) % 36] = key
        deploy_of[9 * k + 1] = key
    spawn_type = {}
    for sid in SPAWNS["gold_bag"]:
        spawn_type[sid] = "gold_spawn"
    for sid in SPAWNS["diamond_chest"]:
        spawn_type[sid] = "diamond_spawn"
    for sid in SPAWNS["gadget_crate"]:
        spawn_type[sid] = "gadget_spawn"

    for nid in range(36):
        nd = nodes[nid]
        nd["zone"] = "outer_loop"
        nxt = [(nid + 1) % 36]
        links = [(nid - 1) % 36, (nid + 1) % 36]
        nd["type"] = spawn_type.get(nid, "path")
        nd["safe_from_capture"] = False
        if nid in deploy_of:
            nd["type"] = "deploy"
            nd["safe_from_capture"] = True
            nd["owner"] = deploy_of[nid]
        if nid in gate_of:
            k = [s[0] for s in SEATS].index(gate_of[nid])
            nd["type"] = "vault_gate"
            nd["owner"] = gate_of[nid]
            nxt.append(36 + k * 3)
            links.append(36 + k * 3)
        nd["next"] = nxt
        nd["links"] = sorted(links)

    for k, (key, _c, _n, _d) in enumerate(SEATS):
        gate = (9 * k - 1) % 36
        lane = [36 + k * 3 + i for i in range(3)]
        for i, nid in enumerate(lane):
            nd = nodes[nid]
            nd["zone"] = "spoke"
            nd["owner"] = key
            nd["type"] = spawn_type.get(nid, "spoke")
            nd["safe_from_capture"] = False
            inward = lane[i + 1] if i < 2 else 48
            outward = lane[i - 1] if i > 0 else gate
            nd["next"] = [inward, outward]          # next[0] inward, next[1] outward (BoardGraph contract)
            nd["links"] = [outward, inward]

    c = nodes[48]
    c["zone"] = "center"
    c["type"] = "grand_heist"
    c["safe_from_capture"] = False
    c["next"] = [38, 41, 44, 47]
    c["links"] = [38, 41, 44, 47]

    players = {}
    for k, (key, col, n, d) in enumerate(SEATS):
        # Home quadrant = gate side + travel direction (clockwise of the gate).
        qx = n[0] + d[0]
        qz = n[1] + d[1]
        bc = (qx * sum(HOME_X) * 0.5, qz * sum(HOME_Z) * 0.5)
        pc = (qx * PAD_CENTRE[0], qz * PAD_CENTRE[1])
        slots = [[r4(pc[0] + a * PAD_OFFSET[0]), r4(pc[1] + b * PAD_OFFSET[1])]
                 for (a, b) in [(-1, -1), (1, -1), (-1, 1), (1, 1)]]
        players[key] = {
            "seat_index": k,
            "color_hex": col,
            "side": ["north", "east", "south", "west"][k],
            "side_normal": [n[0], n[1]],
            "travel_dir": [d[0], d[1]],
            "base_center": [r4(bc[0]), r4(bc[1])],
            "base_half": [r4((HOME_X[1] - HOME_X[0]) * 0.5), r4((HOME_Z[1] - HOME_Z[0]) * 0.5)],
            "base_slots": slots,
            "card_center": [r4(bc[0]), r4(qz * sum(CARD_Z) * 0.5)],
            "card_half": [r4((HOME_X[1] - HOME_X[0]) * 0.5), r4((CARD_Z[1] - CARD_Z[0]) * 0.5)],
            "deploy_tile": 9 * k + 1,
            "vault_gate_tile": (9 * k - 1) % 36,
            "spoke_tiles": [36 + k * 3 + i for i in range(3)],
        }

    ordered_nodes = {str(i): nodes[i] for i in range(49)}
    return {
        "schema_version": "2.0.0",
        "ruleset_version": "phase0-v1",
        "board_name": "heist_standard_49",
        "tile_count": 49,
        "layout": {
            "type": "portrait_track",
            "units": "tile",
            "axes": "godot_xz",
            "tile_pitch": r4(TILE_PITCH),
            "track_width": TRACK_W,
            "track_half": [HALF_X, HALF_Z],
            "corner_radius": CORNER_R,
            "dais_half": list(DAIS_HALF),
            "slab_half": [r4(HALF_X + TRACK_W * 0.5 + SLAB_MARGIN), r4(HALF_Z + TRACK_W * 0.5 + SLAB_MARGIN)],
            "slab_corner_radius": r4(CORNER_R + TRACK_W * 0.5 + SLAB_MARGIN),
        },
        "modes": {
            "heist_duel_1v1": {"active_seats": ["blue", "yellow"], "tokens_per_player": 4, "round_cap": 16},
            "heist_battle_royale_4p": {"active_seats": ["blue", "green", "yellow", "red"], "tokens_per_player": 4, "round_cap": 18},
        },
        "players": players,
        "spawns": SPAWNS,
        "nodes": ordered_nodes,
    }


def validate(board):
    nodes = board["nodes"]
    pitch = board["layout"]["tile_pitch"]

    def dist(a, b):
        pa, pb = nodes[str(a)]["pos"], nodes[str(b)]["pos"]
        return math.hypot(pa[0] - pb[0], pa[1] - pb[1])

    for i in range(36):
        assert 0.9 * pitch <= dist(i, (i + 1) % 36) <= pitch + 1e-3, f"loop gap at {i}: {dist(i, (i + 1) % 36):.3f}"
    for k in range(4):
        gate = (9 * k - 1) % 36
        n = SEATS[k][2]
        assert math.hypot(nodes[str(gate)]["pos"][0] - n[0] * HALF_X, nodes[str(gate)]["pos"][1] - n[1] * HALF_Z) < 1e-3, \
            f"gate {gate} is not centred on its side"
        assert dist(gate, 36 + 3 * k) < 1.5
    print(f"board geometry OK: 36-tile track, pitch {pitch}, 4 lanes, centre vault")


if __name__ == "__main__":
    board = build()
    validate(board)
    for p in OUT_PATHS:
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            json.dump(board, f, indent=2)
        print("wrote", p)
