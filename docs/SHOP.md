# Coins, purchases and Premium

**Status (December 2026): built and tested on a computer, not yet on a phone.** The owner decided:
entry of 50 coins with private rooms free, both "Remove ads" and Premium, support address
hello@shelnovalabs.com. Ads are in [ADS.md](ADS.md).

## How it works

```
Phone ──Google sign-in (Credential Manager)──> ID token ──> our server checks it with Google's keys
Phone ──Google Play purchase (RevenueCat SDK)──> RevenueCat checks the receipt with Google
Phone ──"paid"──> our server asks RevenueCat (public key) ──> adds coins / Premium ──> "wallet"
```

- **The server keeps the balance.** The phone keeps the last answer plus what happened since
  (`ops`: coins earned, items bought with coins) and sends it whenever it is connected. So the game
  works offline, and the server only refuses what can't be true. Coins earned on the phone are
  believed up to **2,000 a day** (4,000 with Premium); unused days add up to two weeks. The game
  stops at the same limit, so an honest player never sees coins disappear.
- **Guests can play everything.** Buying needs Google sign-in, so that nothing bought is lost with
  the phone. Signed-in players also get their level, missions and looks back on a new phone.
- **Privacy:** the server stores only a scrambled number of the Google account (no name, no email).
  RevenueCat and Google see a separate scrambled buyer id, never the player id.
- Payments that take longer (cash in a shop, for example) or are given back by Google are found
  when the player is next online, at the latest the next day.

| Where | What |
|---|---|
| `client/data/shop.json` | All numbers: entry, prizes, gifts, limits, what each product gives |
| `client/data/cosmetics.json` | Items; `"price": -1, "from": "premium"` = only with Premium |
| `server/cloudflare/src/wallet.js` | Balance, gifts, sign-in, payments |
| `client/autoload/Store.gd`, `firebase/android/.../LudoShop.java` | Sign-in and Google Play |
| `client/scenes/app/Shop.gd` | COINS tab |
| RevenueCat project "Ludo Heist" | Products and the entitlements `no_ads` and `premium` |

Tests: `npm run wallet` and `client/tests/store_test.gd` (both need `npm run dev:test`; the
second also `node test/fakes.mjs`).

## What is still needed before real money flows

1. **Google Play Console** (developer account): create the app `com.ludoheist.battleroyale` and the
   seven in-app products with exactly these ids and prices: `remove_ads` $2.99, `premium` $7.99,
   `premium_upgrade` $4.99, `starter_pack` $1.99, `coins_500` $0.99, `coins_3000` $4.99,
   `coins_8000` $9.99. Set lower prices for East Africa, India and Brazil.
