# Alchemy levelling addon — design analysis

Produced by an independent analysis agent (saved verbatim-in-substance, lightly condensed).
Citations: `DOC:n` = line n of `C:/src/esoui/ESOUIDocumentation.txt` (API 101051); `esoui/...:n` = file in `C:/src/esoui`; `AddOns/...` = installed addons.
[verified] = shown by code/docs. [unverified] = game mechanic, with a runtime measurement.
None of the functions below is marked `*protected*`/`*private*` (that marker exists elsewhere, e.g. `PickupAbilityBySkillLine *protected*` DOC:13746).

## 1. Mechanics

### Solvents (ids agree across LazyAlchemyLearner/AlchemyLearner.lua:234-253, LibAlchemy.lua:57-74, CraftStore_Flask.lua:10)
| Tier | Potion solvent | Poison solvent | Item level |
|---|---|---|---|
| 1 | Natural Water 883 | Grease 75357 | 3 |
| 2 | Clear Water 1187 | Ichor 75358 | 10 |
| 3 | Pristine Water 4570 | Slime 75359 | 20 |
| 4 | Cleansed Water 23265 | Gall 75360 | 30 |
| 5 | Filtered Water 23266 | Terebinthine 75361 | 40 |
| 6 | Purified Water 23267 | Pitch-Bile 75362 | CP10 |
| 7 | Cloud Mist 23268 | Tarblack 75363 | CP50 |
| 8 | Star Dew 64500 | Night-Oil 75364 | CP100 |
| 9 | Lorkhan's Tears 64501 | Alkahest 75365 | CP150 |

Hard-code only ids. Required rank: `GetItemLinkRequiredCraftingSkillRank(link)` (DOC:21957) vs `GetNonCombatBonus(NON_COMBAT_BONUS_ALCHEMY_LEVEL)` (DOC:17845; itemtooltips.lua:1431). Owned stacks: `GetItemCraftingInfo(bag,slot)` → type, itemType, rankRequirement, resultLevel, requiredCP (DOC:21656; sharedalchemy.lua:203,884). Potion vs poison: ITEMTYPE_POTION_BASE / ITEMTYPE_POISON_BASE.

### Solvent Proficiency breakpoints [verified path]
1. `GetTradeskillLevelPassiveAbilityId(CRAFTING_TYPE_ALCHEMY)` (DOC:17346; smithingcreation_shared.lua:462).
2. `SKILLS_DATA_MANAGER:GetProgressionDataByAbilityId(id):GetSkillData()` (skillsdatamanager.lua:283), or `GetCraftingSkillLineData(CRAFTING_TYPE_ALCHEMY)` (skillsdatamanager.lua:310). `GetCraftingSkillLineIndices` is only a compat alias now (addoncompatibilityaliases_pc.lua:820-827).
3. For r=1..GetNumRanks(): `GetRankData(r):GetLineRankNeededToUnlock()` (playerskillsdata.lua:369,932-946). Raw: `GetSpecificSkillAbilityInfo(type,line,skill,MORPH_SLOT_BASE,rank)` → abilityId, lineRankNeeded, charLevelNeeded (DOC:16597); works for unbought ranks.
Concrete levels / rank→tier mapping [unverified] (8 ranks for 9 tiers). Provide a /dump.

### XP (inspiration)
[verified] `GetAlchemyResultInspiration(sBag,sSlot,r1Bag,r1Slot,r2Bag,r2Slot,r3Bag?,r3Slot?)` → inspiration (DOC:17390), public, unused by ZOS UI. `GetLastCraftingResultTotalInspiration()` (DOC:17313; craftingresults_base.lua:599). `EVENT_SKILL_XP_UPDATE(skillType,lineIndex,reason,rank,prevXP,curXP)` (DOC:28009); reasons PROGRESS_REASON_TRADESKILL, PROGRESS_REASON_TRADESKILL_TRAIT (DOC:878-884) — trait discovery gives separate XP (PotionMaker100015.lua:2255-2263).
[unverified] XP depends only on solvent tier (not reagent count, not potion/poison); XP per iteration; decay at high rank for low solvents; whether the inspiration call works off-station. Design: measured value > SavedVariables table > estimate (labelled "estimated").

