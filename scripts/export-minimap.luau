-- Exports the interactive map data from the Minimap Playground place.
--
-- Usage: run this through Roblox Studio's execute_luau tool.
-- Run it twice, changing CHUNK for the second run:
--   1. CHUNK = "base"   (Urban Area, WaterRender, Road, Highway)
--   2. CHUNK = "other"  (every other MapRender layer + all Waypoints)
--
-- Each run returns partsJson and poisJson strings. The two part arrays are
-- disjoint. Combine them before overwriting src/data/minimap.json.
--
-- Why two runs: one call with all ~1,200 parts plus POIs can exceed the MCP
-- response limit. Also keep this file in sync with MAP_UPDATE.md.

local CHUNK = "base" -- change to "other" for the second run

local HttpService = game:GetService("HttpService")
local mapRender = game:GetService("Workspace"):FindFirstChild("MapRender")
local waypoints = game:GetService("Workspace"):FindFirstChild("Waypoints")

if not mapRender or not waypoints then
  error("MapRender or Waypoints folder is missing from Workspace")
end

local baseLayers = {
  ["Urban Area"] = true,
  ["WaterRender"] = true,
  ["Road"] = true,
  ["Highway"] = true,
}

local function included(name)
  if CHUNK == "base" then
    return baseLayers[name] == true
  end
  return baseLayers[name] ~= true
end

local function round1(value)
  return tonumber(string.format("%.1f", value))
end

local function cross(o, a, b)
  return (a.X - o.X) * (b.Z - o.Z) - (a.Z - o.Z) * (b.X - o.X)
end

-- Convex hull of projected X/Z points.
local function hull(points)
  if #points <= 2 then
    return points
  end
  table.sort(points, function(a, b)
    if a.X == b.X then
      return a.Z < b.Z
    end
    return a.X < b.X
  end)

  local lower = {}
  for _, point in ipairs(points) do
    while #lower >= 2 and cross(lower[#lower - 1], lower[#lower], point) <= 0 do
      table.remove(lower)
    end
    table.insert(lower, point)
  end

  local upper = {}
  for index = #points, 1, -1 do
    local point = points[index]
    while #upper >= 2 and cross(upper[#upper - 1], upper[#upper], point) <= 0 do
      table.remove(upper)
    end
    table.insert(upper, point)
  end

  table.remove(lower)
  table.remove(upper)
  for _, point in ipairs(upper) do
    table.insert(lower, point)
  end
  return lower
end