2. **RevenueCat** > project Ludo Heist > app > connect a Google Play service account, so that it can
   check receipts ([guide](https://www.revenuecat.com/docs/service-credentials/creating-play-service-credentials)).
3. **Signing key:** Google sign-in only works for apps signed with a key that Firebase knows. The
   debug key of this computer is registered. After the first upload to Google Play, add the
   SHA-1 of the Play app signing key: `firebase apps:android:sha:create <app id> <sha1>`.
4. **License testers** in the Play Console, then test purchases in a closed test. Test purchases are
   paid out like real ones, so only add people you trust.
5. **Google sign-in screen**: Google Cloud console > APIs & Services > OAuth consent screen: add the
   privacy policy link and the app logo, and publish it.

## Original plan

The rest of this page is the plan the owner approved. Changes since: five new hats, four dice
and three boards (three items are Premium only, one comes with the starter pack); bots in online
matches are named "BOT ...".

## What Ludo King does

From its [App Store page](https://apps.apple.com/us/app/ludo-king/id993090598) (USA, December 2026):

| Product | Price |
|---|---|
| King Pass (no ads and more) | $9.99 |
| Coins: 10K / 50K / 100K / 500K / 1 million | $1.19 / $2.49 / $4.99 / $7.49 / $11.99 |
| Diamonds: 100 / 2,000 | $0.99 / $9.99 |
| Premium spin of a prize wheel | $2.49 |

Players [pay coins to enter an online match](https://gamingonphone.com/guides/ludo-king-tips-and-tricks-to-earn-coins/)
and the winners get more back. Nobody stays broke: daily gifts, a free wheel every few hours
and ads hand out new coins.

**What we copy:** entry coins, free refills, coin packs, one Premium product without ads.
**What we leave out:** a second currency (one is easier to understand) and paid prize wheels (many
countries restrict paid random prizes).

## 1. Live matches cost coins

| Table | Entry | 1 v 1: winner gets | 4 crews: 1st / 2nd get | Opens at |
|---|---|---|---|---|
| Back Alley | 50 | 90 | 120 / 60 | start |
| Casino | 250 | 450 | 600 / 300 | level 5 |
| Royal Vault | 1,000 | 1,800 | 2,400 / 1,200 | level 10 |

- A tenth of all entry coins disappears. That keeps coins worth something, which makes ads and coin
  packs worth something.
- **Launch with the first table only.** Every extra table splits the players, and people would
  wait for nobody. Open Casino at about 500 daily players and Royal Vault at about 2,000.
- Private rooms with friends, same Wi-Fi, bots, pass and play and the weekly heist stay free.
- Match coins from the board are no longer paid on top at a table; the prize replaces them.
- Bots still fill empty seats after 20 seconds, but they are **marked as bots**. Where coins are
  at stake, nobody should believe that a bot is a person.
- Leaving loses the entry. If our server fails, everybody gets the entry back.

**Nobody gets stuck.** New players start with 300 coins. Coins keep coming from missions
(about 250 a day), bot matches, a daily gift (50, rising to 200 on day 7) and ads. Below 50 coins
the game offers a free refill of 100, three times a day.

## 2. What is for sale

| Product | Price (USA) | Contents |
|---|---|---|
| **Remove ads** | $2.99 once | No more full-screen ads. Ads for coins stay, because they are the player's choice |
| **Premium: Master Thief** | $7.99 once | No full-screen ads, golden hat, dice and board that nobody else has, name in gold, coins of bot matches doubled without watching an ad |
| **Starter pack** | $1.99, once per player | 1,000 coins and a hat. Offered after the fifth match |
| Coins, small | $0.99 | 500 |
| Coins, medium | $4.99 | 3,000 |
| Coins, large | $9.99 | 8,000 |

- Somebody who bought "Remove ads" can move up to Premium for $4.99.
- Coins are worth more here than in Ludo King, because our hats cost 200 to 2,000 coins, not
  tens of thousands.
- Google Play can set a lower price for each country. Do that for East Africa, India and Brazil.
- Money never buys better dice, gadgets or moves. "Looks only, never power" stays true.
- Later, when there is enough to fill it: a season pass ($4.99, 8 weeks) with new hats and boards.

**The shop needs more goods first.** All items together cost about 10,400 coins, so two large
packs would buy everything. Target for launch: 12 more items, 4 of them Premium only.

## 3. What has to be built, in this order

1. **Sign in with Google** (Firebase). Without it, somebody who bought coins loses them with the phone.
   Playing without an account stays possible; buying requires it.
2. **Coins kept on our server** (Cloudflare). Today coins are a number in a file on the phone, and anyone
   can change it. As soon as coins cost money, the server must keep the balance, take the entry and
   pay the prize. Coins earned offline are accepted up to a daily limit, so cheating isn't worth it.
3. **Tables and prizes** in online play, the daily gift and the refill.
4. **Purchases** through Google Play. RevenueCat checks each payment and tells our server, which then adds
   the coins or Premium. A shop tab "COINS" and a Premium page.
5. **More items.**
6. Test purchases with Google's test cards in a closed test, then launch.

Steps 1 to 3 can be finished and tested without a store account. Step 4 needs one.

## 4. Rules we must keep

- **Coins can never become money, gifts or prizes**, and can't be sold or sent to other players. Google
  Play [forbids](https://support.google.com/googleplay/android-developer/answer/9877032) staking money, or items bought with money, for anything of real value.
- Because bought coins can be staked in a game with dice, some countries may treat it as simulated
  gambling and raise the age rating. Answer the rating questions in the Play Console honestly, and
  have this checked for each launch country. It is another reason to aim at **13 and older**.
- Don't use words such as "bet" or "jackpot". Use "entry" and "prize".
- Show refunds, prices and what Premium contains clearly before the payment.

## 5. How we know it works

| Number | Good sign | If not |
|---|---|---|
| Daily players who play a live match | 4 in 10 | Lower the entry, raise the gifts |
| Players with fewer than 50 coins | under 1 in 10 | More free coins |
| Players who ever pay | 1 to 2 in 100 | Change the starter pack first |
| Average balance | rises slowly | If it explodes: new items, or a higher share that disappears |

The first three targets are estimates, to be replaced by our own numbers after a month.
