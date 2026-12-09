# Forever Craft

Live profession leveling guide & optimizer for **World of Warcraft: Forever** (Classic+, level 60 cap). Calculates the cheapest crafting route for all 8 professions right inside the game using your live Auction House prices and exact WoW: Forever skill-up levels — no companion app, login, or extra addons required.

## Quick Start (3 Steps)
1. **Pick your profession & goal:** Click the golden **FC** minimap button (or type `/fc`). Forever Craft detects your learned professions, skill level, and bags/bank automatically. Pick a target (`1 -> 300`, or an alt cooldown goal like `230 Mooncloth`) and choose **Fastest**, **Balanced**, or **Cheapest**.
2. **Buy your shopping list:** Visit any Auctioneer, click **Scan AH** for live prices, and use the docked **FC Buy List** (`1. Check Price -> 2. Confirm Buy` per material, with a price-spike guard and 1-click Merchant Buy for vendor thread/vials).
3. **Craft & follow trainer pins:** Open your profession window — the docked companion bar selects each recipe in 1 click, pins your next trainer with boat/flight directions, and alerts you the moment you hit the skill cap so you stop overcrafting.

## Highlights
- **All 8 Crafting Professions:** Tailoring, Leatherworking, Alchemy, Blacksmithing, Engineering, Enchanting, Cooking, and First Aid — using all `2,177` exact WoW: Forever thresholds and automatic intermediate reuse (Bolts, Blasting Powders, Grinding Stones).
- **Live Auction House Prices:** Reads prices automatically from **aux / auxForever**, **Auctionator**, or **TSM** if installed, or runs a built-in ~3s **Scan AH** directly at any Auctioneer (with bundled sample prices ready before your first visit).
- **Clean by Default, Deep When You Want It:** Simple 2-row setup up front; click **Options** anytime for Working Overtime perk (`0/5-5/5`), faction vendor discounts (`0%/-10%/-20%`), green-recipe tolerance, bad-luck mat buffers, AH resale, Disenchant recovery, craft-time weighting, and shareable codes.
- **Docked AH Buy List & 1-Click Merchant Bar:** 2-click commodity buying, >25% price-spike guard with Skip, in-mail tracking across reloads, Auctionator list export, and 1-click 5-pack-safe vendor mat buying.
- **Trainer Map Pins & Mini-HUD:** Click **Pin** on any trainer row (or `/fc trainer`) for a native Blizzard map pin + SuperTrack arrow (and TomTom) with flight path, boat, zeppelin, and tram directions. Toggle the draggable Mini-HUD with `/fc mini`.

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
| `/fc mini` | Toggle the compact floating Mini-HUD |
| `/fc trainer` | Pin your next trainer waypoint & print flight/boat route |
| `/fc scan` | Run a live AH scan while at an Auctioneer |
| `/fc scanprof` | Run a targeted scan of only the active profession's mats |
| `/fc sync` | Sync current tab skill (if learned) and bags without switching tabs |
| `/fc export` | Open the `FC1` / `TSM` Import & Export popup |
| `/fc reset` | Reset saved window, Mini-HUD & minimap button positions |

## Zero Dependencies
Forever Craft is pure Lua 5.1 with zero bundled libraries (no Ace3 / LibDBIcon required). Optional live price integration works out of the box if `aux-addon`, `auxForever`, `Auctionator`, or `TradeSkillMaster` is enabled.

## Attribution
Game data sourced from Blizzard Battle.net API, [Azeroth DB](https://azeroth.wiki/forever/professions), [Forever AH](https://forever-ah.com), and QuestieDB. World of Warcraft is a trademark of Blizzard Entertainment, Inc.
