# Online play: how it works and how to host it

Phones send intentions such as "roll" or "move 2". The server rolls the dice, checks every action
against the legal moves and sends the result to everyone. There are two servers that speak the same
language:

- **Godot**, for same-Wi-Fi matches inside the app, and for a rented machine. It uses the game's
  own `RulesEngine`.
- **JavaScript**, for internet play on Cloudflare's free plan. It has its own copy of the rules,
  and a test proves that both copies agree.

| Part | File |
|---|---|
| Godot server | `client/scripts/net/GameServer.gd` |
| Standalone start script | `client/server/server_main.gd` |
| Cloudflare server | `server/cloudflare/src/index.js` |
| Its copy of the rules | `server/cloudflare/src/rules.js` |
| Client connection and reconnecting | `client/autoload/NetClient.gd` |
| Lobby screen | `client/scenes/app/OnlineLobby.gd` |
| Soak and cheating test, Godot server | `client/tests/online_test.gd` |
| The same for a server that is already running | `client/tests/remote_test.gd` |

## Two ways to play

- **Same Wi-Fi.** One phone hosts, friends type its 7-letter code. It needs no server and
  no account, and works today. The code is the phone's address on the local network. Only
  private addresses are accepted, so a code can't point at a machine on the internet.
- **Internet.** Private rooms with a 5-letter code, and ranked quick match. This needs a
  hosted server. The lobby shows it only when `client/data/net_config.json` holds an address.

## Hosting on Cloudflare (free)

Cloudflare's free plan can't run Godot, so `server/cloudflare/` is the same server written in
JavaScript, with the same messages. It runs as one Durable Object: a small program with its own
storage, in which everybody meets. It sleeps while nobody plays.

```
cd server/cloudflare
npm install
npx wrangler login      # opens the browser; only the account owner can do this
npx wrangler deploy     # prints the address
```
Then set `{ "server_url": "wss://<that address>" }` in `client/data/net_config.json` and build
the app. `npm run dev` runs the server on this computer at `ws://127.0.0.1:8787`.

**The rules exist twice**, in `client/scripts/rules/` and in `src/rules.js`. After every rule
change, change both, then let the JavaScript replay matches recorded by the game. It reports any
difference:
```
godot --headless --path client -s res://tools/record_rules.gd -- <file.jsonl> 300
cd server/cloudflare
npm run parity -- <file.jsonl>
```

**Testing the server.** `npm run dev:test` starts it with short waits. Then, from the project folder:
```
godot --headless --path client -s res://tests/remote_test.gd -- ws://127.0.0.1:8787 10
```

**What the free plan allows** (December 2026; every limit starts again at midnight UTC)

| Limit | What it means here |
|---|---|
| 13,000 GB-seconds a day | A server that is awake all day uses about 11,100, so it fits |
| 100,000 requests a day; 20 phone messages count as one | By calculation about 8,000 matches a day |
| 100,000 stored rows a day | Running matches are saved every 5 seconds: at most 17,300 a day |

Above a limit, online play stops until midnight UTC. Nothing is charged on the free plan, and
bot and same-Wi-Fi matches keep working. The paid plan (5 US dollars a month) raises the limits and
needs no change in the code. At most 250 rooms are open at once (`MAX_ROOMS` in `src/index.js`).

**New versions.** A deploy restarts the server. Running matches continue from the last save, so
players lose at most about 5 seconds of play.

**Measured** with `wrangler dev` on a desktop PC, not on Cloudflare itself: with 400 people
playing, 95% of the answers came within 0.014 s. After a restart, all 80 of 80 players got back
into their matches.

## Hosting on a rented machine (Godot server)

1. Build and run the image (needs Docker):
   ```
   docker build -f server/Dockerfile -t ludo-heist-server .
   docker run -d --restart unless-stopped -p 8910:8910 -v ludo-data:/data ludo-heist-server
   ```
   Without Docker: `python server/build.py`, then run the two commands it documents.
2. Put a proxy with a certificate in front of it. Phones should connect with `wss://`, not
   `ws://`. With Caddy this is the whole configuration:
   ```
   play.example.com {
       reverse_proxy localhost:8910
   }
   ```
3. Set `{ "server_url": "wss://play.example.com" }` in `client/data/net_config.json` and
   build the app again.

Things to know before choosing a host:
- Run **one instance**. Rooms live in memory, so two instances can't see each other's rooms,
  and a restart ends running matches. Choose a host that keeps long WebSocket connections open.
