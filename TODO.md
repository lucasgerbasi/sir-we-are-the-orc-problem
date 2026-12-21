# Roadmap / To-do

Status as of the current working tree. Checked items are implemented in the repo (some differ from the original plan, noted inline).

## 🟡 Milestone 2: Swarm 2.0 + Modular Units — COMPLETE

### Slice 2.1: Stabilization and cleanup
- [x] Remove obsolete Runner/Shield tests from `tests/run_tests.gd`
- [x] Clean up `tests/smoke_raid.gd`
- [x] Fix stale progression IDs in `tests/screenshot.gd`
- [x] Fix spatial-hash invalidation in `Swarm._remove_at()`
- [x] Audit all unit removal and death pathways
- [x] Add regression tests for Banner, stun, and Warboss-near-goblins
- [x] Clean Git checkpoints

### Slice 2.2: Modular unit registry
- [x] Create `Units.gd`
- [x] Define unit IDs and reusable unit definitions
- [x] Add base stats: HP, damage, speed, radius, aggro weight
- [x] Add unit traits and behavior flags
- [x] Add unit type IDs to the swarm
- [x] Convert goblin health and damage arrays to floating point
- [x] Make spawning consume unit definitions
- [x] Keep runtime stats cached in packed arrays

### Slice 2.3: Tank Orc specialist
- [x] Tank Orc Trophy unlock
- [x] Deployment support
- [x] Increased HP and armor trait (blocks one-shot defenses)
- [x] Aggro weighting (Archers, Wardens, Knight pursuit/melee)
- [x] Visual identity (`tank_orc.png` via dedicated MultiMesh)
- [x] Death and damage feedback
- [x] Targeting regression tests

### Slice 2.4: Sapper specialist
- [x] Sapper Trophy unlock
- [x] Banner immunity
- [x] Defender/tower approach-point target selection with reachability checks
- [x] Dedicated trailing movement behavior
- [x] Fuse state machine (starts only at approach point)
- [x] Warning ring and countdown
- [x] Explosion damage and friendly fire
- [x] Explosion on death
- [x] Manual detonation (`D`) through iterative queue
- [x] Prevent duplicate explosions / recursive death issues
- [x] Sapper regression tests

### Slice 2.5: Warband composition
- [x] Specialist roster caps
- [x] Reusable - / + selectors
- [x] Display unlocked specialists
- [x] Show remaining regular Goblins
- [x] Enforce shared Reserve point budget
- [x] Persist roster composition (save v13)
- [x] Migrate older save data
- [x] Save/load and deployment tests

### Slice 2.6: Milestone validation
- [x] Run unit tests (see "Test health" below for stale expectations added since)
- [x] Run smoke raid
- [x] Capture updated screenshots
- [x] Test large swarms with specialists
- [x] Profile simulation performance
- [x] Balance specialist costs and stats
- [x] Commit Milestone 2

### Extra work completed beyond the original list
- [x] Goblin Archer ranged siege specialist (`goblin_archer.png`, dedicated MultiMesh, line-of-sight tower targeting)
- [x] Goblin corpse pile system (`GoblinCorpses.gd`, capped 320-instance MultiMesh, analytic motion + spatial hash, prone sprite)
- [x] Corpse visuals darkened and quad sized from the sprite's aspect ratio (no stretching)
- [x] Map editor / terrain lasso workflow (`MapCreator.tscn`, `addons/terrain_lasso`, map tooling docs)
- [x] Reworked authored maze layouts for Outpost, Briar Pass, Citadel
- [x] Flow-field / terrain geometry clearance improvements
- [x] Men-at-Arms sprite support and human facing fixes
- [x] Debug hotkeys F6 (infinite resources) and F7 (unlock all)
- [x] War Camp hub, Arsenal tree, HUD polish

### User-requested fixes and polish (current working tree)
- [x] Draw order: defenses and Kingdom humans render above the Goblin horde; Tank Orc/Goblin Archer batches stay above regular Goblins but below defenders; combat FX layered above both (`Defenses/FX` effective z 2, `Swarm/FX` z 3)
- [x] Goblin Archers can target and shoot wardens as well as archer towers (`Defenses.nearest_archer_target`, arrow impact handles towers/wardens)
- [x] Warband specialist counts editable via HSliders alongside `-`/`+` buttons (Tank Orc, Sapper, Goblin Archer)
- [x] Men-at-Arms sprite quad derives width from texture aspect with 28px height and `visual_scale` 1.05 (knight-like size)
- [x] Performance pass: flat blocker caches in `NavigationField`, single `safe_fast` check per Goblin step, half-neighbourhood crowd solver, human-proximity cell precompute, persistent corpse spatial hash with half-neighbourhood pair checks and cached transform; measured at ~800 alive Goblins / 1000 spawned: Swarm ~11.5ms (was ~23.8ms), solve_crowd ~5.0ms (was ~9.4ms), corpses ~1.6ms (was ~3.6ms), human ~0.19ms, defenses ~0.24ms
- [x] Pause (`P` / `Esc`) with pause overlay, Resume, and Cancel Raid returning to READY with no rewards/save/result panel; HUD stays interactive via `Interface` `PROCESS_MODE_ALWAYS`, `AbilityBar` is pausable
- [x] FPS and per-system simulation timings added to `tests/smoke_raid.gd` output; sim instrumentation on Swarm/Defenses/HumanArmy/GoblinCorpses
- [x] Regression tests added for draw order, Men-at-Arms size, Warband sliders, archer-vs-warden targeting, and pause/cancel raid

