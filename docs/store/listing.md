# Store listing (Google Play draft)

The Play Console is filled in with [play_console_prompt.md](play_console_prompt.md). Keep the texts the same in both.

**Title (30 max):** Ludo: Heist - Battle Royale

**Short description (80 max):** Ludo with loot. Grab it, steal it, and bank it before your rivals do.

**Full description (4000 max):**

```
It's Ludo, but every thief on the board is carrying something worth stealing.

Run the track, grab gold and diamonds, and get home to your vault before someone lands on you. Loot you carry can be stolen. Loot you bank is safe. The first crew to reach the target wins.

• EVERY ROLL IS A CHOICE. Bank now, grab one more chest, or chase the thief with the crown?
• STEAL THE CROWN. Mid-match the Royal Vault opens and everyone goes for it.
• LATE COMEBACKS. In the last rounds bags and chests count double.
• GADGETS. Blaster, Dynamite, Smoke and Shield. One per turn, so pick your moment.

PLAY YOUR WAY
• Battle Royale: four crews, one vault
• Heist Duel: a quick one against one
• Master Heist: longer routes and closed lanes, for players who know every trick
• Weekly Heist: a different rule every week
• Online: quick matches, or a private room with friends
• Pass & Play: share one phone, or join up on the same Wi-Fi

MAKE IT YOURS
Collect hats, dice and boards with the coins you earn by playing. They change how you look, never how strong you are.

EASY TO START
Thief School teaches you the rules in your first match. You don't need an account to play, and matches against bots work offline.

FOR EVERYONE AT THE TABLE
Colour-blind symbols, larger text, a left-handed layout and reduced motion are built in. Play in English, Español, Français, Português or Kiswahili.

Ludo: Heist is free to play, with ads and optional purchases.
```

## Pictures

| File | Use |
|---|---|
| `feature_graphic.png` (1024x500) | Feature graphic |
| `1_menu.png` ... `6_shop.png` (1080x1920) | Phone screenshots (updated with new Home Screen, upgraded board & avatars) |
| `tablet/1_menu.png` ... `tablet/6_shop.png` (1920x1080) | Tablet screenshots (16:9 landscape, valid for both 7-inch and 10-inch Play Console slots) |
| `build/store/trailer.mp4` (29 s, 1080x1920, not in git) | Trailer. Re-record with `client/tools/record_trailer.gd` |

## Check before submitting

- Tick "Contains ads", and declare the advertising id in the Play Console ("Advertising or marketing").
  Target age: see [../ADS.md](../ADS.md).
- Is the name free? Search the store and trademark registers for "Ludo Heist" in each launch country.
- Content rating form: cartoon violence (thieves knocked out), dice, **in-app purchases**, players can
  interact online. Coins that can be bought are staked in online matches: answer the questions on
  simulated gambling honestly ([../SHOP.md](../SHOP.md)). Never use the words "bet" or "jackpot".
- Tick "Contains in-app purchases". Support email: hello@shelnovalabs.com.
- Data safety form: take the answers from [../PRIVACY.md](../PRIVACY.md), and publish that page
  at a public address.
- A release build needs the owner's signing key. The existing APK is a debug build.
