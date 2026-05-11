-- destinations.lua — persisted destination list for autocomplete.
--
-- Destinations are frogport address strings. The display name IS the address
-- (no separate name/address mapping). This module stores a flat list of
-- known destinations so the picker can offer search/autocomplete and let
-- users create new ones on the fly.

local DATA_PATH = "/autocraft/destination_data.lua"

-- Seed values used when destination_data.lua does not exist yet.
local SEEDS = { "Crusher", "Arc Furnace", "Electrolyzer" }

local Destinations = {}

-- Internal ordered list of destination strings.
local _list = {}

---------------------------------------------------------------------------
-- Persistence helpers
---------------------------------------------------------------------------

--- Reload destinations from disk. If the data file does not exist,
--- seeds the list from SEEDS and persists it.
function Destinations.load()
  _list = {}

  if not fs.exists(DATA_PATH) then
    -- First run: seed from defaults and persist.
    for _, d in ipairs(SEEDS) do
      _list[#_list + 1] = d
    end
    Destinations.save()
    return
  end

  local data = dofile(DATA_PATH)
  if type(data) == "table" then
    for _, v in ipairs(data) do
      if type(v) == "string" then
        _list[#_list + 1] = v
      end
    end
  end
end

--- Serialize the current destination list back to disk.
function Destinations.save()
  local f = fs.open(DATA_PATH, "w")
  f.write("return " .. textutils.serialize(_list))
  f.close()
end

--- Return a sorted copy of the destination list.
function Destinations.all()
  local copy = {}
  for _, v in ipairs(_list) do
    copy[#copy + 1] = v
  end
  table.sort(copy, function(a, b)
    return a:lower() < b:lower()
  end)
  return copy
end

--- Add a new destination (if not already present) and persist.
--- Returns true if added, false if it already existed.
function Destinations.add(name)
  for _, v in ipairs(_list) do
    if v == name then return false end
  end
  _list[#_list + 1] = name
  Destinations.save()
  return true
end

---------------------------------------------------------------------------
-- Initial load
---------------------------------------------------------------------------

Destinations.load()

return Destinations
