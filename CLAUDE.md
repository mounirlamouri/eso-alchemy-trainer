# Alchemy Trainer — working notes

ESO addon at the repo root; the shared code is the `core/` submodule (eso-trainer-core: read its
CLAUDE.md for the core rules and facts). Split on 2026-12-07 from the former monorepo
C:/src/eso-frugal (kept locally, not pushed); first named FrugalAlchemy.

## Commands
```bash
git submodule update --init          # the core
py -3 tests/run.py                   # unit tests + simulations (levelling 1->50) via core/testing/harness.py
py -3 core/tools/check_api.py        # globals vs C:/src/esoui
py -3 core/tools/build.py --install  # build/AlchemyTrainer -> live AddOns (--zip for a release)
py -3 core/tools/import_xp.py        # compare saved XP samples with XpDefaults.lua
```
A core change: commit it in eso-trainer-core, then `git -C core pull` here and commit the new
submodule pointer (and in the other addon repos).

## Commands (players)
`/alchtrain` or the shared `/train` (`/train alch ...`): plan [rank], buy [rank], start [rank], info,
price, set. Settings: spendPoints, autoStart, ownedValue, batchSize, minFreeSlots, maxUnitPrice,
usePotions, usePoisons. At the station, a Start/Stop levelling button on the game's keybind strip
(core `Runner.lua`, UI_SHORTCUT_TERTIARY); the separate keybind was removed for it.

## Rules
- `Namespace.lua` sets `TrainerCore_Target`; `Main.lua` clears it. Manifest order matters; the test
  harness and the build read the manifest, so there is no second file list.
- `Data.lua` and `Logic/*` stay free of game calls in the functions the unit tests use.
- `tests/sim_alchemy_setup.lua` fakes the alchemy calls on top of `core/testing/fake_eso.lua`.

## Facts relied on (citations in docs/analysis-alchemy.md)
- XP per craft depends on the solvent only: 1,500 / 5,000 / 8,000 / 12,000 / 16,000 / 20,000 (all
  CP tiers), from Sunshine Daydream's guide, cross-checked with eso-hub's counts and UESP's per-rank
  totals. All confirmed in game (user, 2026-12-10); first measured for Gall, Terebinthine, Tarblack
  (2026-12-01).
- Solvent Proficiency rank = crafting cap (`GetNonCombatBonus(NON_COMBAT_BONUS_ALCHEMY_LEVEL)`); solvent
  tier -> required rank via `GetItemLinkRequiredCraftingSkillRank`: 1,1,2,3,4,(5),6,7,8.
- `GetAlchemyResultInspiration` (the predictor) includes a once-only discovery bonus: record it only
  when `GetAlchemyResultingItemLink` reports `PROSPECTIVE_ALCHEMY_RESULT_KNOWN`. Opening a station
  records predictions for every carried solvent. Whether it includes bonuses is unverified
  (predictions are stored divided by the detected bonus).
- `Data.REAGENTS` is in the game's trait order (`GetItemLinkReagentTraitInfo(link, i)`), taken from
  LazyAlchemyLearner's game dump; LibAlchemy's order differs for 7 reagents, so LibAlchemy is used for
  trait sets only. `/alchtrain info` checks the order on an English client.
- Trait discovery XP is a flat 150 base per trait learned (`Candidates.DISCOVERY_XP`), whatever the
  solvent: measured by the user 2026-12-08 on a new ESO+ character (Ichor: 2 traits +330, 4 traits
  +660; Grease: 2 traits +330). The 10%-of-solvent model fitted to Sunshine Daydream's walkthrough was
  wrong and the discovery planner built on it was removed. Now each planned pair carries planner
  `bonuses`, one per (reagent, trait) it would teach this character (`Candidates.Learns` over the
  known traits), earned once. Measured again from any craft that teaches traits: trait progress
  (`EVENT_SKILL_XP_UPDATE`, PROGRESS_REASON_TRADESKILL_TRAIT) or inspiration above the ordinary value.

## Status
Verified in game (2026-12-01): levelling 20 -> 50, built-in XP, bonus detection, target rank,
automatic and deferred skill points, rank 50 in plans, TTC-first prices, the plan window.
Verified on a new character (2026-12-08): trait order read right (0 of 152 known), ESO+ detected,
plan from rank 1, discovery XP (flat 150 base per trait).
Verified 2026-12-10: Orc and Inspiration Boost bonuses, the settings panel, an unattended run 4 -> 20
(skill point bought at 10, crafts as planned, XP as built in), spendPoints off (stops at the
breakpoint), leaving mid-batch (stops with a message), the station button (shown beside Craft, no
key clash, greyed out at rank 50).
Optional dependencies, on purpose: LibAlchemy (only for reagents newer than `Data.lua`; the user
chose to keep it) and LibDebugLogger (logging).
Published on ESOUI 2026-12-09 as 0.1.0 (TradeSkill Mods, id 5194, pending moderator approval at
upload): https://www.esoui.com/downloads/info5194-AlchemyTrainer.html. The page text is
`docs/esoui-description.txt`; updates go through the "Update Addon/File" form with a new zip from
`py -3 core/tools/build.py --zip` (bump `## Version` and `## AddOnVersion` first).
0.1.0 was approved by 2026-12-10. 1.0.0 uploaded 2026-12-10 (station button, settings panel, first
price source, 500g cap; change log in `docs/esoui-changelog-1.0.0.txt`), waiting for a moderator.

## After 1.0 (decided 2026-12-10)
A read-only status box at the station, beside the game's window (F stays the only control): during a
run the rank and target with a bar, the current recipe, crafts left in the stretch, the next point
and solvent change, cost so far, one warning line (a reagent running out, bag space); idle, the
plan's summary. Hidden away from the station and at the top rank. Open: draggable with a saved
position, a setting to turn it off. Mocked in chat, not built.

## Releasing an update on ESOUI
1. Bump `## Version` and `## AddOnVersion` in `AlchemyTrainer.txt`; check `## APIVersion`.
2. `py -3 tests/run.py`, `py -3 core/tools/check_api.py`, `py -3 core/tools/build.py --zip`.
3. ESOUI "Upload & Update" > "Update Addon/File": the zip, version, change log; the page text lives
   in `docs/esoui-description.txt`. The terms checkbox ("I have read, understand, and agree") must be
   really clicked, on the update form too: unticked or set by script, the form refuses with an alert
   that blocks the browser tools; ask the user to tick it. Uploads wait for a moderator.
4. Screenshots (`docs/screenshots/`, also shown in the README; ESOUI takes .png/.jpg/.gif, up to 10):
   the edit form's "Manage Images" opens `imagemgr.php` in a popup outside the browser tool's tabs;
   open it in the tab instead by replacing `window.open` with a navigation before calling
   `imageuploader()`. Uploaded 2026-12-10: plan, station, settings.