### Traits, discovery, inert combinations
`GetAlchemyItemTraits(bag,slot)` stride-5 (DOC:17396; sharedalchemy.lua:1,44). `IsAlchemyItemTraitKnown` (DOC:17400). `GetItemLinkReagentTraitInfo(link,i)` → known, name (DOC:22029); name nil when unknown → static trait DB needed.
Effect rule: trait needs ≥2 reagents and not cancelled by its opposite (sharedalchemy.lua:281-320). With LibAlchemy data: of 703 pairs, 270 valid, 433 share nothing, none cancelled — "shares any trait" is exact for pairs.
Inert pairs: `PROSPECTIVE_ALCHEMY_RESULT_UNCRAFTABLE` (DOC:9724); ZOS still enables Craft (sharedalchemy.lua:726-730) → "yielded no results". Never craft UNCRAFTABLE.
Discovery: unknown result shows UNKNOWN; learned traits via `GetNumLastCraftingResultLearnedTraits` (DOC:17322-17326). ZOS forbids multi-craft when result not KNOWN or a reagent has no known trait (sharedalchemy.lua:155-180) → mirror with n=1.
Check before crafting: `GetAlchemyResultingItemLink` → link, prospective (DOC:17387); `GetAlchemyResultingItemIdIfKnown` (DOC:17418).

### Other passives
Chemistry (NON_COMBAT_BONUS_ALCHEMY_CREATE_EXTRA) output only. Laboratory Use = third slot, not needed. Skill-point budget = Solvent Proficiency only. `GetCostToCraftAlchemyItem(sBag,sSlot,n)` (DOC:17376), probably 0.

## 2. APIs (DOC:17376-17419, unprotected)
```
GetMaxIterationsPossibleForAlchemyItem(sB,sS,r1B,r1S,r2B,r2S,r3B?,r3S?) -> numIterations, limitReason
CraftAlchemyItem(sB,sS,r1B,r1S,r2B,r2S,r3B?,r3S?,numIterations)
GetAlchemyResultingItemInfo(...) -> name, icon, stack, sellPrice, meetsUsage, equipType, style, quality, prospectiveResult
GetAlchemyResultingItemLink(..., linkStyle) -> link, prospectiveResult
GetAlchemyResultInspiration(...)
GetAlchemyResultQuantity(sB,sS,n)
IsAwaitingCraftingProcessResponse()   -- DOC:17310
```
Pass 9 explicit values (nil third reagent), as LibLazyCrafting Alchemy.lua:111. Iteration cap: use engine max. Busy: `ZO_CraftingUtils_IsPerformingCraftProcess()` (craftingutils.lua:709-722). Station reads backpack, bank, craft bag (keyboard/craftinginventory.lua:236-238); BAG_VIRTUAL slot = itemId.

Events: EVENT_CRAFTING_STATION_INTERACT(craftSkill, sameStation, craftMode) DOC:27486; EVENT_END_CRAFTING_STATION_INTERACT(craftSkill, craftMode) DOC:27555; EVENT_CRAFT_STARTED DOC:27490; EVENT_CRAFT_COMPLETED(craftSkill) DOC:27488; EVENT_CRAFT_FAILED(tradeskillResult) DOC:27489; EVENT_NON_COMBAT_BONUS_CHANGED(type, old, new) DOC:27849; EVENT_SKILL_RANK_UPDATE DOC:28006; EVENT_SKILL_POINTS_CHANGED DOC:28005; EVENT_SKILL_RESPEC_RESULT(result) DOC:28007.
EVENT_CRAFT_COMPLETED also fires when leaving mid-craft, before end-interact (LibLazyCrafting.lua:861-874) → check `GetCraftingInteractionType() ~= 0`. Fires once per call.

Skill XP: `GetSkillLineXPInfo` → lastRankXP, nextRankXP, currentXP (cumulative) DOC:16545; `GetSkillLineRankXPExtents(type,line,rank)` → startXP, nextStartXP for ANY rank (DOC:16548; playerprogressbar.lua:277) → future thresholds readable; nil past max.

Inventory: `GetItemLinkStacks(link)` → backpack, bank, craftBag, houseBanks, ... (DOC:22068); `GetItemLinkInventoryCount(link, INVENTORY_COUNT_BAG_OPTION_BACKPACK_AND_BANK_AND_CRAFT_BAG)` (DOC:22071); `HasCraftBagAccess` (DOC:21731); `GetNumBagFreeSlots` (DOC:21522); `CheckInventorySpaceSilently` (DOC:14934); gold `GetCurrencyAmount(CURT_MONEY, CURRENCY_LOCATION_CHARACTER)` (DOC:21466).

