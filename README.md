# FOMO AI

A native iOS trading bot for FOMO. It either mirrors real FOMO trader wallets
(Hyperliquid fills → Alpaca) or trades on its own from live candles, and it
enforces its own risk limits before any order leaves the device.

- **SwiftUI**, iOS 17+, `@Observable` / `@Bindable`
- **Broker:** Alpaca (paper by default, live optional)
- **Data:** Hyperliquid's public info API + Alpaca market data
- **AI:** any OpenAI-compatible endpoint, with a deterministic on-device fallback
- **No mock data by default** — the demo feed is an opt-in sandbox at the bottom
  of the source picker

---

## Why Hyperliquid instead of a FOMO API

FOMO has no public API. Its app (bundle `family.fomo.app`, v1.107.1) is a React
Native/Expo client. Static analysis of the decrypted IPA shows:

| Piece | Finding |
| --- | --- |
| Social/backend | `https://prod-api.fomo.family/api/v2/…` (clans, leaderboard, thesis, follows) |
| Auth | Privy embedded wallets — `privy-id-token`, `privy-app-id`, MFA/passkey endpoints |
| Perps engine | `https://api.hyperliquid.xyz/info`, `/exchange`, `wss://api.hyperliquid.xyz/ws` |
| App actions | `https://app-actions.fomo.family` |
| Feature flags | `https://feature-flags.fomo.family` |

Direct calls to `prod-api.fomo.family` return **401** without a Privy token, so
integrating with FOMO's own backend would mean handling another company's
authentication and terms of service.

The important discovery is the next row: **FOMO routes perp trading through
Hyperliquid**, and Hyperliquid publishes every account's positions and fills via
a documented, keyless, read-only API. A FOMO trader is just a Hyperliquid
address, which makes copy-trading possible without touching FOMO's private
backend, without a FOMO login, and without scraping the app.

What this app does with that:

```
FOMO trader ──► wallet address ──► api.hyperliquid.xyz/info
                                        │
                                        ├─ clearinghouseState  → equity, positions, leverage
                                        └─ userFills / userFillsByTime → fills, dir, closedPnl
                                        │
                                   risk engine
                                        │
                                   Alpaca paper ──► orders
```

This is the same public data FOMO itself reads to render a trader's activity.

### What it deliberately does *not* do

- No FOMO password, OTP, or session token is ever requested.
- No reverse-engineered private endpoint is called.
- No attempt is made to place orders on Hyperliquid or on someone else's account.

### Can it log into my FOMO account?

No — and that is a deliberate design choice. A FOMO login goes through Privy,
and copying its `privy-id-token` out of the app would mean reimplementing another
company's authentication, which breaks their terms and would put your account at
risk. FOMO also has no public handle→wallet directory (its website serves only
generic app shells), so a handle cannot be resolved to an address without that
login.

What you get instead is everything needed to copy the *traders*: their Hyperliquid
wallets, which is the same data FOMO itself uses to render their activity. Paste
a wallet (or pick one from the leaderboard) and the bot follows it from there.

---

## How copying works

1. Add a wallet (paste `0x…` from a FOMO profile, or pick one from the public
   Hyperliquid leaderboard).
2. The engine polls fills every 20 seconds and turns them into copy signals.

| Hyperliquid `dir` | Copy action |
| --- | --- |
| `Open Long` | Buy spot |
| `Close Long` | Sell spot |
| `Long > Short` | Skipped (short) |
| `Open Short` / `Close Short` | Skipped (spot-only broker) |
| `Buy` / `Sell` (spot) | Buy / sell |