- `/data` holds `players.json` (hashed secret, name, rating, looks, last day seen) and
  `diagnostics.jsonl`. Back it up and keep it private.
- Built-in limits: 2,000 connections, 300 rooms, 25 messages a second per player, 8 KB a
  message. Change the room limit with `-e MAX_ROOMS=100`. Above it, players are told the server
  is full.
- Traffic is about 1.2 KB a second per player, so 1,000 people playing use roughly 4 GB an hour.
  Check what the host charges for outgoing data.
- The server uses one processor core, so a faster core helps and more cores do not.
- App and server must have the same ruleset version. An older app is asked to update, so
  publish the app before or together with a server that has new rules.

## What happens when something goes wrong

| Situation | Result |
|---|---|
| Connection drops | The phone retries for 60 seconds and gets the full match back |
| Player gone for 8 seconds on their turn | A bot plays until they return |
| Player online but idle for 25 seconds | A bot finishes the turn; after two such turns it plays on until they tap |
| Player leaves a ranked match | A bot plays on, and the player is rated as having lost to everyone who stayed |
| Everybody gone for 2 minutes | The room is closed |
| Cloudflare server restarts | The match continues from the last save |
| Godot server restarts, or a phone is away until the match is over | The player is told that the match can't be continued |

## Messages (JSON text frames, `t` is the type)

| From the phone | Meaning |
|---|---|
| `hello {v, ruleset, id, secret, name, looks}` | First message. The id and secret are random and made by the game |
| `create {size}`, `join {code}`, `quick {size}`, `start`, `leave` | Rooms |
| `act {action, version}` | Roll, move or gadget. `version` must match the state the player saw |
| `emote {id}` | One of six fixed emotes. There is no text chat |
| `back` | The player touched the screen after a bot took over |
| `diag {events}` | Diagnostics, only with consent |
| `forget` | Erase this player |
| `sync {ops, save}` | Coins earned and items bought on the phone, and progress ([SHOP.md](SHOP.md)) |
| `gift`, `refill` | Daily gift, refill below 50 coins |
| `google {token, use}` | Sign in with Google; `use` takes over the player the account already has |
| `paid` | Something was bought: check with RevenueCat |

| From the server | Meaning |
|---|---|
| `welcome {rating, season, lan, in_room, playing}`, `forgotten`, `error {code}` | Answers |
| `room {...}`, `left` | Lobby contents. Quick matches also have `entry` and `prizes` |
| `wallet {coins, owned, op, premium, no_ads, account, gift, refills}` | Balance. `got` + `amount` when coins were just added, `save` when the server has more progress |
| `prize {place, coins, entry, draw}` | After a match for coins |
| `account_found {coins, name}`, `account {id}` | Signing in found another player, and taking it over |
| `match_start {seat, state, players, turn_seconds}` | Also sent after a reconnect |
| `update {events, state, turn_seconds}` | After every action. The online test also asks for `sum`, a checksum of the state |
| `sync {state, turn_seconds}` | The last action was refused; this is the truth |
| `emote`, `away`, `rating {value, delta, season}` | |

## Ranks and names

Ranks use Elo (K = 32) between the people in a quick match; bots never count. Ratings start
at 1000, and each calendar quarter is a season that pulls them halfway back to 1000.

In a quick match strangers meet, so they see generated names ("Thief 5F20"), never typed
ones. Typed names appear only in private rooms.

## What has been tested

`client/tests/online_test.gd` plays full four-player matches with connections cut at random,
and compares the state on every client with the server after every action. It also tries
cheating, junk messages and stolen ids. The longest run was 50 matches, 27,060 states and
no mismatch, all on one computer.

The Docker image was built and run on 2026-12-14, limited to one core and 512 MB. Player data
survived a restart. `client/tools/load_test.gd` then played ranked 4-player matches at human speed
from the same computer:

| Players at once | Half of the answers within | 95% within | 99% within |
|---|---|---|---|
| 800 | 49 ms | 0.12 s | 0.18 s |
| 1,200 | 51 ms | 0.18 s | 0.29 s |
| 1,600 (too many) | 0.2 s | 0.57 s | 0.77 s |

Memory stayed under 120 MB. The default of 300 rooms allows 1,200 people in full 4-player rooms.
A rented machine may be slower than this computer, so run the same test against it:
`godot --headless --path client -s res://tools/load_test.gd -- wss://play.example.com 200 60`

**Not tested:** real phones on mobile data, and the `wss://` proxy in front of the server.
