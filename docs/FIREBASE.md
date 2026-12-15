# Firebase: what it does and how to use it

Project: `ludo-heist-game` ([console](https://console.firebase.google.com/project/ludo-heist-game/overview)).
It is on the free Spark plan without a payment card, so it can't cost anything. Matches don't
run here but on Cloudflare ([ONLINE.md](ONLINE.md)).

| What | For | Where in the game |
|---|---|---|
| Remote Config | Force update, maintenance, messages, moving the server | `client/autoload/LiveConfig.gd`, every platform |
| Analytics | Which modes and screens people use, where they stop | `client/autoload/Telemetry.gd`, Android only |
| Crashlytics | Crashes of the app and errors in our scripts | the same |
| Cloud Messaging | Push messages | the same; switch in Settings > News and events |
| Google sign-in | An account for buying, and for moving to a new phone | `client/autoload/Store.gd`, see [SHOP.md](SHOP.md) |

## Changing a running game (Remote Config)

Console > Remote Config. Change a value, press **Publish changes**. Phones read it when the
game starts, and at most once an hour when it returns to the front.

| Name | Effect |
|---|---|
| `min_version` | **Force update.** Games older than this only show "Time to update" |
| `latest_version` | Games older than this suggest an update once. The player can choose Later |
| `store_url` | Where the UPDATE button leads |
| `online_open` | `false` closes internet play. Bots and same Wi-Fi keep working |
| `server_url` | Moves every installed game to another server. Must start with `wss://`. Empty = built-in address |
| `ads` | How often ads appear, see [ADS.md](ADS.md) |
| `notice` | Message on the home screen: `{"en": "Double loot weekend!", "es": "..."}`. `{}` = none |

Versions are compared with `config/version` in `client/project.godot` (now 0.9.0). Raise that number
for every release. **Raise `min_version` only after the new version is available to everybody in the
store**, or players are locked out with nothing to update to.

`firebase/remoteconfig.json` holds the starting values. `firebase deploy --only remoteconfig` from
the `firebase/` folder **overwrites** what was changed in the console. To keep those changes, run
`firebase remoteconfig:get -o remoteconfig.json` first.

## What players agree to

Analytics and Crashlytics are off until the player says yes to "Help fix bugs?". So the numbers show
only the players who agreed, not all of them. Push messages are off until they are switched on in
Settings. Analytics doesn't read the advertising id; only AdMob does ([ADS.md](ADS.md)).

To send a push message: console > Messaging > new campaign > target the topic `news`, or
`news_en`, `news_es`, `news_fr`, `news_pt`, `news_sw` for one language.

## Events

`screen_view`, `match_end`, `match_quit`, `tutorial`, `shop_buy`, `ad_reward`, `ad_break`, `purchase_start`, `purchase_end`. Their contents are listed in
[PRIVACY.md](PRIVACY.md). Anything new that is sent must be added there.

## The Android plugin

Godot has no Firebase of its own. `firebase/android/` holds a small Java library and
`client/addons/ludo_firebase/` puts it into Android builds. After a change in the Java code:
```powershell
cd firebase/android
$env:JAVA_HOME = "C:\Program Files\Java\jdk-21"
.\gradlew installPlugin
```
- Android builds now use Gradle, which needs Godot's build template once: in the editor,
  **Project > Install Android Build Template**. It goes to `client/android/`, which git ignores.
- The library versions are listed in `firebase/android/build.gradle` and in
  `client/addons/ludo_firebase/export_plugin.gd`. Keep both the same.
- `firebase/google-services.json` and `client/data/firebase.json` hold the project's address and public
  key. Every app contains them; they aren't secret.

## Coins and rank on a new phone

Players who sign in with Google get everything back at once on a new phone ([SHOP.md](SHOP.md)).
Sign-in only works for apps signed with a key that Firebase knows: so far the debug key of this
computer. Add the Play app signing key after the first upload. Android's own backup is also on, for
guests.

## Not checked yet

Analytics, Crashlytics, push messages and the backup need a real Android build. In a debug
build, `Engine.get_singleton("LudoFirebase").crashNow()` makes a test crash; the report should
appear in the console after the next start.
