-- stock_targets.lua — persisted "keep in stock" target levels.
--
-- Each target is keyed by the recipe output (item ID or tag) and stores a
-- desired stock level and an enabled flag.  The module follows the same
-- dofile()/textutils.serialize() persistence pattern as destinations.lua.

local DATA_PATH = "/autocraft/stock_targets_data.lua"

local StockTargets = {}

-- Internal map: recipeKey -> { target = number, enabled = boolean }
local _targets = {}

---------------------------------------------------------------------------
-- Persistence
---------------------------------------------------------------------------

function StockTargets.load()
  _targets = {}

  if not fs.exists(DATA_PATH) then
    StockTargets.save()
    return
  end

  local data = dofile(DATA_PATH)
  if type(data) == "table" then
    for key, entry in pairs(data) do
      if type(entry) == "table" and type(entry.target) == "number" then
        _targets[key] = {
          target  = entry.target,
          enabled = entry.enabled ~= false, -- default to true
        }
      end
    end
  end
end

function StockTargets.save()
  local f = fs.open(DATA_PATH, "w")
  f.write("return " .. textutils.serialize(_targets))
  f.close()
end

---------------------------------------------------------------------------
-- Accessors
---------------------------------------------------------------------------

--- Return the full targets map (read-only by convention).
function StockTargets.all()
  return _targets
end

--- Return a single target entry or nil.
function StockTargets.get(item)
  return _targets[item]
end

--- Add or update a stock target and persist.
function StockTargets.set(item, target, enabled)
  if enabled == nil then
    enabled = true
  end

  _targets[item] = {
    target  = target,
    enabled = enabled,
  }

  StockTargets.save()
end

--- Toggle the enabled flag for an existing target.
--- Returns the new enabled state, or nil if the target doesn't exist.
function StockTargets.setEnabled(item, enabled)
  local entry = _targets[item]
  if not entry then
    return nil
  end

  entry.enabled = enabled
  StockTargets.save()
  return enabled
end

--- Remove a stock target entirely and persist.
--- Returns true if removed, false if it didn't exist.
function StockTargets.remove(item)
  if not _targets[item] then
    return false
  end

  _targets[item] = nil
  StockTargets.save()
  return true
end

--- Return a sorted list of { key, target, enabled } for iteration.
function StockTargets.sorted()
  local list = {}

  for key, entry in pairs(_targets) do
    list[#list + 1] = {
      key     = key,
      target  = entry.target,
      enabled = entry.enabled,
    }
  end

  table.sort(list, function(a, b)
    return a.key < b.key
  end)

  return list
end

---------------------------------------------------------------------------
-- Initial load
---------------------------------------------------------------------------

StockTargets.load()

return StockTargets
