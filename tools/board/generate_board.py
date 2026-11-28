"""Generates the canonical 49-tile Ludo: Heist board (board.json).

Topology (node ids, types, next/links, spawns, seats) is the locked Phase 0 spec.
This script owns the *presentation geometry*: a rounded-square ring (matches the
art reference) with straight coloured lanes from each Vault Gate into the centre.

Coordinates are in tile units, origin at the board centre, Godot axes:
  pos = [x, z]   (+x = east / screen lower-right, +z = south / screen lower-left
                  under the 45-degree isometric camera)

Sides (clockwise): blue = north, green = east, yellow = south, red = west.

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

TILE_PITCH = 1.0
STRAIGHT_TILES = 5            # per side; middle tile is the Vault Gate
CORNER_TILES = 4              # per rounded corner
HALF_STRAIGHT = STRAIGHT_TILES * 0.5          # 2.5
CORNER_RADIUS = CORNER_TILES * TILE_PITCH / (math.pi * 0.5)   # ~2.546 (arc length == 4 tiles)
RING_R = HALF_STRAIGHT + CORNER_RADIUS        # centre -> straight-side centreline (~5.046)
LANE_TILES = 3
BASE_DIST = RING_R + 0.5 + 0.32 + 1.3         # base plate centre distance from board centre
BASE_SHIFT = 0.5                              # shift base toward the deploy tile
BASE_SLOT_OFFSET = 0.6
PLATFORM_HALF = 8.75
PLATFORM_CORNER_R = 5.0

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


def build():
    nodes = {}

    def put(nid, pos, yaw, shape):
        nodes[nid] = {"id": nid, "pos": [r4(pos[0]), r4(pos[1])], "yaw": r4(yaw), "shape": shape}

    # ---- Outer loop 0..35 ----
    for k, (_key, _col, n, d) in enumerate(SEATS):
        yaw = math.atan2(d[0], d[1])  # heading of travel (Godot yaw: atan2(x, z))
        for t in range(-2, 3):
            nid = (9 * k + t - 1) % 36
            pos = (n[0] * RING_R + d[0] * t, n[1] * RING_R + d[1] * t)
            put(nid, pos, yaw, {"kind": "square"})
        centre = (d[0] * HALF_STRAIGHT + n[0] * HALF_STRAIGHT, d[1] * HALF_STRAIGHT + n[1] * HALF_STRAIGHT)
        for i in range(CORNER_TILES):
            nid = 9 * k + 2 + i
            s0 = i * TILE_PITCH
            s1 = (i + 1) * TILE_PITCH
            th = (i + 0.5) * TILE_PITCH / CORNER_RADIUS
            pos = (centre[0] + CORNER_RADIUS * (n[0] * math.cos(th) + d[0] * math.sin(th)),
                   centre[1] + CORNER_RADIUS * (n[1] * math.cos(th) + d[1] * math.sin(th)))
            # tangent = derivative of the arc
            tx = -n[0] * math.sin(th) + d[0] * math.cos(th)
            tz = -n[1] * math.sin(th) + d[1] * math.cos(th)
            put(nid, pos, math.atan2(tx, tz), {
                "kind": "arc",
                "center": [r4(centre[0]), r4(centre[1])],
                "radius": r4(CORNER_RADIUS),
                # angles measured from the side normal toward travel direction
                "theta0": r4(s0 / CORNER_RADIUS),
                "theta1": r4(s1 / CORNER_RADIUS),
                "normal": [n[0], n[1]],
                "dir": [d[0], d[1]],
            })

    # ---- Lanes 36..47 (inward from each Vault Gate) ----
    for k, (_key, _col, n, d) in enumerate(SEATS):
        yaw = math.atan2(-n[0], -n[1])
        for i in range(1, LANE_TILES + 1):
            nid = 36 + k * 3 + (i - 1)
            put(nid, (n[0] * (RING_R - i), n[1] * (RING_R - i)), yaw, {"kind": "square"})

    put(48, (0.0, 0.0), 0.0, {"kind": "center", "radius": r4(RING_R - LANE_TILES - 0.5)})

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
        bc = (n[0] * BASE_DIST + d[0] * BASE_SHIFT, n[1] * BASE_DIST + d[1] * BASE_SHIFT)
        o = BASE_SLOT_OFFSET
        slots = []
        for (a, b) in [(-1, -1), (1, -1), (-1, 1), (1, 1)]:
            slots.append([r4(bc[0] + d[0] * a * o + n[0] * b * o), r4(bc[1] + d[1] * a * o + n[1] * b * o)])
        players[key] = {
            "seat_index": k,
            "color_hex": col,
            "side": ["north", "east", "south", "west"][k],
            "side_normal": [n[0], n[1]],
            "travel_dir": [d[0], d[1]],
            "base_center": [r4(bc[0]), r4(bc[1])],
            "base_slots": slots,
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
            "type": "rounded_ring",
            "units": "tile",
            "axes": "godot_xz",
            "tile_pitch": TILE_PITCH,
            "tile_size": 0.9,
            "ring_half_extent": r4(RING_R),
            "straight_half_length": HALF_STRAIGHT,
            "corner_radius": r4(CORNER_RADIUS),
            "platform_half_extent": PLATFORM_HALF,
            "platform_corner_radius": PLATFORM_CORNER_R,
            "base_plate_size": 2.6,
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
    # consecutive loop tiles must be exactly one pitch apart (no jumps)
    for i in range(36):
        a = nodes[str(i)]["pos"]
        b = nodes[str((i + 1) % 36)]["pos"]
        dist = math.hypot(a[0] - b[0], a[1] - b[1])
        assert 0.9 <= dist <= 1.05, f"loop gap {i}->{(i + 1) % 36}: {dist:.3f}"
    for k in range(4):
        gate = nodes[str((9 * k - 1) % 36)]["pos"]
        first = nodes[str(36 + 3 * k)]["pos"]
        assert abs(math.hypot(gate[0] - first[0], gate[1] - first[1]) - 1.0) < 1e-3
    print("board geometry OK: 36-tile contiguous loop, 4 straight lanes, centre vault")


if __name__ == "__main__":
    board = build()
    validate(board)
    for p in OUT_PATHS:
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            json.dump(board, f, indent=2)
        print("wrote", p)