Symbols map from perp coins to Alpaca pairs (`BTC` → `BTC/USD`). Crypto orders
use `gtc` and fractional quantities (floored to 8 decimals); equity orders keep
`day` + notional sizing. Coins with no Alpaca pair (1000x contracts such as
`KPEPE`, or a perp that simply isn't listed) are skipped with a reason instead
of failing at order time. Position matching is normalised, so Alpaca's `BTCUSD`
position is recognised as `BTC/USD`.

### Risk engine

Every signal passes through the same gate before an order:

- per-trader allocation and per-trade weight, with an optional hard cap
- max % of equity per symbol and max total exposure
- daily trade cap and **daily-loss kill switch**
- minimum notional
- symbol allow/block lists
- dry-run mode (on by default) that logs simulated copies
- backlog clamp: after the app has been asleep, only fills from the last
  15 minutes are eligible, capped at 8 copies per cycle

---

## AI bot mode (no traders involved)

The engine switch on the Home tab has two modes:

| Mode | What it does |
| --- | --- |
| **Copy traders** | Mirrors the fills of the wallets you follow (above). |
| **AI bot** | Reads real Alpaca hourly candles for `BTC ETH SOL LINK AVAX LTC DOGE XRP`, decides on its own, and trades under the same risk limits. |

Every 5 minutes (or on **Run AI cycle now**) the bot:

1. Pulls the last 48 hourly closes per pair from
   `data.alpaca.markets/v1beta3/crypto/us/bars`.
2. Computes 6h vs 24h averages, 24h change, and hourly volatility.
3. Asks your OpenAI-compatible model for strict JSON (`buy` = share of equity,
   `sell` = share of the position), capped at 3 picks, long-only.
4. With no AI key it still runs a deterministic momentum fallback, so the engine
   is never a dead button.

Guardrails specific to the AI bot: it never shorts, never repeats a symbol in a
cycle, only trades pairs Alpaca actually lists, respects the allow/block lists,
sits out when the daily-loss kill switch is on, and logs every decision —
including skips — as an event.

The AI never touches Solana tokens or the FOMO app itself; it trades what the
broker can execute.

---

## Project layout

```
FOMOAI/
  App/                 entry point + root navigation
  Core/
    AppModel.swift     orchestrator: refresh, copy cycle, risk, wallet book
    Models.swift       Trader, TraderTrade (+ intent), settings, events
    Persistence.swift  UserDefaults/JSON store, Keychain, date parsing
    Theme.swift        design system, formatters, sparkline
  Services/
    HyperliquidClient.swift   public info API, fills, leaderboard, symbol mapping
    HyperliquidConnector.swift wallet → Trader/TraderTrade adapter
    Connectors.swift          demo, import, bridge connectors
    AlpacaClient.swift        orders, positions, account, clock
    AIService.swift           advisor, chat, autopilot plan
    ImportParser.swift        JSON/CSV parsing
    ScreenshotImporter.swift  on-device Vision OCR
    DemoData.swift            deterministic demo feed
  Features/            Home, Traders, Feed, Advisor, Settings, Onboarding
Samples/               example import payloads (JSON + CSV)
```

---

## Setup

1. Create an Alpaca **paper** account and generate API keys.
2. In the app: **Settings → Connections**, paste key ID + secret, test.
3. **Settings → FOMO Connect → FOMO Wallets · Hyperliquid**, add a wallet:
   - paste an address, or
   - tap **Load** for the public leaderboard and **Watch** an account.
4. Keep **Simulation** on until you have watched a few copy events.
5. Optional: turn on **AI Autopilot** in AI settings to rebalance follow weights.

### Finding a FOMO trader's wallet

Open the trader in FOMO → profile → wallet/receive, then copy the `0x…`
address. Only public on-chain activity is read.

---

## Alternative sources (kept as fallbacks)

- **Demo feed** — simulated traders; good for testing the pipeline.
- **Import** — paste JSON/CSV, or scan a screenshot with Vision OCR.
  Sample payloads live in `Samples/fomo-import.json` and `Samples/fomo-import.csv`.
- **Bridge** — point the app at your own endpoint:

```http
GET /traders                       → { "traders": [ … ] }
GET /trades?since=ISO8601&limit=50 → { "trades": [ … ] }
Authorization: Bearer <optional>
```

The bridge must be reachable over HTTPS (App Transport Security blocks plain
HTTP); use a tunnel such as `cloudflared` or `ngrok` for local testing.

---

## Limitations

- **Adding a wallet does not mirror existing open positions.** Only fills that
  arrive after the wallet is added are copied, which avoids instantly opening a
  dozen leveraged positions the first time you follow someone.
- **Alpaca paper crypto is spot-only.** Short entries are recorded in the feed
  and skipped with a reason; they are never turned into long spot buys.
- Perp leverage and funding are not replicated — only direction and timing.
- Hyperliquid's `userFills` returns the most recent 2,000 fills, so performance
  stats are computed from that window and are labelled as recent activity.
- The public leaderboard file is large (±40 MB); it is fetched on demand and
  cached for a day.
- Copy trading is risky. This is not investment advice, and past performance
  does not predict future results.

---

## Build

Requires Xcode 16+ (the project uses `objectVersion = 77` with a file-system
synchronized group).

```bash
open FOMOAI.xcodeproj
```

Bundle ID `com.fomoai.app`, display name **FOMO AI**, deployment target iOS 17.0.

### Run on a device without a Mac

An `.ipa` can only be produced with Apple's iOS SDK, so it is built on a macOS
runner in CI:

1. Push this folder to a GitHub repo.
2. **Actions → Build unsigned IPA → Run workflow** (or just push to `main`).
3. Download the `FOMOAI-unsigned-ipa` artifact and unzip it.
4. On Windows, install it with [Sideloadly](https://sideloadly.io) using your
   Apple ID (free accounts work; the app needs re-signing every 7 days).

The same thing locally on a Mac:

```bash
bash scripts/build-ipa.sh   # → out/FOMOAI-unsigned.ipa
```

The bundle is **unsigned**, which is what sideloading tools expect — they re-sign
it for your device. To ship through TestFlight/App Store you need a paid Apple
Developer account instead: open the project, set your team in *Signing &
Capabilities*, then **Product → Archive → Distribute App**.
