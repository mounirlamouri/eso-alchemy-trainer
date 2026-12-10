# Alchemy Trainer

An Elder Scrolls Online (PC) addon that levels Alchemy to 50 as cheaply as possible.

- **Plans the cheapest route:** for each stretch between Solvent Proficiency breakpoints, the
  cheapest solvent and reagent pair (potion or poison), priced through LibPrice (Tamriel Trade Centre
  first, then Arkadius Trade Tools, then Master Merchant; or Master Merchant first, a setting).
- **Shows the plan and its cost anywhere,** with a shopping list, before you go to a station.
- **Crafts at the station** in batches sized to the next breakpoint, and spends each skill point
  when the plan first needs it. A rank that unlocks nothing cheaper per XP is not bought: Solvent
  Proficiency 6 and 7 give no more XP than Purified Water.
- **Uses your own stock first.** Owned reagents are valued at market price by default, so rare ones
  are not burned; `set ownedValue 0` treats them as free.

![The plan window: rank 20 to 50, using only reagents already owned](docs/screenshots/plan.png)

![The alchemy station with the Start levelling button beside Craft](docs/screenshots/station.png)

![The settings panel (LibAddonMenu)](docs/screenshots/settings.png)

Part of the Trainer family with [Provisioning Trainer](https://github.com/mounirlamouri/eso-provisioning-trainer);
they share the `/train` command.

## Install
With [Grimoire](https://github.com/mounirlamouri/grimoire#installation), an open-source addon manager
for ESO that also installs the libraries it needs, or by hand from
[ESOUI](https://www.esoui.com/downloads/info5194-AlchemyTrainer.html). To run the latest code from GitHub instead, clone it with its submodule straight into your
AddOns folder, under the addon's name:
```
cd "Documents/Elder Scrolls Online/live/AddOns"
git clone --recurse-submodules https://github.com/mounirlamouri/eso-alchemy-trainer AlchemyTrainer
```
GitHub's "Download ZIP" leaves out the `core/` folder, so the addon would not load. To update:
`git pull --recurse-submodules`.

## Commands
`/alchtrain <command>`, or `/train alch <command>` (with only this Trainer installed, or at an
alchemy station, `/train <command>`). If another addon already uses `/train`, this uses `/trainer`
and says so once after login.

| Command | What it does |
|---|---|
| `plan [rank]` | the plan rank by rank, its cost, and what to check before starting (gold carried, bag space, price sources), in a window; totals in chat. A rank sets where plans and `start` stop for this session; `plan 50` resets it |
| `buy [rank]` | shopping list: what to buy and what comes from your stock |
| `start [rank]` | level up at the station, stopping at `rank` if given (also the **Start levelling** button at the bottom of the station). Leaving the station stops it |
| `info` | your inspiration bonus and where it comes from, XP per solvent and per trait learned, the traits you know, and what the game reports |
| `price` | list price overrides; `price <item>` shows the price used and its source; `price <item> <gold>` sets one, `price <item> clear` removes it, `price clear` removes them all |
| `set [name value]` | settings (no arguments lists them) |

Settings are in Settings > Addons > Alchemy Trainer when LibAddonMenu-2.0 is installed, or with
`set`: `spendPoints` (default true), `autoStart`, `ownedValue 0..1`, `batchSize`, `minFreeSlots`,
`maxUnitPrice`, `usePotions`, `usePoisons`.

## Where the XP values come from
The base XP per craft is built in (`XpDefaults.lua`), from published community tables checked
against UESP's per-rank XP totals. It depends only on the solvent, not on the reagents:
1,500 / 5,000 / 8,000 / 12,000 / 16,000, then 20,000 for every champion tier. Every value was
confirmed in game.

Your character's inspiration bonus is read from the game and every value is scaled by it: ESO Plus
+10%, the Orc racial Craftsman +10%, and the Inspiration Boost champion star +10% per 15 points (up
to 30%). An event bonus (Zeal of Zenithar) cannot be read; if your crafts give more than the tables,
`info` says so. Crafts you make (by `start` or by hand) are measured, saved for your account without
the bonus, and beat the built-in values.

## Trait discoveries
A craft whose reagents share a trait your character does not know yet teaches it, and gives a flat
150 XP per trait learned (165 with ESO Plus), whatever the solvent: measured in game. The plan
counts these for the pairs it uses, once per reagent trait and only for traits this character does
not know, so it needs a few crafts fewer. A trait is worth too little gold to buy reagents just to
learn it, so the addon never crafts a pair only for its traits.

## Dependencies
**LibPrice**, and at least one price addon for it to read: Tamriel Trade Centre, Master Merchant or
Arkadius Trade Tools. Without prices the plan cannot compare reagents. Optional: LibAddonMenu-2.0
(the settings panel), LibAlchemy (a built-in reagent trait table is used without it) and
LibDebugLogger (a log of what the addon printed).

## Limits
- PC only; messages in English (prices and plans work in any language).

## Development
The shared code is the [`core/` submodule](https://github.com/mounirlamouri/eso-trainer-core).
```
git clone --recurse-submodules https://github.com/mounirlamouri/eso-alchemy-trainer
py -3 tests/run.py                   # unit tests + simulated levelling 1 to 50 (needs lupa)
py -3 core/tools/check_api.py        # every game global exists (needs a clone of esoui/esoui)
py -3 core/tools/build.py --install  # build/AlchemyTrainer, copied into the live AddOns folder
py -3 core/tools/build.py --zip      # build/AlchemyTrainer-<version>.zip for ESOUI
```
`docs/analysis-alchemy.md` holds the API research behind it.

## Licence
GPL-3.0: see [LICENSE](LICENSE).
