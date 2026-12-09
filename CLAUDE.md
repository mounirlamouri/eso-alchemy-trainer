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

## Rules
- `Namespace.lua` sets `TrainerCore_Target`; `Main.lua` clears it. Manifest order matters; the test
  harness and the build read the manifest, so there is no second file list.
- `Data.lua` and `Logic/*` stay free of game calls in the functions the unit tests use.
- `tests/sim_alchemy_setup.lua` fakes the alchemy calls on top of `core/testing/fake_eso.lua`.

## Facts relied on (citations in docs/analysis-alchemy.md)
- XP per craft depends on the solvent only: 1,500 / 5,000 / 8,000 / 12,000 / 16,000 / 20,000 (all
  CP tiers), from Sunshine Daydream's guide, cross-checked with eso-hub's counts and UESP's per-rank
  totals. Measured in game for Gall, Terebinthine, Tarblack (2026-12-01).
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
Published on ESOUI 2026-12-09 as 0.1.0 (TradeSkill Mods, id 5194, pending moderator approval at
upload): https://www.esoui.com/downloads/info5194-AlchemyTrainer.html. The page text is
`docs/esoui-description.txt`; updates go through the "Update Addon/File" form with a new zip from
`py -3 core/tools/build.py --zip` (bump `## Version` and `## AddOnVersion` first).
