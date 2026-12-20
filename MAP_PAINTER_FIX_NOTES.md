# Map Painter Polygon Fix

Apply this patch over the current project root.

Changes:
- Replaced the broken constant-width "Straight Line" ribbon mode with point-by-point "Polygon" mode.
- Click vertices in order, then press Enter, right-click, click Finish Polygon, or click near the first point to close.
- Polygon mode fills the exact selected Road, Wall, or Rough Ground shape and preserves exact corners.
- Removed fill triangulation from the live drawing preview; it now draws only outlines while the shape is incomplete.
- Added duplicate-point, degenerate-area, and self-intersection checks before shapes are assigned to Polygon2D.
- `TerrainRegion.gd` validates smoothed lasso contours and falls back to the original valid contour if smoothing would create an invalid shape.
- Removed automatically generated road outlines. Existing generated `RoadEdge` children are hidden as well, including if an existing region changes type.
- Updated editor instructions and agent notes.

No campaign map scenes or artwork are included in this patch, so the user's authored maps and custom sprites are preserved.

Godot runtime parsing was not available in the build environment. Please reopen the project in Godot after applying the patch and run the quick editor checks described in the chat.
