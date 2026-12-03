# Updating the interactive map

This is the canonical guide for refreshing the wiki's interactive map from the
Roblox Studio place. Read this before changing `minimap.json`, `minimap.svg`,
`Minimap.astro`, or the map page copy.

## Source of truth

- Studio place: **Minimap Playground** (`placeId: 124691491346778`)
- Base map: `Workspace.MapRender`
- Places / pins: `Workspace.Waypoints`

The map is a top-down extraction of `MapRender` plus the marker parts in
`Waypoints`. Do not hand-draw replacement geometry unless the part is genuinely
missing from `MapRender`.

## TL;DR workflow

1. Run `scripts/export-minimap.luau` twice through the Roblox Studio MCP
   `execute_luau` tool: `CHUNK = "base"`, then `CHUNK = "other"`.
2. Combine the two `parts` arrays and the `other` run's `pois` into a **raw**
   `src/data/minimap.json`.
3. Run `npm run map`. This adds labels/categories/ids/bounds and regenerates
   `public/minimap.svg`.
4. Update the hard-coded place count in both map pages if the POI count changed.
5. Build/deploy and verify the map, especially PICC and the water wedges.

## 1. Export from Studio

Use the **Minimap Playground** Studio instance. Confirm the place ID before
running anything; do not export from a live/game place by mistake.

The exporter is `scripts/export-minimap.luau`. Run it with
`datamodel_type: "Edit"` via `execute_luau`:

- First run: `local CHUNK = "base"` — the four base layers.
- Second run: `local CHUNK = "other"` — every other `MapRender` part plus all
  `Waypoints`.

The two part arrays are disjoint. Do **not** try to export all ~1,200 parts and
all POIs in one call; the MCP response can exceed its limit. The exporter returns
`partsJson`, `poisJson`, `placeId`, and `exportedAt`.

The exporter already handles the geometry rules below. Keep it in sync if the
map style changes.

## 2. Build the raw JSON

The export result must be written in this shape, with **raw POIs** (no
`label`, `cat`, `catLabel`, `glyph`, or `id` fields):

```json
{
  "placeId": 124691491346778,
  "exportedAt": "2026-11-29T07:19:05Z",
  "parts": [
    { "p": [[x, z], [x, z], [x, z], [x, z]], "c": "#E7E7EC", "n": "Road" }
  ],
  "pois": [
    {
      "x": 1442,
      "z": -394.5,
      "t": "TouristMarker",
      "n": "Dataran Putrajaya",
      "icon": "124553149474179",
      "poiColor": "#FFFFFF",
      "textColor": "#B56AFF"
    }
  ]
}
```

Combine:

```js
const raw = {
  placeId: base.placeId,
  exportedAt: base.exportedAt,
  parts: [...JSON.parse(base.partsJson), ...JSON.parse(other.partsJson)],
  pois: JSON.parse(other.poisJson),
};
// Write JSON.stringify(raw) to src/data/minimap.json
```

Do not keep the previous augmented file's POIs and merge only `parts`; that
causes stale names, ids, and deleted pins. Replace the whole file.

## 3. Generate labels, ids, bounds, and the SVG

```sh
npm run map
```

`scripts/build-minimap.mjs` reads the raw file and:

- assigns labels, categories, glyphs, and stable slugs;
- leaves `label: ""` when a Waypoint has no `DisplayName` (never invent
  “Bus stop 1” / “Boat stop 1” names);
- pads bounds by 80 studs;
- writes the augmented `src/data/minimap.json`;
- regenerates `public/minimap.svg` with the layer order below.

Check the console line, for example:

```text
minimap: 1280 parts, 96 POIs, bounds 15140 x 7854, SVG 190 KB
```

If a new `MapRender` layer name appears, add it to the `layers` table in
`scripts/build-minimap.mjs` (and to the layer-order map in the exporter if
needed). Unknown names fall back to last/gray.

## Geometry rules (do not regress)

