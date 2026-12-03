# Agent notes

## Interactive map

Before changing anything related to `/map/`, read [`MAP_UPDATE.md`](./MAP_UPDATE.md).

Quick rules:

- Source of truth: Roblox Studio place **Minimap Playground**
  (`placeId: 124691491346778`), folders `Workspace.MapRender` and
  `Workspace.Waypoints`.
- Export with `scripts/export-minimap.luau` in two MCP calls (`CHUNK="base"`,
  then `CHUNK="other"`). Combine the part arrays and POIs into a raw
  `src/data/minimap.json`, then run `npm run map`.
- Include every `MapRender` layer: `ParkArea` (below urban), `Urban Area`,
  `WaterRender`, `BoatRoute`, `MapPier`, `MapBuilding`, `EnterableBuilding`,
  `Road`, `MainRoad`, `Highway`.
- Cylinders are circular (`min(Size.Y, Size.Z)` diameter). Wedges and unions
  use raycast-sampled footprints, not bounding boxes.
- Never generate names for Waypoints with an empty `DisplayName`.
- Do not hand-edit generated `public/minimap.svg` or the augmented
  `src/data/minimap.json`.
- Update the count on both `src/content/docs/map.mdx` and
  `src/content/docs/ms/map.mdx` when the POI total changes.
- The runtime map lives in `ReplicatedStorage.MapSystem` and uses uploaded
  image tiles. Follow the Putrajaya Map Tiles workflow after regenerating the
  wiki map. Keep `MapConfig` bounds matching the tile renderer.
- Verify PICC is circular, the Putra Mosque water wedge is triangular, labels
  have a white outline, and unnamed stops have no text.
