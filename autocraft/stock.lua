local Peripherals = require("/autocraft/peripherals")
local Config = require("/autocraft/config")
local Util = require("/autocraft/util")

local Stock = {}

-- Scan all fluid tank peripherals and return { [fluidName] = totalMB }.
-- Returns an empty table if no tanks are connected.
function Stock.readFluids()
  local fluids = {}

  local typeNames = Config.fluidTankTypeNames or {}

  for _, typeName in ipairs(typeNames) do
    local tanks = { peripheral.find(typeName) }
    for _, tank in ipairs(tanks) do
      local ok, tankList = pcall(function() return tank.tanks() end)
      if ok and tankList then
        for _, slot in ipairs(tankList) do
          if slot and slot.name and slot.amount then
            fluids[slot.name] = (fluids[slot.name] or 0) + slot.amount
          end
        end
      end
    end
  end

  return fluids
end

function Stock.read()
  local stock = {}

  local slot = 1
  while true do
    local ok, detail = pcall(Peripherals.ticker.getStockItemDetail, slot)
    if not ok or detail == nil then break end

    if detail.name then
      -- Fluids (forge:liquid tag) report amount in mB via count field;
      -- items also use count.  Both are already unified in the API.
      stock[detail.name] = (stock[detail.name] or 0) + (detail.count or 0)
    end

    slot = slot + 1
  end

  return stock
end

-- Returns { items, tags, displayNames, fluids } using the detailed stock API
-- merged with fluid data from connected tanks.
--
-- items[name]              = count  (item stock from ticker)
-- tags[tag]                = count  (sum of all items carrying that tag)
-- displayNames[nameOrTag]  = str    (human-readable name)
-- fluids[fluidName]        = mB     (fluid stock from ticker + tanks)
function Stock.readDetailed()
  -- 1. Read item stock from the Stock Ticker via getStockItemDetail(slot)
  local items = {}
  local tags = {}
  local tagItems = {}   -- tag -> first concrete item ID carrying that tag
  local displayNames = {}
  local fluids = {}

  local slot = 1
  while true do
    local ok, entry = pcall(Peripherals.ticker.getStockItemDetail, slot)
    if not ok or entry == nil then break end

    if entry.name and entry.name ~= "minecraft:air" then
      local isFluid = entry.tags and entry.tags["forge:liquid"]
      local qty = entry.count or 0

      if isFluid then
        -- Fluid: track in both items (for Stock.resolve()) and fluids map
        fluids[entry.name] = (fluids[entry.name] or 0) + qty
        items[entry.name] = (items[entry.name] or 0) + qty

        if not displayNames[entry.name] then
          displayNames[entry.name] = entry.displayName
              or Util.fluidDisplayName(entry.name)
        end
      else
        -- Item: track in items map
        items[entry.name] = (items[entry.name] or 0) + qty

        if entry.displayName then
          displayNames[entry.name] = entry.displayName
        end
      end

      -- Accumulate tags for both items and fluids
      if entry.tags then
        for tag, _ in pairs(entry.tags) do
          tags[tag] = (tags[tag] or 0) + qty

          -- Reverse map: prefer items with stock for tag->item resolution.
          if not tagItems[tag] or qty > 0 then
            tagItems[tag] = entry.name
          end

          if entry.displayName and not displayNames[tag] then
            displayNames[tag] = entry.displayName
          end
        end
      end
    end

    slot = slot + 1
  end

  -- 2. Read fluid stock from tank peripherals and merge it in.
  --    This gives us accurate fluid names + amounts regardless of
  --    whether the Stock Ticker's CC fluid provider works.
  local tankFluids = Stock.readFluids()

  for fluidName, amount in pairs(tankFluids) do
    -- Only add tank data if the ticker didn't already report this fluid.
    -- Avoids double-counting when both sources see the same fluid.
    if not fluids[fluidName] then
      items[fluidName] = (items[fluidName] or 0) + amount
      fluids[fluidName] = (fluids[fluidName] or 0) + amount
    end

    -- Auto-generate a display name from the fluid ID if we don't have one.
    if not displayNames[fluidName] then
      displayNames[fluidName] = Util.fluidDisplayName(fluidName)
    end
  end

  return {
    items = items,
    tags = tags,
    tagItems = tagItems,   -- tag -> concrete item ID (for dispatch)
    displayNames = displayNames,
    fluids = fluids,  -- raw fluid map for code that needs to know mB vs items
  }
end

-- Resolve an item ID or tag to a stock count.
-- Checks items first, then tags, then returns 0.
function Stock.resolve(detailed, key)
  if detailed.items[key] then
    return detailed.items[key]
  end
  if detailed.tags[key] then
    return detailed.tags[key]
  end
  return 0
end

-- Resolve a human-readable display name for an item ID or tag.
function Stock.resolveDisplayName(detailed, key)
  if detailed.displayNames[key] then
    return detailed.displayNames[key]
  end
  return Util.shortItemName(key)
end

-- Resolve a tag to a concrete item ID from the detailed stock.
-- Returns the item ID or nil if the tag has no known items.
function Stock.resolveTagToItem(detailed, tag)
  return detailed.tagItems and detailed.tagItems[tag]
end

-- Tag-aware version of reserveAvailable.
-- Checks items first; if no stock found, falls back to the tags map.
-- Reservations are tracked under the key that matched (item ID or tag).
function Stock.resolveAvailable(state, detailed, key, needed)
  -- Try direct item match first
  local count = detailed.items[key]
  if count and count > 0 then
    return Stock.reserveAvailable(state, detailed.items, key, needed)
  end

  -- Fallback: check tags map
  local tagCount = detailed.tags[key]
  if tagCount and tagCount > 0 then
    return Stock.reserveAvailable(state, detailed.tags, key, needed)
  end

  -- Nothing found
  return needed, 0
end

function Stock.visible(stock, item)
  return stock[item] or 0
end

function Stock.reserved(state, item)
  return state.reservedStock[item] or 0
end

function Stock.available(state, stock, item)
  return math.max(0, Stock.visible(stock, item) - Stock.reserved(state, item))
end

function Stock.reserve(state, item, amount)
  if amount <= 0 then
    return
  end

  state.reservedStock[item] = Stock.reserved(state, item) + amount
end

function Stock.reserveAvailable(state, stock, item, needed)
  local available = Stock.available(state, stock, item)
  local used = math.min(available, needed)

  if used > 0 then
    Stock.reserve(state, item, used)
  end

  return needed - used, used
end

return Stock