- **All BaseParts in `MapRender`** are included, not just the four base layers.
- **Blocks / unknown shapes:** project all eight corners to world X/Z and take
  the convex hull. This also fixes parts that are rotated 90° (thin map planes
  authored sideways).
- **Cylinders:** use a **circular** cross-section with diameter
  `min(Size.Y, Size.Z)`. Do not build a `Y × Z` ellipse; that made PICC and the
  round plazas into long ovals.
- **Wedges:** raycast down across the part's world bounds, filtered to that
  part, and use the hull of the surface hits. Do not use the eight-corner box:
  a wedge's plan shape is often a triangle/trapezoid.
- **UnionOperation:** same raycast sampling. Roblox does not expose union mesh
  vertices, so the result is a convex hull of the sampled top surface. Deep
  concavities/courtyards can still be bridged. If a specific union must be
  exact, extend the exporter to emit merged cell-run rectangles instead of one
  hull.
- Round coordinates to **0.1 stud**. Keep bounds padded by **80**.
- Bounds must match between `minimap.json` and the SVG viewBox; never edit one
  independently.

Layer order in `scripts/build-minimap.mjs`:

| Layer | Order | Fill |
| --- | ---: | --- |
| `ParkArea` | -1 | `#94BE81` |
| `Urban Area` | 0 | `#CDCDCD` |
| `WaterRender` | 1 | `#AAD3DF` |
| `BoatRoute` | 2 | `#0989CF` |
| `MapPier` | 2 | `#9FA1AC` |
| `MapBuilding` | 3 | `#9FA1AC` |
| `EnterableBuilding` | 4 | `#7996AC` |
| `Road` | 5 | `#E7E7EC` |
| `MainRoad` | 6 | `#FFB000` |
| `Highway` | 6 | `#FFB000` |

`ParkArea` **must** stay below `Urban Area`; otherwise green park hulls cut
rectangular notches through gray urban ground and roundabouts. `BoatRoute`,
`MainRoad`, and `ParkArea` are easy to miss because they are not part of the
original four base layers. Roads and highways draw above buildings and piers.

Part colors come from the Studio `Color` property; the table only controls
z-order and fallback fills.

## POIs, labels, and categories

`Waypoints` marker parts use:

- `Name` — marker type (`GovtMarker`, `BusStopMarker`, etc.)
- `DisplayName` attribute — the visible place name (empty for unnamed stops)
- `Icon` attribute — Roblox image asset id
- `POIColor` / `TextColor` — `Color3` attributes

Rules:

- **Unnamed POIs get no text.** `build-minimap.mjs` must keep `label: ""`; the
  map marker must not render a label span; the popup/search may fall back to the
  category label only.
- **Stable labels/ids:** the exporter sorts by type, then unnamed markers by
  world X, then named markers alphabetically. Do not use raw DataModel order;
  it renumbers unnamed stops and breaks `?poi=` links.
- New marker types need entries in:
  - `typeMeta` in `scripts/build-minimap.mjs`
  - `typeLabels` and `iconFiles` in `src/components/Minimap.astro`
  - `public/MapIcons/` if the type has a custom icon
- Update the hard-coded count in `src/content/docs/map.mdx` (`**N places**`) and
  `src/content/docs/ms/map.mdx` (`**N tempat**`) when `pois.length` changes.
  The `All N` filter count in the map UI is automatic.

## Label rendering rules

`src/components/Minimap.astro` owns the map labels:

- 12px bold labels, **white** outline (`text-shadow`), `max-width: 12rem`,
  `width: max-content`, `white-space: normal`; long names wrap to two lines.
- Labels are measured with `offsetWidth`/`offsetHeight`; the placement code
  accounts for the real height. Do not re-add a fixed 18px label height.
- Unnamed POIs must not render a `.pw-poi__label` span.
- The right-hand tool rail is a blocked collision rectangle; keep labels out
  from under it.
- The popup/export canvas labels use the same white outline and also wrap at
  roughly 190 px. The export canvas width/height is derived from
  `data.bounds`; do not hardcode `1245 / 2400` again.