## 🔵 Milestone 3: Kingdom as a Player — IN PROGRESS

### Slice 3.1: Royal Favor economy — COMPLETE
- [x] Create `KingdomDirector.gd`
- [x] Implement Royal Favor resource
- [x] Add passive resource generation — intentionally changed to kill-only Favor (no passive income by design)
- [x] Add resource spending and affordability checks
- [x] Add action cooldowns (`ACTION_RULES`)
- [x] Add visible resource UI (HUD Favor meter + dispatch announcements)
- [x] Add raid-end resource statistics

### Slice 3.2: Human army foundation — COMPLETE
- [x] Create `HumanArmy.gd`
- [x] Define human unit registry (`HumanUnits.gd`)
- [x] Add Men-at-Arms
- [x] Add Militia/Levies
- [x] Implement reverse-direction flow field (with clearance radius)
- [x] Implement human movement
- [x] Implement human health and death
- [x] Implement faction identification
- [x] Implement goblin/human target queries
- [x] Implement combat between both armies
- [x] Add shared battlefield collision handling
- [x] Add human army rendering (single MultiMesh)

### Slice 3.3: Kingdom army deployment AI — COMPLETE
- [x] Add troop purchase costs
- [x] Add dispatch cooldowns
- [x] Add spawn locations
- [x] Implement army composition selection
- [x] Implement deployment priorities
- [x] Add minimum and maximum troop limits (36 active soft cap)
- [x] Add tactical dispatch conditions
- [x] Add Kingdom army UI feedback

### Slice 3.4: Telegraph and interrupt framework — NEXT
- [ ] Create reusable telegraph structure
- [ ] Implement countdowns
- [ ] Implement visual warning indicators
- [ ] Implement source interruption
- [ ] Connect stun to telegraph cancellation
- [ ] Add cancellation feedback
- [ ] Add regression tests

### Slice 3.5: Kingdom abilities
- [ ] Implement Arrow Rain
- [ ] Add targeting ring and countdown
- [ ] Implement Arrow Rain friendly fire
- [ ] Implement Flame Trap
- [ ] Add limited trap charges
- [ ] Add Flame Trap warning
- [ ] Implement damage and friendly fire
- [ ] Add Kingdom Favor costs (rules stubbed in `KingdomDirector.ACTION_RULES`)

### Slice 3.6: Barricades and tower upgrades
- [ ] Implement dynamic barricade placement
- [ ] Update flow-field navigation around blockers
- [ ] Add barricade construction telegraph
- [ ] Add barricade health and destruction
- [ ] Add tower upgrade windups
- [ ] Add Archer Volley upgrade
- [ ] Add Warden Cleave upgrade
- [ ] Add Knight Reinforcement upgrade
- [ ] Implement tower repair
- [ ] Add upgrade UI

### Slice 3.7: Scouting and Doctrine
- [ ] Add Kingdom doctrine definitions
- [ ] Add prepared trap information
- [ ] Add tower tier intelligence
- [ ] Add army composition intelligence
- [ ] Display scouting information on Campaign cards
- [ ] Implement doctrine-specific Kingdom behavior
- [ ] Test different defensive personalities

### Slice 3.8: Milestone validation
- [ ] Test both armies at multiple population sizes
- [ ] Test friendly fire
- [ ] Test interrupted abilities
- [ ] Test dynamic navigation
- [ ] Test Royal Favor spending
- [ ] Test all Kingdom doctrines
- [ ] Profile combined simulation performance
- [ ] Commit Milestone 3

## 🟣 Milestone 4: Arsenal, Tactics and Progression
- [ ] 4.1 Rock Lobber expansion (Firepot, Boulder, Goblin Barrel ammo, upgrade costs, Arsenal UI)
- [ ] 4.2 Tactical aim slow-motion (hold-to-slow, Banner, Rock Lobber, Sapper detonation)
- [ ] 4.3 Trophy and Scrap progression (richer unlocks, tower/gate milestones, new branches, rebalance)
- [ ] 4.4 Battle reports (casualties by type, towers, defenders, ability usage, gate damage, report UI)
- [ ] 4.5 Milestone validation

## 🔴 Milestone 5: Scale, Polish and Campaign Depth
- [ ] 5.1 Swarm scale pass (8k/10k stress maps, chunked flow fields, LOD, spatial hash optimization)
- [ ] 5.2 AI and balancing
- [ ] 5.3 Presentation and polish (animations, FX, audio, UI transitions)
- [ ] 5.4 Campaign expansion (doctrines, maps, modifiers, challenges, bosses, endgame, completion)
- [ ] 5.5 Release readiness

## Test health (current working tree)
- `tests/run_tests.gd` had 6 type-inference parse errors on Godot 4.7.1; those were fixed by giving explicit types.
- The suite reports 23 pre-existing failures caused by stale test expectations versus newer map authoring, UI/loadout changes, and the current `Swarm.ARCHER_RANGE = 300.0` tuning. The new regression tests for draw order, Men-at-Arms size, Warband sliders, archer-vs-warden targeting, and pause/cancel all pass; stale Warband cap label expectations were updated to the current 20/30/16 caps.
- First cleanup task before Milestone 3.4: bring `tests/run_tests.gd` back to green (update map authoring assertions, UI selector lookups, Archer range expectation, typed `blocker_items` assignment, Men-at-Arms facing check, and Warboss/warden aim setups).
