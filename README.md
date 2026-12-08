# Forever Craft

Live profession leveling optimizer addon for **World of Warcraft: Forever** (Classic+, level 60 cap). Calculates the cheapest route for all 8 crafting professions directly inside the game using your live Auction House prices and exact WoW: Forever skill thresholds — no companion app, login, or external libraries required.

## What It Does
- **Minimap Button (`FC`) + Full In-Game Wizard:** Click the golden `FC` button on your minimap (or type `/fc`) to pick any of the 8 crafting professions (`Tailoring`, `Leatherworking`, `Alchemy`, `Blacksmithing`, `Engineering`, `Enchanting`, `Cooking`, `First Aid`), any `From -> To` skill range, 1-click Forever alt presets (`230 Mooncloth`, `250 Salt Shaker`, `275 Transmute`, `1 -> 300`), `Fastest / Balanced / Cheapest` priority, `Working Overtime (0–5)`, vendor discounts (`0% / -10% / -20%`), `Green` tolerance, closed-loop `+1σ / +2σ` RNG risk margins, craft-time weighting (`Off / 30g/h / 60g/h / 120g/h`), `Disenchant` EV vs. vendor sell-back (with separate `Expected` / `Safe -1σ` DE risk), `Trainer-only`, and `AH resale`.
- **Live Auction House Prices:**
  1. Reads live scanned prices automatically from **aux / auxForever**, **Auctionator**, or **TSM** if installed.
  2. Built-in **1-click Scan AH** button at any Auctioneer — runs a fast ~3s full `getAll` order-book scan when off cooldown, or Shift-click / automatic fallback to a targeted scan of just the active profession's crafting materials (`22–164` items).
  3. Ships with a bundled fallback snapshot so routes work immediately before your first AH visit.
- **Exact 3-Pass Solver in Pure Lua 5.1:** `2,177` exact WoW: Forever recipes, intermediate reuse coupling (Bolts, Blasting Powders, Grinding Stones ride to grey at `0c` waste), order-book clearing curves, and mandatory Enchanting rod milestones.
- **Live In-Game Sync:**
  - Automatically reads your character's learned professions, exact current skill level, faction, and bags + cached bank.
  - Highlights your current active step in gold and checks off completed steps as you level up.
  - Subtracts materials already in your bags/bank from your shopping list and out-of-pocket gold (`Use Bags`).
  - Click any step to select that recipe in your open TradeSkill window; click any AH shopping item while at the Auctioneer to search it immediately.
  - Shared `FC1:...` config Import/Export string + `TSM` shopping export.

## Installation
1. Download `ForeverCraft.zip` from the latest Release (or the Forever Craft website).
2. Extract it into your WoW: Forever AddOns directory so `ForeverCraft.toc` sits directly inside a `ForeverCraft` folder (not double-nested, and inside `_forever_`, not `_classic_era_` or `_retail_`):
   ```text
   <World of Warcraft>/_forever_/Interface/AddOns/ForeverCraft/ForeverCraft.toc
   ```
3. **Fully quit and relaunch WoW: Forever** (`/reload` alone does not discover newly added addon folders).
4. Verify **Forever Craft** is checked in the Character Select **AddOns** list, log in, and click the golden **FC** minimap button or type `/fc`.

## Slash Commands
| Command | Action |
| --- | --- |
| `/fc` or `/forevercraft` | Toggle the Forever Craft window |
| `/fc scan` | Run a live AH scan while at an Auctioneer |
| `/fc scanprof` | Run a targeted scan of only the active profession's mats |
| `/fc sync` | Sync learned professions, live skill level, and bags |
| `/fc export` | Open the `FC1` / `TSM` Import & Export popup |
| `/fc reset` | Reset saved window and minimap button position |

## Zero Dependencies
Forever Craft is pure Lua 5.1 with zero bundled libraries (no Ace3 / LibDBIcon required). Optional live price integration works out of the box if `aux-addon`, `auxForever`, `Auctionator`, or `TradeSkillMaster` is enabled.

## Attribution
Game data sourced from Blizzard Battle.net API, [Azeroth DB](https://azeroth.wiki/forever/professions), [Forever AH](https://forever-ah.com), and QuestieDB. World of Warcraft is a trademark of Blizzard Entertainment, Inc.