## 4. Build and verify

```sh
npm run build
```

If the local `node_modules` is broken, use the Vercel preview/build instead of
committing a broken local build.

Verify on both `/map/` and `/ms/map/`:

- The `All` filter count equals the POI count.
- The number of visible label spans equals `POIs - unnamed POIs` (currently
  96 - 42 = 54; the exact numbers will change).
- No generated names such as “Bus stop 1” or “Hentian bas 1”.
- Long labels are at most two lines and are not hidden behind the tool rail.
- The text outline is white.
- PICC at ~`(9278, -398)` is a **circle**, with the smaller inner blue circle.
- The water wedge near Putra Mosque ~`(-3089, 209)` is a triangle/trapezoid,
  not a full rectangle.
- MapBuilding/EnterableBuilding/MapPier footprints are present when zoomed in.
- No map console errors.

For a direct comparison, use Studio `screen_capture` with a top-down camera at
the same coordinates (for example PICC `9278, 1200, -397` looking at
`9278, -1830, -397`).

## In-game MapSystem tiles

The playable game does **not** read `Workspace.MapRender` at runtime when
`ReplicatedStorage.MapSystem.MapConfig.RenderMode = "Images"`. It uses
pre-rendered image tiles instead.

After exporting the parts, the Putrajaya Map Tiles workflow renders them into
`8192 × 4096` image tiles:

- Use the **Putrajaya Map Tiles** skill and its `scripts/render-map.ps1`.
- The renderer uses the layer order above, `#A4CE8D` background, 8×4 tiles of
  1024 px, and 2 px overlap.
- Its bounds are the wiki bounds padded by 80 and then expanded to a strict
  2:1 aspect. Do not use the wiki SVG bounds directly for `MapConfig`; use the
  renderer's `worldMinX` / `worldMinZ` / `worldW` / `worldH`.
- Upload the 32 tiles in batches of 8 and update
  `MapSystem.MapConfig.MapImage.Tiles` with the resulting asset ids. Tile keys
  are `"row_col"` (for example `tile_2_5.png` is row 2, column 5).
- Keep `WorldMinX`, `WorldMinZ`, `WorldWidth`, and `WorldHeight` in `MapConfig`
  identical to the renderer output, or pins/routes will be offset.
- Save the place after editing `MapConfig`. Saving does not publish; the user
  must publish the place for players to see it.
- Verify all 32 tile ids load with no `HTTP 502`, and check the minimap and
  expanded map at PICC, Putra Mosque and Lingkaran Gemilang.

Do not hand-edit or generate replacement tiles outside the renderer.

## Files involved

```text
scripts/export-minimap.luau       Studio exporter (run via MCP)
scripts/build-minimap.mjs         raw JSON -> labels/ids/bounds/SVG
src/data/minimap.json             generated data (raw -> augmented)
public/minimap.svg                generated base map
src/components/Minimap.astro      Leaflet UI, labels, popups, export canvas
src/content/docs/map.mdx          English map page + POI count
src/content/docs/ms/map.mdx       Malay map page + POI count
```

## Common mistakes

- Exporting only `Urban Area`, `WaterRender`, `Road`, `Highway`. Include all
  layers: `ParkArea` (below urban), `BoatRoute`, `MapPier`, `MapBuilding`,
  `EnterableBuilding`, and `MainRoad`.
- Treating cylinders as Y × Z ellipses. Use the circular diameter.
- Treating wedges/unions as boxes. Use raycast footprints.
- Running `npm run map` on an already augmented file and expecting a fresh
  export. Overwrite it with raw data first.
- Rebuilding from unsorted Waypoints; this renumbers unnamed stops.
- Forgetting the hard-coded place count on the map pages.
- Editing `public/minimap.svg` by hand; regenerate it.
- Trusting a stale `raw.githubusercontent.com` response right after a push.
  Use the commit SHA or a cache-buster, or verify the live Vercel asset.
- Trying to export all parts in one MCP call; use the two chunks.
