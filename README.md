# Alchemy Trainer

An Elder Scrolls Online (PC) addon that levels Alchemy to 50 as cheaply as possible.

- **Plans the cheapest route:** for each stretch between Solvent Proficiency breakpoints, the
  cheapest solvent and reagent pair (potion or poison), priced through LibPrice (Tamriel Trade Centre
  first, then Arkadius Trade Tools, then Master Merchant).
- **Shows the plan and its cost anywhere,** with a shopping list, before you go to a station.
- **Crafts at the station** in batches sized to the next breakpoint, and spends each skill point
  when the plan first needs it. A rank that unlocks nothing cheaper per XP is not bought: Solvent
  Proficiency 6 and 7 give no more XP than Purified Water.
- **Uses your own stock first.** Owned reagents are valued at market price by default, so rare ones
  are not burned; `set ownedValue 0` treats them as free.

Part of the Trainer family with [Provisioning Trainer](https://github.com/mounirlamouri/eso-provisioning-trainer);
they share the `/train` command.

## Install
Not on ESOUI yet. From GitHub, clone it with its submodule straight into your AddOns folder, under
the addon's name:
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
| `start [rank]` | level up at the station, stopping at `rank` if given (also a keybind: Controls → Alchemy Trainer). Leaving the station stops it |
| `info` | your inspiration bonus and where it comes from, XP per solvent, which trait discoveries pay and why, and what the game reports |
| `price` | list price overrides; `price <item>` shows the price used and its source; `price <item> <gold>` sets one, `price <item> clear` removes it, `price clear` removes them all |
| `set [name value]` | settings (no arguments lists them) |

Settings: `spendPoints` (default true), `autoStart`, `ownedValue 0..1`, `batchSize`, `minFreeSlots`,
`maxUnitPrice`, `usePotions`, `usePoisons`, `discover`.

## Where the XP values come from
The base XP per craft is built in (`XpDefaults.lua`), from published community tables checked
against UESP's per-rank XP totals. It depends only on the solvent, not on the reagents:
1,500 / 5,000 / 8,000 / 12,000 / 16,000, then 20,000 for every champion tier.

Your character's inspiration bonus is read from the game and every value is scaled by it: ESO Plus
+10%, the Orc racial Craftsman +10%, and the Inspiration Boost champion star +10% per 15 points (up
to 30%). An event bonus (Zeal of Zenithar) cannot be read; if your crafts give more than the tables,
`info` says so. Crafts you make (by `start` or by hand) are measured, saved for your account without
the bonus, and beat the built-in values.

## Trait discoveries
A craft that teaches a reagent trait gives extra XP: about 10% of the solvent's XP per trait learned
(no source publishes it; that figure fits the checkpoints of a published discovery walkthrough, and
the addon measures it on your first discovery). A discovery replaces one ordinary craft, so it costs
only the difference in reagents, and its extra XP saves crafts at the end of the levelling. The plan
does one only when that saving is larger than the extra reagents. With typical prices a trait is
worth about a tenth of an ordinary craft's cost, so only a few cheap pairs pay; `info` lists them.
`set discover false` turns this off.

## Dependencies
**LibPrice**, and at least one price addon for it to read: Tamriel Trade Centre, Master Merchant or
Arkadius Trade Tools. Without prices the plan cannot compare reagents. LibAlchemy is optional: a
built-in reagent trait table is used without it.

## Limits
- PC only; messages in English (prices and plans work in any language).
- Settings are chat commands (`/alchtrain set`); there is no settings panel.
- Trait discovery has not been tested in game yet; `set discover false` turns it off.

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