### Auto-spending the skill point: feasible, unprotected
Raw (DOC:16708-16724): PrepareSkillPointAllocationRequest(SKILL_POINT_ALLOCATION_MODE_PURCHASE_ONLY, RESPEC_PAYMENT_TYPE_GOLD); AddPassiveChangeToAllocationRequest(skillLineId, nextRankAbilityId, false); SendSkillPointAllocationRequest().
ZOS layer: SKILLS_AND_ACTION_BAR_MANAGER defaults to PURCHASE_ONLY (skillsandactionbarmanager.lua:28); no batching in that mode (:99) → OnUpdate calls ApplyChanges next frame (:132-137,184-197). Allocator IncreaseRank/Purchase mark dirty (skillpointallocationmanager.lua:823-851).
Recommended:
```lua
local sd = SKILLS_DATA_MANAGER:GetProgressionDataByAbilityId(GetTradeskillLevelPassiveAbilityId(CRAFTING_TYPE_ALCHEMY)):GetSkillData()
if SKILLS_AND_ACTION_BAR_MANAGER:GetSkillPointAllocationMode() == SKILL_POINT_ALLOCATION_MODE_PURCHASE_ONLY
   and not SKILLS_AND_ACTION_BAR_MANAGER:HasAnyPendingChanges() then
  local a = sd:GetPointAllocator()
  if a:CanPurchase() then a:Purchase() elseif a:CanIncreaseRank() then a:IncreaseRank() end
end
-- wait for EVENT_NON_COMBAT_BONUS_CHANGED(NON_COMBAT_BONUS_ALCHEMY_LEVEL), or RESPEC_RESULT failure / timeout
```
Native confirm: `ZO_Dialogs_ShowDialog("UPGRADE_ABILITY_CONFIRM", skillData)` (keyboard/zo_skills.lua:261-283). Failures: combat, Vengeance, cooldown, activity. No installed addon does this — test on alt.

## 3. Libraries
- **LibPrice (required)**: `LibPrice.ItemLinkToPriceGold(link, ...sources)` → gold, source, field or nil (PC/LibPrice.lua:34-55). Source order mm, att, furc, ttc, crown, rolis, npc. **Pitfall**: without a filter falls back to npc vendor price → pass "mm","att","ttc" or reject source "npc". `ItemLinkToBidAskSpread` (:201-257). 5-min cache.
- **LibAlchemy (optional + embedded fallback)**: `LibAlchemy.reagents[id] = {icon, price, {t1..t4}}`, 38 reagents incl. Update-51 ids 224357-224360. Trait sets match LazyAlchemyLearner's game dump for all 38, but order differs for 8 → use set intersection only.
- **LibLazyCrafting: no** — static shared queue, no stop/spend/re-plan hook, no prospective/n=1 guard.
- CraftStore/PotionMaker: patterns only. LibAlchemyStation: optional station tab. LibCharacterKnowledge: no alchemy data.

## 4. Algorithm
Recipe = solvent + pair with shared trait (270 valid pairs × 18 solvents). cost = price(s)+price(a)+price(b); cpx = cost/xp(s,R). If XP independent of reagents, best per solvent = cheapest valid pair; then lowest cost/XP over usable solvents (potion vs poison falls out).
Segments between breakpoints: crafts = Σ ceil(remaining XP / xp). Default: always spend new point; optimiser uses new tier only if cheaper.
Owned items: price at market (opportunity cost), consume before buying; show "gold to spend" and "market value consumed"; cap maxReagentPrice; skip locked.
Re-plan after each craft, rank/proficiency change, inventory update; calibrate XP from TotalInspiration/iterations.

## 5. Automation state machine
IDLE → (station) PREFLIGHT → WAIT_CONSENT → SELECT: rank 50 → DONE; upgrade available → SPEND_POINT; else resolve slots, validate prospective (KNOWN, never UNCRAFTABLE), cap, space; n = min(maxIter, crafts to breakpoint, batch cap); n=1 if not KNOWN → CraftAlchemyItem → CRAFTING → CRAFT_COMPLETED → record XP → SELECT. CRAFT_FAILED → PAUSED. SPEND_POINT → WAIT_ALLOC. END_INTERACT → IDLE.
Controls: keybinds Start/Pause/step; point spend auto/confirm/never; batch cap, price cap, poisons, unpriced. Safety: stop on bag full, failure, price cap, leaving station; never inert; never spend outside purchase-only.

## 6. Pre-flight: rank & XP to 50; points needed vs available; breakpoints; per ingredient needed/owned/to-buy/price; gold; XP confidence; bag space; blockers.

## 7. Modules
Pure: Data/Solvents, Data/ReagentTraits, Logic/Pairs, Logic/Planner, Logic/Format. Glue: SkillInfo, SkillSpend, Inventory, Prices, Xp, Station, UI, Main.
Slash: plan, cost, buy, xp, dump, start, stop. Manifest: DependsOn LibPrice; OptionalDependsOn LibAlchemy, LibAlchemyStation, LibAddonMenu-2.0.

## 8. Risks
XP mechanics unmeasured; exact breakpoints; auto skill spend new ground; inert consumption; n=1 server enforcement; split stacks / craft bag without ESO+; LibPrice npc fallback & thin markets; LibAlchemy shape; result stacks filling the bag; conflicts with other auto-crafters; new items in future updates.
