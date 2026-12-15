# Ads: how the game earns money

**The idea.** Income = players who come back × ads per day × price per ad. The first number matters
most: a player who stays for a month sees far more ads than one who is annoyed on day one. So the plan
leans on ads that players choose, adds a few full-screen ads where Google allows them, and raises
the pressure only when the numbers show that it doesn't drive people away.

## What an ad pays

Average in the USA on Android in 2026, per 1,000 ads shown
([Playio, May 2026](https://blog.playio.co/rewarded-ad-benchmarks-2026)):

| Kind | USA |
|---|---|
| Rewarded video (the player chooses it) | about $16.50 |
| Full-screen between matches | about $10 |
| Banner | about $1.20 |

Other countries pay less, many of them far less. No reliable 2026 figures for East Africa were found.

**Example for 1,000 daily players**, if each sees 1 rewarded and 1 full-screen ad a day. The second
line is a guess, to be replaced by our own numbers after two weeks:

| Players from | A day | A month |
|---|---|---|
| USA | about $26 | about $800 |
| Countries with low ad prices (guess: $2 and $1) | about $3 | about $90 |

So translations and store pages for countries with high prices are worth as much as more ads.

## Step 1: launch (built)

| Ad | Where | Limits |
|---|---|---|
| Rewarded: match coins again | Results screen | 10 a day |
| Rewarded: +60 coins | Top of the shop | 5 a day |
| Full-screen | When a match is over, over the results | First after match 3, then every 2nd match, at least 3 minutes after any other ad |
| Bonus video (rewarded interstitial) | Every second full-screen break | Announced for 5 seconds with NO THANKS, pays 40 coins |
| Banner | Bottom of the shop, online lobby, room setup and Thief School | Never on the home screen or during a match |
| At a table | Results screen: "+50 coins" (the next entry) | Counts as a double |

"Remove ads" and Premium switch off full-screen ads, bonus videos and banners. Ads that the player
chooses stay.

- A new player gets no ads and no consent question before finishing a first match.
- Nothing is shown during a match, in Thief School, or after pressing PLAY. Google Play forbids
  full-screen ads that surprise people, such as [at the start of a level](https://support.google.com/googleplay/android-developer/answer/12271244);
  the end of a level is the recommended place.
- Banners pay the least, so they are only where nobody plays: the menus, with space kept free
  for them. Never over the board.
- Test builds always show Google's test ads (`Ads.gd`, `TEST_IDS`), whatever `ads.json` says.
- All limits can be changed without a new version: Firebase console > Remote Config > `ads`.
  `{"on": false}` switches every ad off at once.

| Name in `ads` | Meaning | Start |
|---|---|---|
| `on` | All ads on or off | true |
| `first_match` | Finished matches before the first full-screen ad | 3 |
| `bonus`, `bonus_coins` | Every second break is a bonus video, and what it pays | true, 40 |
| `banner` | Banners in the menus | true |
| `every` | Full-screen ad after every n-th match | 2 |
| `gap` | Least seconds since the last ad | 180 |
| `doubles`, `gifts` | Rewarded ads a day | 10, 5 |
| `gift_coins` | Coins per shop ad | 60 |

## Step 2: two weeks after launch, tune

Look at Firebase Analytics (`ad_reward`, `ad_break`, `match_quit`) and at AdMob. Change **one** number
at a time and wait a week.

| If | Then |
|---|---|
| Fewer than 3 in 10 daily players watch a rewarded ad | Raise `gift_coins`, or make the button more visible |
| Players return as before, and matches are short | `every`: 1, keep `gap` at 180 |
| The share of players returning the next day drops by more than 1 point in 100 | Undo the last change |

## Step 3: from about 1,000 daily players, more bidders

Connect more ad networks in AdMob ("bidding"), so that they compete for every ad: AppLovin first
(it had the largest share of ad income on Android in [Q3 2026](https://tenjin.com/blog/ad-mon-gaming-2026/)), then Unity, Liftoff
and Mintegral. Each needs an account and a small library in `firebase/android/`.

## Step 4: sell something

- "Remove ads", Premium and coin packs: built, see [SHOP.md](SHOP.md).
- **More things to buy with coins.** The whole shop costs about 10,400 coins today. Somebody who plays
  daily has everything in a few weeks, and then has no reason to watch an ad. New items every month
  protect the ad income. This is the most valuable item on the list after launch.

## Step 5: later

- iPhone version: 52% of the ad income in the same Q3 2026 report came from iPhones.
- An ad when the game is opened again after several hours. Pays well, but annoys; test it last.
- More rewarded ideas: try a hat for three matches, one more mission a day.

## What the owner has to do

1. ~~AdMob account, app and ad units~~: done. The five ids are in `client/data/ads.json`.
2. AdMob > Payments: address, tax and bank details, if not done yet.
3. AdMob > Settings: add your phones as **test devices**, so that a release build on them shows test ads.
4. In AdMob: **Privacy & messaging** > publish the messages for Europe and the US states. Without
   them Europeans get no ads.
5. In AdMob: link the app to Firebase, and after release to its store page. Until then AdMob limits ads.
6. Put `app-ads.txt` (AdMob shows the line) on the developer website named in the store. Without it,
   advertisers pay less or not at all.
7. **Never tap your own live ads**, and ask friends not to. Google closes accounts for that. Register
   your phones as test devices in AdMob.

## Decide: who is the game for?

Google Play asks for the target age. **Recommended: 13 and older.** With younger children included,
a neutral age question and limited, non-personalised ads are required, which pay less, and only
[approved ad networks](https://support.google.com/admob/answer/6223431) may be used. The cartoon look can make Google doubt the answer, so
the store pictures and text shouldn't address children. Ads are limited to the rating "Teen".

## For developers

`client/autoload/Ads.gd` decides when ads appear. `LudoAds.java` in `firebase/android/` talks to AdMob
(the "Next-Gen" library; Google ends support for the older one in June 2027).
Test the rules with `godot --headless --path client -s res://tests/ads_test.gd`.
Real ads haven't been seen yet: that needs an Android build.
