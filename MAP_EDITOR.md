# Road & Wall Map Painter

The project enables the `Road & Wall Map Painter` editor plugin in `project.godot`.

## Open a map

1. Open `MapCreator.tscn` or an existing scene under `maps/`.
2. Select the `MapLayout` root in the 2D editor.
3. Enable **Map Painter** in the 2D canvas toolbar.

## Choose a shape

- **Road**: walkable route. New shapes are saved under `Roads`.
- **Wall**: blocking shape. New shapes are saved under `Walls`.
- **Rough Ground**: higher-cost movement overlay. New shapes are saved under `Terrain`.

The first authored Road changes the map to road-network navigation: only Road polygons are walkable (with rough-ground overlays applied on top). Walls are applied after roads and block any walkable area they overlap. Make sure the Road network connects Spawn to Gate.

## Drawing modes

### Lasso

1. Select **Draw: Lasso**.
2. Hold the left mouse button and trace a closed shape.
3. Release to create the filled region.

The lasso is simplified and gently smoothed where that remains a valid polygon.

### Polygon

This is the precise straight-edge drawing mode. It does not make a thick line or a ribbon.

1. Select **Draw: Polygon**.
2. Click point 1, point 2, point 3, point 4, and any additional corners.
3. Press **Enter**, right-click, click **Finish Polygon**, or click close to the first point.
4. The selected Road, Wall, or Rough Ground shape is filled exactly inside the polygon.

Polygon mode preserves the exact corner positions and does not smooth them. The preview is outline-only while drawing, so incomplete polygons are never triangulated and cannot spam triangulation errors.

## Editing

- **Escape** cancels the unfinished shape.
- **Ctrl+Z** undoes the last region through Godot's editor undo system.
- Select a created `RoadN`, `WallN`, or `RoughGroundN` node in the Scene tree to adjust its properties or delete it.
- New road/terrain polygons have no automatic outline. Walls retain their shaded wall face and offset shadow.

## Saving a campaign map

Use **Scene > Save Scene** after editing an existing map. Use **Scene > Save Scene As** to save a copy of `MapCreator.tscn` into `maps/`. Set the root `map_theme`, add the desired `DefensePosts` markers, and register the new scene path in `Progression.gd` if it should appear in the campaign.


## Terrain draw order

Roads and other terrain fills use Z index 0. Do not raise a road polygon's Z index to put it above the ground: that can make it render over the Gate, towers and units. `MapLayout` normalizes the map's sibling order to `Terrain`, `Roads`, `Walls`, `EnvironmentArt`, then defense markers. The map background is drawn by the root first; these child layers are drawn over it in that order. Gameplay objects added by `Main` render after the map.

The Map Painter also normalizes older root-level `Roads` groups when a map is selected, so road groups created by earlier painter versions are moved back into the correct layer order.


## Why roads must stay at Z 0

The painter keeps terrain regions at Z 0 and uses map sibling order for layering. The map root paints its background first; `Terrain`, `Roads`, and `Walls` are ordered before `EnvironmentArt` and `DefensePosts`. Runtime objects such as the Gate, towers, Goblins, and human soldiers are added by `Main` after the map instance and therefore render above the map. Do not raise road Z to 1 or more: that can make it draw over gameplay objects. Do not set it to -1: negative child Z can put it behind the map root's background.

When a map is selected or loaded, `MapLayout.normalize_visual_layer_order()` restores the canonical sibling order, including `Roads` groups created by older versions of the painter.
