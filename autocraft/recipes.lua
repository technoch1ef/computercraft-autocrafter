-- recipes.lua — recipe registry with load/save support.
--
-- Recipe format:
--   output:       Item produced (same as the table key).
--   displayName:  Human-readable name shown in menus.
--   outputAmount: Items produced per batch.
--   destination:  Frogport address string (persisted in destination_data.lua).
--   requires:     Inputs needed per batch.
--                 Each entry: { item = "id", amount = N }
--                 Optional: fluid = true (marks as fluid input in mB).
--                 Optional: tag = true  (item is a tag, not a concrete ID;
--                           resolved to a real item at dispatch time).
--                 Optional: displayName = "..." (human-readable label;
--                           priority: displayName > item ID for items,
--                           tag ID for tags).

local DATA_PATH = "/autocraft/recipe_data.lua"

local Recipes = {}

---------------------------------------------------------------------------
-- Persistence helpers
---------------------------------------------------------------------------

--- Reload recipes from disk. Clears the in-memory table and re-reads.
function Recipes.load()
  -- Remove existing recipe entries (preserve function keys).
  for k, v in pairs(Recipes) do
    if type(v) == "table" then
      Recipes[k] = nil
    end
  end

  -- Load the data file.
  if not fs.exists(DATA_PATH) then
    return
  end

  local data = dofile(DATA_PATH)
  if type(data) == "table" then
    for k, v in pairs(data) do
      Recipes[k] = v
    end
  end
end

--- Serialize the current recipe table back to disk.
--- Writes to a temp file first; only replaces the real file on success.
function Recipes.save()
  local data = {}
  for k, v in pairs(Recipes) do
    if type(v) == "table" then
      data[k] = v
    end
  end

  local content = "return " .. textutils.serialize(data)
  local tmpPath = DATA_PATH .. ".tmp"

  local f, err = fs.open(tmpPath, "w")
  if not f then
    error("Recipe save failed (open): " .. tostring(err))
  end

  local ok, writeErr = pcall(function()
    f.write(content)
    f.close()
  end)

  if not ok then
    pcall(function() f.close() end)
    pcall(fs.delete, tmpPath)
    error("Recipe save failed (write): " .. tostring(writeErr))
  end

  -- Temp written successfully — swap it in.
  if fs.exists(DATA_PATH) then
    fs.delete(DATA_PATH)
  end
  fs.move(tmpPath, DATA_PATH)
end

--- Return only the recipe entries (filtering out methods).
--- Useful for iteration without picking up .load/.save.
function Recipes.all()
  local result = {}
  for k, v in pairs(Recipes) do
    if type(v) == "table" then
      result[k] = v
    end
  end
  return result
end

---------------------------------------------------------------------------
-- Initial load
---------------------------------------------------------------------------

Recipes.load()

return Recipes