local function roundedPolygon(points)
  local polygon = {}
  local lastKey = nil
  for _, point in ipairs(points) do
    local x, z = round1(point.X), round1(point.Z)
    local key = x .. "," .. z
    if key ~= lastKey then
      table.insert(polygon, { x, z })
      lastKey = key
    end
  end
  if #polygon > 1 then
    local first, last = polygon[1], polygon[#polygon]
    if first[1] == last[1] and first[2] == last[2] then
      table.remove(polygon)
    end
  end
  return polygon
end

-- Footprint in world X/Z.
-- - Blocks / unknown shapes: convex hull of the eight corners.
-- - Cylinders: circular cross-section (Roblox renders the smaller diameter,
--   not a Y x Z ellipse).
-- - Wedges and unions: raycast down over the part's bounds to sample the
--   actual top surface; use the hull of those hits.
local function footprint(part)
  local localPoints = {}
  local isCylinder = part:IsA("Part") and part.Shape == Enum.PartType.Cylinder
  local isWedge = part:IsA("Part") and part.Shape == Enum.PartType.Wedge
  local isUnion = part.ClassName == "UnionOperation"

  if isCylinder then
    local radius = math.min(part.Size.Y, part.Size.Z) / 2
    for index = 0, 31 do
      local angle = index * math.pi * 2 / 32
      local y = radius * math.cos(angle)
      local z = radius * math.sin(angle)
      table.insert(localPoints, Vector3.new(-part.Size.X / 2, y, z))
      table.insert(localPoints, Vector3.new(part.Size.X / 2, y, z))
    end
  else
    local sx, sy, sz = part.Size.X / 2, part.Size.Y / 2, part.Size.Z / 2
    for _, x in ipairs({ -sx, sx }) do
      for _, y in ipairs({ -sy, sy }) do
        for _, z in ipairs({ -sz, sz }) do
          table.insert(localPoints, Vector3.new(x, y, z))
        end
      end
    end
  end

  local seen = {}
  local projected = {}
  local minX, maxX = math.huge, -math.huge
  local minZ, maxZ = math.huge, -math.huge
  local minY, maxY = math.huge, -math.huge

  for _, point in ipairs(localPoints) do
    local world = part.CFrame * point
    minX = math.min(minX, world.X)
    maxX = math.max(maxX, world.X)
    minZ = math.min(minZ, world.Z)
    maxZ = math.max(maxZ, world.Z)
    minY = math.min(minY, world.Y)
    maxY = math.max(maxY, world.Y)

    local key = string.format("%.3f,%.3f", world.X, world.Z)
    if not seen[key] then
      seen[key] = true
      table.insert(projected, Vector3.new(world.X, 0, world.Z))
    end
  end

  if isWedge or isUnion then
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances = { part }

    local grid = isWedge and 64 or 32
    local hits = {}
    local originY = maxY + 10
    local rayLength = (maxY - minY) + 20
    local rayCount = 0

    for ix = 0, grid do
      for iz = 0, grid do
        local x = minX + (maxX - minX) * ix / grid
        local z = minZ + (maxZ - minZ) * iz / grid
        local result = workspace:Raycast(
          Vector3.new(x, originY, z),
          Vector3.new(0, -rayLength, 0),
          params
        )
        if result and result.Instance == part then
          table.insert(hits, Vector3.new(x, 0, z))
        end
        rayCount += 1
        if rayCount % 2048 == 0 then
          task.wait()
        end
      end
    end

    if #hits >= 3 then
      projected = hits
    end
  end

  return roundedPolygon(hull(projected))
end

local parts = {}
for _, part in ipairs(mapRender:GetChildren()) do
  if part:IsA("BasePart") and included(part.Name) then
    table.insert(parts, {
      p = footprint(part),
      c = "#" .. string.upper(part.Color:ToHex()),
      n = part.Name,
    })
  end
end

local function colorHex(value)
  if typeof(value) ~= "Color3" then
    return "#FFFFFF"
  end
  return "#" .. string.upper(value:ToHex())
end

local pois = {}
if CHUNK == "other" then
  for _, part in ipairs(waypoints:GetChildren()) do
    table.insert(pois, {
      x = round1(part.Position.X),
      z = round1(part.Position.Z),
      t = part.Name,
      n = part:GetAttribute("DisplayName") or "",
      icon = tostring(part:GetAttribute("Icon") or ""),
      poiColor = colorHex(part:GetAttribute("POIColor")),
      textColor = colorHex(part:GetAttribute("TextColor")),
    })
  end

  -- Keep labels/IDs stable: type, then unnamed markers by world X, then
  -- named markers alphabetically. Do not leave this in DataModel order.
  table.sort(pois, function(a, b)
    if a.t ~= b.t then
      return a.t < b.t
    end
    local aNamed = a.n ~= ""
    local bNamed = b.n ~= ""
    if aNamed ~= bNamed then
      return not aNamed
    end
    if not aNamed then
      return a.x < b.x
    end
    return string.lower(a.n) < string.lower(b.n)
  end)
end

return {
  chunk = CHUNK,
  placeId = game.PlaceId,
  exportedAt = os.date("!%Y-%m-%dT%H:%M:%SZ"),
  partsJson = HttpService:JSONEncode(parts),
  poisJson = HttpService:JSONEncode(pois),
}
