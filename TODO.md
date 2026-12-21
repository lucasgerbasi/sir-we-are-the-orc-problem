# Roadmap / To-do

Status as of the current working tree. Checked items are implemented in the repo (some differ from the original plan, noted inline).

## 🟡 Milestone 2: Swarm 2.0 + Modular Units — COMPLETE

### Slice 2.1: Stabilization and cleanup
- [x] Fix spatial-hash invalidation in `Swarm._remove_at()`
- [x] Audit all unit removal and death pathways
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

### Slice 2.5: Warband composition
- [x] Specialist roster caps
- [x] Reusable - / + selectors
- [x] Display unlocked specialists
- [x] Show remaining regular Goblins
- [x] Enforce shared Reserve point budget
- [x] Persist roster composition (save v13)
- [x] Migrate older save data

### Slice 2.6: Milestone validation
- [x] Run smoke raid
- [x] Capture updated screenshots
- [x] Validate large swarms with specialists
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
- [x] Per-system simulation timing instrumentation on Swarm/Defenses/HumanArmy/GoblinCorpses

## User-requested maintenance and compatibility (current working tree)
- [x] Remove stale editor/import cache, temporary scene backups, one-off profiling files/logs, obsolete prototype scripts, unused art/font assets, and completed scratch-fix notes. Keep campaign maps, map-painter tooling, and roadmap documentation.
- [x] Add automatic CPU MultiMesh swarm fallback when no `RenderingDevice` is available, plus Inspector options to force Auto, GPU Compute, or CPU MultiMesh. CPU fallback supports up to 4,000 Goblins; GPU compute supports up to 30,000.
- [x] Regular Goblins ignore human field troops and barracks Knights in both swarm backends; only Tank Orcs and Goblin Archers engage them. Regular Goblins also ignore Warden towers and do not deal Warden contact damage; Tank Orcs retain melee engagement, while Archer/Sapper dedicated attacks remain available. Knight blockers no longer attract regular Goblins.
- [x] Keep the CPU fallback wired to the same raid/defense flow, including the post-gate victory-rush completion signal.

## 🔵 Milestone 3: Kingdom as a Player — IN PROGRESS

### Kingdom design contract
- The Kingdom adapts its response, not the map: it may dispatch troops, cast abilities, and upgrade existing defenses, but it does not relocate towers, move barricades, or construct new defenses during a raid.
- Maps are authored and learnable before deployment. Tower posts, terrain, and pre-deployed barricades stay in their authored positions throughout a raid.
- Destruction is the deliberate exception: Sappers can demolish authored barricades to open alternate routes. This changes route availability through a readable player-caused action, not an omniscient Kingdom counter-build.
- Tower kills build tower-specific experience/upgrade eligibility. Royal Favor pays for an upgrade; reaching a kill threshold does not automatically grant a free upgrade. The Kingdom AI chooses among eligible existing towers using bounded, readable priorities (recent performance, lane pressure, and defensive role).
- Kingdom spells should create readable opportunities for counterplay, not require constant full-map surveillance. Players should be able to accept some damage rather than being forced to interrupt every cast.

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

### Slice 3.4: Telegraph and interrupt framework — COMPLETE
- [x] Create reusable, renderer-independent `TelegraphManager.gd` with stable source keys and telegraph IDs
- [x] Implement windup countdowns and completion signals
- [x] Implement world-space warning rings, progress arcs, and countdown labels
- [x] Implement source-scoped interruption and manual cancellation APIs, including stable source-key lookup and nearest living tower caster selection
- [x] Connect source stun and source destruction to telegraph cancellation in both CPU and GPU defense scripts
- [x] Add cancellation feedback at the affected target and in the Royal Favor status label
- [x] Keep Rally/retargeting separate from interruption: moving Goblins does not cancel the source cast
- [x] Wire telegraph manager raid lifecycle and preserve it across both swarm backends
- [ ] Manually validate the shared telegraph/interrupt framework during Slice 3.5 live gameplay

### Slice 3.5: Kingdom abilities
Implementation contract from Slice 3.4: `nearest_tower_source(target_world)` returns the nearest living, unstunned Archer Tower and its stable `source_key`; pass that key to `Telegraphs.begin_telegraph(...)`. Resolve the spell from `telegraph_completed`; source stun/destruction already emits `telegraph_cancelled` and shows cancellation feedback. Rally only changes Goblin positions and never cancels a cast.
- [x] Implement Kingdom AI decision-making and automatic Arrow Rain casts
- [x] Select the densest local Goblin cluster instead of targeting the entire horde centroid
- [x] Predict the cluster's position at windup completion plus arrow fall delay using swarm velocities in both CPU and GPU backends
- [x] Use the nearest living, unstunned Archer Tower as the caster
- [x] Spend 30 Royal Favor when a cast begins and apply a 16-second cooldown
- [x] Reserve Favor for a valid upcoming Arrow Rain instead of spending it on a troop dispatch first
- [x] Add the warning ring/countdown, identify the exact casting tower with a visible tether/marker, and show the falling-arrow impact effect
- [x] Resolve 3 area damage inside a 96px radius and credit Kingdom kills
- [ ] Manually validate live casts, predicted targeting, Favor spending, and Rock Lobber interruption on both backends
- [ ] Revisit Arrow Rain's attention burden: add a clear off-screen/global cue and tune severity so reacting is optional tactical counterplay, not mandatory full-map surveillance
- [ ] Implement Flame Trap
- [ ] Add limited trap charges
- [ ] Add Flame Trap warning
- [ ] Implement Flame Trap damage and friendly fire

### Slice 3.6: Pre-deployed barricades and tower upgrades
- [ ] Add map-authored, pre-deployed barricade markers/data; barricades do not move or get constructed during a raid
- [ ] Give barricades health, damage feedback, and destruction
- [ ] Make Sappers prioritize barricades when destroying one opens a meaningful alternate route
- [ ] Reuse the Sapper approach/fuse/explosion flow to demolish a barricade from a safe approach point
- [ ] On destruction, remove the blocker and rebuild navigation/flow-field data so the alternate route opens in both CPU and GPU swarm modes
- [ ] Track kills and tower-specific experience/upgrade eligibility independently for each existing tower
- [ ] Define tower kill thresholds that unlock tower-specific upgrades (eligibility only; quotas do not auto-upgrade the tower)
- [ ] Have the Kingdom spend Royal Favor to purchase an upgrade for an eligible tower
- [ ] Have Kingdom AI choose among eligible towers using bounded priorities such as recent kills, lane pressure, and tower role
- [ ] Add readable tower upgrade windups/feedback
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
- [ ] Manually validate different defensive personalities

### Slice 3.8: Milestone validation
- [ ] Manually validate both armies at multiple population sizes
- [ ] Manually validate friendly fire
- [ ] Manually validate interrupted abilities
- [ ] Manually validate dynamic navigation
- [ ] Manually validate Royal Favor spending
- [ ] Manually validate all Kingdom doctrines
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

## Future Tower Concepts (unassigned backlog)
These are ideas to consider after the Kingdom core loop and existing tower upgrade system are proven. They are not commitments for the current slice.
- [ ] **Flame Tower:** area denial and/or lingering burn zones; define clear counterplay and friendly-fire rules before implementation.
- [ ] **Freeze Tower:** slows or briefly freezes groups; avoid long, frustrating crowd-control locks.
- [ ] **Lightning Tower:** chains damage between nearby Goblins; a natural anti-clump option with readable chain targeting.
