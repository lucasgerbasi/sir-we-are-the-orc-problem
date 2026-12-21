# Specialist and Warband fixes

Apply these files over the project root. This patch intentionally does not include `maps/` or replace user-owned map scenes/assets such as `men-at-arms.png`.

## Changes
- HumanArmy uses the same exact MultiMesh facing basis as Swarm Goblins.
- F6 Infinite Resources now affects Scrap, Trophies, and Reserve without mutating or restoring specialist Warband caps. It freezes the pre-cheat selected raid budget so the army does not silently grow, while keeping the budget slider editable.
- Save version 13 repairs unlocked specialists with legacy zero caps; current preferred caps persist across campaign scene reloads.
- Warband selector counters show preferred cap / maximum, while each row separately shows how many units are deployable within the current Reserve budget.
- Sappers only start the fuse once they reach the approach point; the approach point is closer to its target while preserving collision clearance.
- Goblin Archer range reduced from 760 to 480.
- Corpses use a distinct prone Goblin sprite in the existing capped MultiMesh system. No per-corpse physics bodies were added.
- Regression coverage updated for facing, range, fuse distance, F6/F7 and cross-map composition persistence.

## Recommended test
1. Open Warband with F6 and F7 enabled. Change specialist caps, switch maps, and verify the caps persist and plus/minus remain usable.
2. Watch Men-at-Arms walk north/east/south/west and compare their facing with Goblins.
3. Verify Sappers reach the tower approach point before the fuse starts.
4. Verify Goblin Archers no longer shoot from across nearly the whole map.
5. Kill a large group and inspect the new prone corpse silhouettes; watch frame time with the 320-corpse cap.
