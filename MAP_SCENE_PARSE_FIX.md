# Map Scene Parse Repair

This update addresses shared script issues that prevented the campaign map scenes and editor map painter from loading cleanly.

Changes:
- MapLayout.map_theme is now an integer-backed exported enum.
- MapArt.theme is now an integer-backed exported enum.
- TerrainRegion.kind and DefenseMarker.kind are integer-backed exported enums. Their enum constants and serialized numeric values are unchanged.
- TerrainRegion's parent/layout lookup now uses explicit Node types instead of inferring a nullable ternary expression.
- The Map Painter stores its selected layout as Node2D and identifies the MapLayout script by script resource, avoiding a script-resource type annotation in the editor plugin.
- Removed a malformed duplicate config_version key from project.godot.

All campaign map .tscn files were checked for missing external resource paths, duplicate external resource IDs, invalid parent ordering, and mismatched script UIDs. Those checks passed.

Godot itself is not installed in the build environment, so this is a static repair and has not been runtime-compiled here.
