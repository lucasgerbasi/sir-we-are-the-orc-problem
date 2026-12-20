# Map Painter draw-order fix

## Cause

The previous `TerrainRegion._update_region()` forcibly set Road polygons to Z 1, Rough Ground to Z 2, and Walls to Z 3. This promoted terrain polygons above normal map and gameplay items. Changing the Inspector value did not stick because the `@tool` script restored the kind-specific Z index when the region refreshed. Z -1 appeared to hide the road because it rendered behind the map root's own opaque background.

Newly created `Roads` groups could also be appended after `EnvironmentArt`, `DefensePosts`, Spawn and Gate markers, so even equal-Z terrain could cover those map objects.

## Fix

- All `TerrainRegion` polygons are fixed to Z 0.
- The map root draws its background first.
- `MapLayout.normalize_visual_layer_order()` orders children as `Terrain`, `Roads`, `Walls`, `EnvironmentArt`, `DefensePosts`, Spawn/Gate/Block markers, and FlowDebug.
- Normalization runs from `MapLayout._ready()` and when the Map Painter selects or creates a map layer.
- The Map Painter creates any missing group, then normalizes the draw stack.
- Runtime objects added by `Main` after the map instance remain above the map's terrain.

The `Roads` group and `MapLayout.regions()` navigation format are unchanged. Existing painted roads are preserved.
