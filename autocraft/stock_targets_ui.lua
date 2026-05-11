-- stock_targets_ui.lua — terminal UI for managing "keep in stock" targets.
--
-- Browse / Add / Edit / Delete stock targets.
-- Only recipes that exist in the recipe registry can be added as targets.

local Recipes      = require("/autocraft/recipes")
local Stock        = require("/autocraft/stock")
local StockTargets = require("/autocraft/stock_targets")
local Util         = require("/autocraft/util")

local StockTargetsUI = {}

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function buildRecipeList()
  local list = {}
  for key, recipe in pairs(Recipes) do
    if type(recipe) == "table" then
      list[#list + 1] = {
        key = key,
        displayName = recipe.displayName or Util.shortItemName(key),
      }
    end
  end

  table.sort(list, function(a, b)
    return a.displayName:lower() < b.displayName:lower()
  end)

  return list
end

local function filterList(list, query)
  if not query or query == "" then
    return list
  end

  local q = query:lower()
  local filtered = {}

  for _, entry in ipairs(list) do
    local name = (entry.displayName or ""):lower()
    local key  = (entry.key or ""):lower()
    if name:find(q, 1, true) or key:find(q, 1, true) then
      filtered[#filtered + 1] = entry
    end
  end

  return filtered
end

local function getDisplayName(item)
  local recipe = Recipes[item]
  if recipe and recipe.displayName then
    return recipe.displayName
  end
  return Util.shortItemName(item)
end

local function buildTargetList()
  local sorted = StockTargets.sorted()

  -- Enrich with display names.
  for _, entry in ipairs(sorted) do
    entry.displayName = getDisplayName(entry.key)
  end

  -- Re-sort by display name.
  table.sort(sorted, function(a, b)
    return a.displayName:lower() < b.displayName:lower()
  end)

  return sorted
end

---------------------------------------------------------------------------
-- Screen: Browse targets
---------------------------------------------------------------------------

local function drawBrowse(list, selected, scrollOffset, detailed)
  local w, h = term.getSize()

  term.clear()
  term.setCursorPos(1, 1)

  term.setTextColor(colors.yellow)
  print("STOCK LEVELS")
  term.setTextColor(colors.white)
  print("")

  if #list == 0 then
    term.setTextColor(colors.gray)
    print("  No stock targets configured.")
    print("")
    print("  Press [A] to add one.")
    term.setTextColor(colors.white)
  else
    -- Header
    term.setTextColor(colors.gray)
    print("   Item                  Stock / Target")
    term.setTextColor(colors.white)

    local listTop = 5
    local listBottom = h - 2
    local visibleCount = listBottom - listTop + 1

    for i = 1, visibleCount do
      local idx = i + scrollOffset
      if idx > #list then break end

      local entry = list[idx]
      local y = listTop + i - 1
      local stock = Stock.resolve(detailed, entry.key)
      local status = entry.enabled and "ON" or "OFF"

      term.setCursorPos(1, y)

      if idx == selected then
        term.setTextColor(colors.black)
        term.setBackgroundColor(colors.white)
      else
        term.setTextColor(colors.lightGray)
      end

      -- Build the line: name, stock/target, status
      local name = entry.displayName
      if #name > 20 then
        name = name:sub(1, 18) .. ".."
      end

      local stockStr = tostring(stock)
      local targetStr = tostring(entry.target)
      local statusStr = "[" .. status .. "]"

      local line = string.format(" %s %-20s %5s / %-5s  %s",
        idx == selected and ">" or " ",
        name,
        stockStr,
        targetStr,
        statusStr)

      write(line)

      if idx == selected then
        local cx, _ = term.getCursorPos()
        if cx <= w then
          write(string.rep(" ", w - cx + 1))
        end
        term.setBackgroundColor(colors.black)
      end

      term.setTextColor(colors.white)
    end
  end

  term.setCursorPos(1, h)
  term.setTextColor(colors.gray)
  write("[A]dd  [E]dit  [D]elete  [B]ack")
  term.setTextColor(colors.white)
end

local function browseTargets()
  local selected = 1
  local scrollOffset = 0

  while true do
    local detailed = Stock.readDetailed()
    local list = buildTargetList()
    local w, h = term.getSize()
    local visibleCount = (h - 2) - 5 + 1

    -- Clamp selection after deletions.
    if selected > #list then
      selected = math.max(1, #list)
    end

    drawBrowse(list, selected, scrollOffset, detailed)

    local event, param1 = os.pullEvent("key")

    if param1 == keys.up then
      if selected > 1 then
        selected = selected - 1
        if selected <= scrollOffset then
          scrollOffset = selected - 1
        end
      end

    elseif param1 == keys.down then
      if selected < #list then
        selected = selected + 1
        if selected > scrollOffset + visibleCount then
          scrollOffset = selected - visibleCount
        end
      end

    elseif param1 == keys.a then
      -- Add a new target.
      local added = StockTargetsUI.addTarget()
      if added then
        -- Rebuild list; select the new entry.
        list = buildTargetList()
        selected = math.max(1, #list)
        scrollOffset = math.max(0, selected - visibleCount)
      end

    elseif param1 == keys.enter then
      if #list > 0 and list[selected] then
        StockTargetsUI.editTarget(list[selected].key)
      end

    elseif param1 == keys.d then
      if #list > 0 and list[selected] then
        StockTargetsUI.deleteTarget(list[selected].key)
      end

    elseif param1 == keys.backspace then
      return -- back to main menu
    end
  end
end

---------------------------------------------------------------------------
-- Screen: Pick recipe (for adding a new target)
---------------------------------------------------------------------------

local function drawRecipePicker(filtered, selected, query, scrollOffset)
  local w, h = term.getSize()

  term.clear()
  term.setCursorPos(1, 1)

  term.setTextColor(colors.yellow)
  print("STOCK LEVELS - Add Target")
  term.setTextColor(colors.white)

  term.setCursorPos(1, 3)
  term.setTextColor(colors.lightGray)
  write("Search: ")
  term.setTextColor(colors.white)
  write(query)

  local listTop = 5
  local listBottom = h - 2
  local visibleCount = listBottom - listTop + 1

  if #filtered == 0 then
    term.setCursorPos(2, listTop)
    term.setTextColor(colors.gray)
    write("No matching recipes")
    term.setTextColor(colors.white)
  else
    for i = 1, visibleCount do
      local idx = i + scrollOffset
      if idx > #filtered then break end

      local entry = filtered[idx]
      local y = listTop + i - 1
      local existing = StockTargets.get(entry.key)

      term.setCursorPos(1, y)

      if idx == selected then
        term.setTextColor(colors.black)
        term.setBackgroundColor(colors.white)
        local label = " > " .. entry.displayName
        if existing then
          label = label .. " (already tracked)"
        end
        write(label)
        local cx, _ = term.getCursorPos()
        if cx <= w then
          write(string.rep(" ", w - cx + 1))
        end
        term.setBackgroundColor(colors.black)
        term.setTextColor(colors.white)
      else
        if existing then
          term.setTextColor(colors.gray)
        else
          term.setTextColor(colors.lightGray)
        end
        local label = "   " .. entry.displayName
        if existing then
          label = label .. " (already tracked)"
        end
        write(label)
        term.setTextColor(colors.white)
      end
    end
  end

  term.setCursorPos(1, h)
  term.setTextColor(colors.gray)
    write("[E]nter  [B]ack")
  term.setTextColor(colors.white)
end

local function pickRecipe()
  local allRecipes = buildRecipeList()
  local query = ""
  local selected = 1
  local scrollOffset = 0

  local filtered = filterList(allRecipes, query)

  while true do
    drawRecipePicker(filtered, selected, query, scrollOffset)

    local w, h = term.getSize()
    local visibleCount = (h - 2) - 5 + 1

    local event, param1 = os.pullEvent()

    if event == "key" then
      if param1 == keys.up then
        if selected > 1 then
          selected = selected - 1
          if selected <= scrollOffset then
            scrollOffset = selected - 1
          end
        end

      elseif param1 == keys.down then
        if selected < #filtered then
          selected = selected + 1
          if selected > scrollOffset + visibleCount then
            scrollOffset = selected - visibleCount
          end
        end

      elseif param1 == keys.enter then
        if #filtered > 0 and filtered[selected] then
          local key = filtered[selected].key
          if StockTargets.get(key) then
            -- Already tracked — skip.
          else
            return key
          end
        end

      elseif param1 == keys.backspace then
        if #query > 0 then
          query = query:sub(1, -2)
          filtered = filterList(allRecipes, query)
          selected = 1
          scrollOffset = 0
        else
          return nil
        end
      end

    elseif event == "char" then
      query = query .. param1
      filtered = filterList(allRecipes, query)
      selected = 1
      scrollOffset = 0
    end
  end
end

---------------------------------------------------------------------------
-- Screen: Enter target amount
---------------------------------------------------------------------------

local function askAmount(recipeKey, currentAmount)
  local recipe = Recipes[recipeKey]
  local name = recipe.displayName or Util.shortItemName(recipeKey)
  local batchSize = recipe.outputAmount or 1

  local input = currentAmount and tostring(currentAmount) or ""
  local errorMsg = nil

  while true do
    local w, h = term.getSize()

    term.clear()
    term.setCursorPos(1, 1)

    term.setTextColor(colors.yellow)
    print("STOCK LEVELS - Set Target")
    term.setTextColor(colors.white)

    print("")
    print("Item: " .. name)
    print("Batch size: " .. batchSize)
    print("")

    write("Target amount: " .. input)
    local inputY = select(2, term.getCursorPos())
    print("")

    if errorMsg then
      term.setTextColor(colors.red)
      print(errorMsg)
      term.setTextColor(colors.white)
    end

    print("")
    term.setTextColor(colors.gray)
    print("Enter the stock level to maintain.")
    print("Must be a multiple of " .. batchSize .. ".")
    term.setTextColor(colors.white)

    term.setCursorPos(1, h)
    term.setTextColor(colors.gray)
    write("[E]nter  [B]ack")
    term.setTextColor(colors.white)

    -- Place cursor at input.
    term.setCursorPos(15 + #input + 1, inputY - 1)

    local event, param1 = os.pullEvent()

    if event == "key" then
      if param1 == keys.enter then
        local amount = tonumber(input)
        if not amount or amount <= 0 then
          errorMsg = "Enter a positive number."
        elseif math.floor(amount) ~= amount then
          errorMsg = "Must be a whole number."
        elseif amount % batchSize ~= 0 then
          errorMsg = "Must be a multiple of " .. batchSize .. "."
        else
          return math.floor(amount)
        end

      elseif param1 == keys.backspace then
        if #input > 0 then
          input = input:sub(1, -2)
          errorMsg = nil
        else
          return nil
        end
      end

    elseif event == "char" then
      input = input .. param1
      errorMsg = nil
    end
  end
end

---------------------------------------------------------------------------
-- Screen: Edit target
---------------------------------------------------------------------------

function StockTargetsUI.editTarget(item)
  local entry = StockTargets.get(item)
  if not entry then return end

  local name = getDisplayName(item)

  local options = {
    { id = "amount",  label = "Change amount" },
    { id = "toggle",  label = entry.enabled and "Disable" or "Enable" },
    { id = "back",    label = "Back" },
  }

  local selected = 1

  while true do
    local w, h = term.getSize()

    -- Re-read in case toggle changed it.
    entry = StockTargets.get(item)
    if not entry then return end

    options[2].label = entry.enabled and "Disable" or "Enable"

    term.clear()
    term.setCursorPos(1, 1)

    term.setTextColor(colors.yellow)
    print("STOCK LEVELS - Edit")
    term.setTextColor(colors.white)

    print("")
    print("Item:    " .. name)
    print("Target:  " .. entry.target)
    print("Status:  " .. (entry.enabled and "ON" or "OFF"))
    print("")

    for i, opt in ipairs(options) do
      if i == selected then
        term.setTextColor(colors.black)
        term.setBackgroundColor(colors.white)
        local line = " > " .. opt.label
        write(line)
        local cx, _ = term.getCursorPos()
        if cx <= w then
          write(string.rep(" ", w - cx + 1))
        end
        term.setBackgroundColor(colors.black)
        term.setTextColor(colors.white)
      else
        term.setTextColor(colors.white)
        write("   " .. opt.label)
      end
      print("")
    end

    term.setCursorPos(1, h)
    term.setTextColor(colors.gray)
  write("[E]nter  [B]ack")
    term.setTextColor(colors.white)

    local event, param1 = os.pullEvent("key")

    if param1 == keys.up then
      if selected > 1 then
        selected = selected - 1
      end

    elseif param1 == keys.down then
      if selected < #options then
        selected = selected + 1
      end

    elseif param1 == keys.enter then
      local choice = options[selected].id

      if choice == "amount" then
        local newAmount = askAmount(item, entry.target)
        if newAmount then
          StockTargets.set(item, newAmount, entry.enabled)
        end

      elseif choice == "toggle" then
        StockTargets.setEnabled(item, not entry.enabled)

      elseif choice == "back" then
        return
      end

    elseif param1 == keys.backspace then
      return
    end
  end
end

---------------------------------------------------------------------------
-- Screen: Delete confirmation
---------------------------------------------------------------------------

function StockTargetsUI.deleteTarget(item)
  local name = getDisplayName(item)

  term.clear()
  term.setCursorPos(1, 1)

  term.setTextColor(colors.yellow)
  print("STOCK LEVELS - Delete")
  term.setTextColor(colors.white)

  print("")
  print("Remove stock target for:")
  print("  " .. name)
  print("")

  term.setTextColor(colors.red)
  print("Are you sure? [Y/N]")
  term.setTextColor(colors.white)

  while true do
    local event, param1 = os.pullEvent("key")

    if param1 == keys.y then
      StockTargets.remove(item)
      return true
    elseif param1 == keys.n or param1 == keys.backspace then
      return false
    end
  end
end

---------------------------------------------------------------------------
-- Add flow: pick recipe -> enter amount -> save
---------------------------------------------------------------------------

function StockTargetsUI.addTarget()
  while true do
    local recipeKey = pickRecipe()
    if not recipeKey then
      return false
    end

    local amount = askAmount(recipeKey)
    if amount then
      StockTargets.set(recipeKey, amount, true)
      return true
    end

    -- User pressed back on amount screen — go back to recipe picker.
  end
end

---------------------------------------------------------------------------
-- Main entry point
---------------------------------------------------------------------------

function StockTargetsUI.show()
  StockTargets.load()  -- pick up any external changes
  browseTargets()
end

return StockTargetsUI
