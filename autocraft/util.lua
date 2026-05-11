local Config = require("/autocraft/config")

local Util = {}

function Util.log(...)
  if Config.debug then
    local args = {...}
    local parts = {}
    for i = 1, #args do
      parts[i] = tostring(args[i])
    end
    local msg = table.concat(parts, " ")
    local f = fs.open("/autocraft/debug.log", "a")
    if f then
      f.writeLine("[t=" .. os.clock() .. "] " .. msg)
      f.close()
    end
  end
end

function Util.copyMap(src)
  local dst = {}
  for k, v in pairs(src or {}) do
    dst[k] = v
  end
  return dst
end

function Util.mapSize(t)
  local n = 0
  for _ in pairs(t or {}) do
    n = n + 1
  end
  return n
end

function Util.hasEntries(t)
  return Util.mapSize(t) > 0
end

function Util.shortItemName(itemName)
  local colon = string.find(itemName, ":")
  if colon then
    return string.sub(itemName, colon + 1)
  end
  return itemName
end

-- Turn a fluid ID like "tfc:limewater" into "Limewater".
-- Replaces underscores with spaces and capitalises each word.
function Util.fluidDisplayName(fluidId)
  local short = Util.shortItemName(fluidId)
  -- Replace underscores with spaces, then capitalise each word
  short = short:gsub("_", " ")
  short = short:gsub("(%a)([%w]*)", function(first, rest)
    return first:upper() .. rest
  end)
  return short
end

function Util.listPeripherals()
  print("Connected peripherals:")
  for _, name in ipairs(peripheral.getNames()) do
    print(" - " .. name .. " : " .. peripheral.getType(name))
  end
end

function Util.findPeripheralByTypes(typeNames)
  for _, typeName in ipairs(typeNames) do
    local p = peripheral.find(typeName)
    if p then
      return p, typeName
    end
  end

  return nil, nil
end

-- Format a fluid amount in millibuckets for display.
-- >= 1000 mB -> Buckets (e.g. 14B for 14000mB)
-- < 1000 mB -> millibuckets (e.g. 500mB)
-- 0 -> "0mB"
function Util.formatFluid(mB)
  if not mB or mB == 0 then
    return "0mB"
  elseif mB >= 1000 and mB % 1000 == 0 then
    return (mB / 1000) .. "B"
  elseif mB >= 1000 then
    -- Show as mixed (e.g. 1500 -> 1.5B)
    return string.format("%.1fB", mB / 1000)
  else
    return mB .. "mB"
  end
end

return Util
