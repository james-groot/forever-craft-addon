# Forever Craft (Free Open-Source Lua Engine)

Live profession leveling engine & in-game UI for **World of Warcraft: Forever** (Classic+, level 60 cap).

This public repository contains the **100% free, open-source Lua 5.1 addon engine** (`ForeverCraft/`). It ships with zero proprietary recipe, coordinate, or realm-snapshot datasets and loads any compatible `ForeverCraft_Data` pack registered via `_G.ForeverCraft.RegisterDataPack(pack)`.

## What's Inside the Free Engine (v1.4.0)
- **Live Route Solver (`Solver.lua`):** Dynamic-programming profession path optimizer with intermediate reuse, Working Overtime perk math, vendor discounts, AH resale, Disenchant valuation, bag-aware sunk-cost pricing, Cashflow Phase partitioning, and Pre-Flight readiness checks.
- **Route Lock-In & Orphan-Mat Protection (`Core.lua` + `UI.lua`):** Lock your route manually or automatically upon buying materials so filter clicks or AH rescans never silently rewrite your recipe path or strand bought mats; warns with 1-click Undo if an unlocked change drops owned/bought mats.
- **Low-Gold Cashflow Phases & 1-Click Merchant Bar (`AHDrawer.lua`):** Split heavy routes into bag-safe or budget-capped (`30g` / `50g` / `100g` / `My Gold`) buy -> craft -> vendor loops, with 1-click vendor mat buying and 12-stack Buyback-safe crafted item selling (skipping bags, bound, enchanted, and kept items).
- **Per-Item Dispositions & AH Skip & Re-Route:** Right-click any craft step to override `Auto / Keep / Vendor / DE / AH`, or click **Re-Route** in the AH Drawer when an item is 0-listed or price-spiked.
- **Bank, Mailbox & Alt Inventory Sync (`PlayerSync.lua` + `AHDrawer.lua`):** Account-wide same-realm/faction alt inventory sync, 1-click **Withdraw Phase Mats** at the Bank, and 1-click **Attach Mats for Alt / DE Greens** at the Mailbox.
- **Docked TradeSkill Companion & Mini-HUD (`CraftCompanion.lua`):** 1-click hardware Craft + Select, phase progress tracker, overcraft ding alerts + secure `/stopcasting`, and trainer waypoint pins (`Waypoints.lua`).

## Data Pack API
A Data Pack addon (such as `ForeverCraft_Data`) registers its dataset with:
```lua
_G.ForeverCraft.RegisterDataPack({
  meta = { ... },          -- professions, trainer milestones, tools, artisan quests
  routes = { ... },        -- zone routing and transit hubs
  items = { ... },         -- item metadata table
  recipes = { ... },       -- recipes grouped by profession slug
  scanItems = { ... },     -- scan item lists by profession slug
  prices = { ... },        -- regional starter price snapshots
})
```

## Installation
1. Place both `ForeverCraft/` (engine) and your `ForeverCraft_Data/` folder inside your WoW: Forever AddOns directory:
   ```text
   <World of Warcraft>/_forever_/Interface/AddOns/ForeverCraft/ForeverCraft.toc
   <World of Warcraft>/_forever_/Interface/AddOns/ForeverCraft_Data/ForeverCraft_Data.toc
   ```
2. **Fully quit and relaunch WoW: Forever** (`/reload` alone does not discover newly added addon folders).
3. Log in and click the **FC** minimap button or type `/fc`.

## Slash Commands
| Command | Action |
| --- | --- |
| `/fc` or `/forevercraft` | Toggle the Forever Craft window |
| `/fc lock` / `/fc unlock` | Lock or unlock your active route |
| `/fc mini` | Toggle the compact floating Mini-HUD |
| `/fc trainer` | Pin your next trainer waypoint & print travel directions |
| `/fc scan` / `/fc scanprof` | Run a full or profession-only live AH scan |
| `/fc sync` | Sync current tab skill and bags/bank |
| `/fc export` | Open the `FC1` / `TSM` Import & Export popup |
| `/fc reset` | Reset saved window, Mini-HUD & minimap button positions |

## Zero Dependencies
Pure Lua 5.1 with zero bundled libraries (no Ace3 / LibDBIcon). Optional live price bridges work automatically with `aux-addon`, `auxForever`, `Auctionator`, and `TradeSkillMaster`.

## License & Attribution
MIT License. World of Warcraft is a trademark of Blizzard Entertainment, Inc.
