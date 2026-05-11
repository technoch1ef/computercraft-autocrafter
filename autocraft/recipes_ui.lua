local Recipes = require("/autocraft/recipes")
local Stock = require("/autocraft/stock")
local Peripherals = require("/autocraft/peripherals")
local Destinations = require("/autocraft/destinations")
local Util = require("/autocraft/util")

local RecipesUI = {}

---------------------------------------------------------------------------
-- Shared UI helpers
---------------------------------------------------------------------------

local function clearScreen(title)
  term.clear()
  term.setCursorPos(1, 1)
  term.setTextColor(colors.yellow)
  print("AUTOCRAFT - " .. title)
  term.setTextColor(colors.white)
  print("")
end

local function statusBar(text)
  local _, h = term.getSize()
  term.setCursorPos(1, h)
  term.setTextColor(colors.gray)
  write(text)
  term.setTextColor(colors.white)
end

--- Format a recipe input for display.
--- Fluid: '100mB Limewater', Non-fluid: '1x Sand'
--- Display name priority: stored displayName > item ID (items) > tag ID (tags).
local function formatInput(req)
  local name
  if req.displayName then
    name = req.displayName
  elseif req.tag then
    name = req.item
  else
    name = Util.shortItemName(req.item)
  end

  if req.fluid then
    return Util.formatFluid(req.amount) .. " " .. name
  else
    return req.amount .. "x " .. name
  end
end

--- Generic searchable list picker. Returns the selected entry or nil on back.
--- entries: { { key, displayName, ... }, ... }
--- title: screen title
local function pickFromList(entries, title)
  local query = ""
  local selected = 1
  local scrollOffset = 0

  local function filterEntries()
    if query == "" then return entries end
    local q = query:lower()
    local result = {}
    for _, e in ipairs(entries) do
      local name = (e.displayName or ""):lower()
      local key = (e.key or ""):lower()
      if name:find(q, 1, true) or key:find(q, 1, true) then
        result[#result + 1] = e
      end
    end
    return result
  end

  local filtered = filterEntries()

  while true do
    local w, h = term.getSize()
    clearScreen(title)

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
      write("No matches")
      term.setTextColor(colors.white)
    else
      for i = 1, visibleCount do
        local idx = i + scrollOffset
        if idx > #filtered then break end

        local entry = filtered[idx]
        local y = listTop + i - 1

        term.setCursorPos(1, y)

        if idx == selected then
          term.setTextColor(colors.black)
          term.setBackgroundColor(colors.white)
          local line = " > " .. entry.displayName
          write(line)
          local cx, _ = term.getCursorPos()
          if cx <= w then
            write(string.rep(" ", w - cx + 1))
          end
          term.setBackgroundColor(colors.black)
          term.setTextColor(colors.white)
        else
          term.setTextColor(colors.lightGray)
          write("   " .. entry.displayName)
          term.setTextColor(colors.white)
        end
      end
    end

    statusBar("[E]nter  [B]ack")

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
          local visCount = listBottom - listTop + 1
          if selected > scrollOffset + visCount then
            scrollOffset = selected - visCount
          end
        end
      elseif param1 == keys.enter then
        if #filtered > 0 and filtered[selected] then
          return filtered[selected]
        end
      elseif param1 == keys.backspace then
        if #query > 0 then
          query = query:sub(1, -2)
          filtered = filterEntries()
          selected = 1
          scrollOffset = 0
        else
          return nil -- back
        end
      end
    elseif event == "char" then
      query = query .. param1
      filtered = filterEntries()
      selected = 1
      scrollOffset = 0
    end
  end
end

---------------------------------------------------------------------------
-- Stock item browser
---------------------------------------------------------------------------

local function buildStockItemList()
  local items = {}
  local seen = {}

  local slot = 1
  while true do
    local ok, detail = pcall(Peripherals.ticker.getStockItemDetail, slot)
    if not ok or detail == nil then break end

    if detail.name and detail.name ~= "minecraft:air" and not seen[detail.name] then
      seen[detail.name] = true
      items[#items + 1] = {
        key = detail.name,
        displayName = detail.displayName or Util.shortItemName(detail.name),
        tags = detail.tags,
      }
    end

    slot = slot + 1
  end

  table.sort(items, function(a, b)
    return a.displayName:lower() < b.displayName:lower()
  end)

  return items
end

local function buildRecipeItemList()
  local items = {}
  local seen = {}

  for key, recipe in pairs(Recipes) do
    if type(recipe) == "table" and not seen[key] then
      seen[key] = true
      local label = recipe.displayName or Util.shortItemName(key)
      if recipe.outputTag then
        label = label .. "  [tag]"
      end
      items[#items + 1] = {
        key = key,
        displayName = label,
        isTag = recipe.outputTag or false,
        isFluid = recipe.outputFluid or false,
      }
    end
  end

  table.sort(items, function(a, b)
    return a.displayName:lower() < b.displayName:lower()
  end)

  return items
end

---------------------------------------------------------------------------
-- Unified item picker: search stock OR create new
---------------------------------------------------------------------------

--- After selecting an existing stock item, show tags and let user pick
--- which ID to use (item ID or tag).
--- Returns { item, displayName, fluid, tag } or nil on back.
local function pickExistingItemId(stockItem)
  -- Build list: item ID first, then tags
  local entries = {}
  entries[#entries + 1] = {
    key = stockItem.key,
    displayName = stockItem.key,
    isTag = false,
  }

  if stockItem.tags then
    local tagList = {}
    for tag, _ in pairs(stockItem.tags) do
      tagList[#tagList + 1] = tag
    end
    table.sort(tagList)
    for _, tag in ipairs(tagList) do
      entries[#entries + 1] = {
        key = tag,
        displayName = tag .. "  [tag]",
        isTag = true,
      }
    end
  end

  -- If only item ID (no tags), return directly
  if #entries == 1 then
    return {
      item = stockItem.key,
      displayName = stockItem.displayName,
      fluid = false,
      tag = stockItem.isTag or false,
    }
  end

  -- Show ID selection
  local picked = pickFromList(entries, "ID for " .. stockItem.displayName)
  if not picked then return nil end

  return {
    item = picked.key,
    displayName = stockItem.displayName,
    fluid = false,
    tag = picked.isTag or false,
  }
end

--- Build a flat list of all item IDs and tags from stock for ID picking.
local function buildStockIdList()
  local entries = {}
  local seen = {}

  local slot = 1
  while true do
    local ok, detail = pcall(Peripherals.ticker.getStockItemDetail, slot)
    if not ok or detail == nil then break end

    if detail.name and detail.name ~= "minecraft:air" then
      -- Add item ID
      if not seen[detail.name] then
        seen[detail.name] = true
        local label = detail.displayName or Util.shortItemName(detail.name)
        entries[#entries + 1] = {
          key = detail.name,
          displayName = label .. "  [" .. detail.name .. "]",
          isTag = false,
        }
      end

      -- Add tags
      if detail.tags then
        for tag, _ in pairs(detail.tags) do
          if not seen[tag] then
            seen[tag] = true
            entries[#entries + 1] = {
              key = tag,
              displayName = tag .. "  [tag]",
              isTag = true,
            }
          end
        end
      end
    end

    slot = slot + 1
  end

  table.sort(entries, function(a, b)
    return a.displayName:lower() < b.displayName:lower()
  end)

  return entries
end

-- Forward declaration (createNewItemFlow needs pickItemUnified)
local pickItemUnified

--- Create a new item not found in existing recipes.
--- displayName is pre-filled from the search query.
--- Picks an item/tag ID from stock, then shows flag toggles.
--- Returns { item, displayName, fluid, tag } or nil on back.
local function createNewItemFlow(displayName)
  -- Pick ID from stock (or type custom)
  local stockIds = buildStockIdList()
  local picked = pickItemUnified("ID for " .. displayName, stockIds, true)

  if not picked then return nil end

  local itemId = picked.item
  local isTag = picked.tag or false
  local isFluid = picked.fluid or false

  while true do
    clearScreen("New Item - Flags")
    print("Display name: " .. displayName)
    print("ID: " .. itemId)
    print("")

    local tagStr = isTag and "Yes" or "No"
    local fluidStr = isFluid and "Yes" or "No"
    print("Tag:   " .. tagStr)
    print("Fluid: " .. fluidStr)

    statusBar("[T]ag  [F]luid  [E]nter")

    local event, param1 = os.pullEvent("key")
    if param1 == keys.t then
      os.pullEvent("char")
      isTag = not isTag
    elseif param1 == keys.f then
      os.pullEvent("char")
      isFluid = not isFluid
    elseif param1 == keys.enter then
      return {
        item = itemId,
        displayName = displayName,
        fluid = isFluid,
        tag = isTag,
      }
    elseif param1 == keys.backspace then
      return nil
    end
  end
end

--- Unified item picker: search a list of items OR type a new display name
--- and press Enter to create. Returns { item, displayName, fluid, tag }
--- or nil on back.
--- If itemList is provided, uses that instead of stock.
--- If rawFallback is true, typing a non-matching query and pressing Enter
--- returns it as a raw item ID (no createNewItemFlow recursion).
pickItemUnified = function(title, itemList, rawFallback)
  local sourceItems = itemList or buildStockItemList()
  local query = ""
  local selected = 1
  local scrollOffset = 0

  local function filterItems()
    if query == "" then return sourceItems end
    local q = query:lower()
    local result = {}
    for _, e in ipairs(sourceItems) do
      local name = (e.displayName or ""):lower()
      local key = (e.key or ""):lower()
      if name:find(q, 1, true) or key:find(q, 1, true) then
        result[#result + 1] = e
      end
    end
    return result
  end

  local filtered = filterItems()

  while true do
    local w, h = term.getSize()
    clearScreen(title)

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
      if query ~= "" then
        write("No matches - [E]nter to create")
      else
        write("No items in stock")
      end
      term.setTextColor(colors.white)
    else
      for i = 1, visibleCount do
        local idx = i + scrollOffset
        if idx > #filtered then break end

        local entry = filtered[idx]
        local y = listTop + i - 1

        term.setCursorPos(1, y)

        if idx == selected then
          term.setTextColor(colors.black)
          term.setBackgroundColor(colors.white)
          local line = " > " .. entry.displayName
          write(line)
          local cx, _ = term.getCursorPos()
          if cx <= w then
            write(string.rep(" ", w - cx + 1))
          end
          term.setBackgroundColor(colors.black)
          term.setTextColor(colors.white)
        else
          term.setTextColor(colors.lightGray)
          write("   " .. entry.displayName)
          term.setTextColor(colors.white)
        end
      end
    end

    statusBar("[E]nter  [B]ack")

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
          -- Selected existing stock item - show tag selection
          local result = pickExistingItemId(filtered[selected])
          if result then return result end
          -- nil means user went back, continue picker loop
        elseif query ~= "" then
          if rawFallback then
            -- Return typed text as raw item ID (no recursion)
            return {
              item = query,
              displayName = query,
              fluid = false,
              tag = false,
            }
          else
            -- Create new item with query as display name
            local result = createNewItemFlow(query)
            if result then return result end
          end
        end
      elseif param1 == keys.backspace then
        if #query > 0 then
          query = query:sub(1, -2)
          filtered = filterItems()
          selected = 1
          scrollOffset = 0
        else
          return nil
        end
      end
    elseif event == "char" then
      query = query .. param1
      filtered = filterItems()
      selected = 1
      scrollOffset = 0
    end
  end
end

---------------------------------------------------------------------------
-- Destination picker (searchable list)
---------------------------------------------------------------------------

local function pickDestination()
  local query = ""
  local selected = 1
  local scrollOffset = 0

  local function buildEntries()
    local all = Destinations.all()
    local entries = {}
    for _, name in ipairs(all) do
      entries[#entries + 1] = { key = name, displayName = name }
    end
    return entries
  end

  local allEntries = buildEntries()

  local function filterEntries()
    if query == "" then return allEntries end
    local q = query:lower()
    local result = {}
    for _, e in ipairs(allEntries) do
      if e.displayName:lower():find(q, 1, true) then
        result[#result + 1] = e
      end
    end
    return result
  end

  local filtered = filterEntries()

  while true do
    local w, h = term.getSize()
    clearScreen("Destination")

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
      if query ~= "" then
        write("No matches - [E]nter to create")
      else
        write("No destinations")
      end
      term.setTextColor(colors.white)
    else
      for i = 1, visibleCount do
        local idx = i + scrollOffset
        if idx > #filtered then break end

        local entry = filtered[idx]
        local y = listTop + i - 1

        term.setCursorPos(1, y)

        if idx == selected then
          term.setTextColor(colors.black)
          term.setBackgroundColor(colors.white)
          local line = " > " .. entry.displayName
          write(line)
          local cx, _ = term.getCursorPos()
          if cx <= w then
            write(string.rep(" ", w - cx + 1))
          end
          term.setBackgroundColor(colors.black)
          term.setTextColor(colors.white)
        else
          term.setTextColor(colors.lightGray)
          write("   " .. entry.displayName)
          term.setTextColor(colors.white)
        end
      end
    end

    statusBar("[E]nter  [B]ack")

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
          return filtered[selected].key
        elseif query ~= "" then
          -- Create new destination from typed query
          Destinations.add(query)
          return query
        end
      elseif param1 == keys.backspace then
        if #query > 0 then
          query = query:sub(1, -2)
          filtered = filterEntries()
          selected = 1
          scrollOffset = 0
        else
          return nil -- back
        end
      end
    elseif event == "char" then
      query = query .. param1
      filtered = filterEntries()
      selected = 1
      scrollOffset = 0
    end
  end
end

---------------------------------------------------------------------------
-- Numeric input helper
---------------------------------------------------------------------------

local function askNumber(prompt, mustBePositive)
  while true do
    write(prompt)
    local input = read()
    local num = tonumber(input)
    if num then
      if mustBePositive and num <= 0 then
        term.setTextColor(colors.red)
        print("Must be positive.")
        term.setTextColor(colors.white)
      else
        return math.floor(num)
      end
    else
      term.setTextColor(colors.red)
      print("Invalid number.")
      term.setTextColor(colors.white)
    end
  end
end

---------------------------------------------------------------------------
-- Input editing sub-screen
---------------------------------------------------------------------------

local function editInputsScreen(inputs)
  local selected = 1
  local scrollOffset = 0

  while true do
    local w, h = term.getSize()
    clearScreen("Edit Inputs")

    local listTop = 3
    local listBottom = h - 2
    local visibleCount = listBottom - listTop + 1

    if #inputs == 0 then
      term.setCursorPos(2, listTop)
      term.setTextColor(colors.gray)
      write("No inputs - press [A]dd")
      term.setTextColor(colors.white)
    else
      for i = 1, visibleCount do
        local idx = i + scrollOffset
        if idx > #inputs then break end

        local req = inputs[idx]
        local y = listTop + i - 1
        local label = formatInput(req)

        term.setCursorPos(1, y)

        if idx == selected then
          term.setTextColor(colors.black)
          term.setBackgroundColor(colors.white)
          write(" > " .. label)
          local cx, _ = term.getCursorPos()
          if cx <= w then
            write(string.rep(" ", w - cx + 1))
          end
          term.setBackgroundColor(colors.black)
          term.setTextColor(colors.white)
        else
          term.setTextColor(colors.lightGray)
          write("   " .. label)
          term.setTextColor(colors.white)
        end
      end
    end

    statusBar("[A]dd  [E]dit  [F]luid  [D]el  [S]ave")

    local event, param1 = os.pullEvent("key")

    if param1 == keys.up then
      if selected > 1 then
        selected = selected - 1
        if selected <= scrollOffset then
          scrollOffset = selected - 1
        end
      end
    elseif param1 == keys.down then
      if selected < #inputs then
        selected = selected + 1
        if selected > scrollOffset + visibleCount then
          scrollOffset = selected - visibleCount
        end
      end
    elseif param1 == keys.enter then
      -- Save/done - proceed to next step
      return
    elseif param1 == keys.s then
      os.pullEvent("char")
      -- Save/done - proceed to next step
      return
    elseif param1 == keys.e then
      os.pullEvent("char")
      -- Edit selected input's amount
      if #inputs > 0 and inputs[selected] then
        clearScreen("Edit Input")
        print("Item: " .. formatInput(inputs[selected]))
        print("")
        local amount = askNumber("New amount: ", true)
        inputs[selected].amount = amount
      end
    elseif param1 == keys.a then
      os.pullEvent("char")
      local itemResult = pickItemUnified("Add Input", buildRecipeItemList())
      if itemResult then
        clearScreen("Add Input - Amount")
        print("Item: " .. itemResult.displayName)
        print("")
        local amount = askNumber("Amount per batch: ", true)
        inputs[#inputs + 1] = {
          item = itemResult.item,
          amount = amount,
          fluid = itemResult.fluid,
          tag = itemResult.tag,
          displayName = itemResult.displayName,
        }
        selected = #inputs
      end
    elseif param1 == keys.d then
      os.pullEvent("char")
      if #inputs > 0 and inputs[selected] then
        table.remove(inputs, selected)
        if selected > #inputs and selected > 1 then
          selected = selected - 1
        end
      end
    elseif param1 == keys.f then
      os.pullEvent("char")
      if #inputs > 0 and inputs[selected] then
        inputs[selected].fluid = not inputs[selected].fluid
      end
    end
  end
end

---------------------------------------------------------------------------
-- Recipe list screen (main CRUD screen)
---------------------------------------------------------------------------

local function buildRecipeEntries()
  local entries = {}
  for key, recipe in pairs(Recipes) do
    if type(recipe) == "table" then
      entries[#entries + 1] = {
        key = key,
        displayName = recipe.displayName or Util.shortItemName(key),
        recipe = recipe,
      }
    end
  end
  table.sort(entries, function(a, b)
    return a.displayName:lower() < b.displayName:lower()
  end)
  return entries
end

local function drawRecipeList(entries, selected, query, scrollOffset)
  local w, h = term.getSize()

  clearScreen("Recipes")

  term.setCursorPos(1, 3)
  term.setTextColor(colors.lightGray)
  write("Search: ")
  term.setTextColor(colors.white)
  write(query)

  local listTop = 5
  local listBottom = h - 2
  local visibleCount = listBottom - listTop + 1

  if #entries == 0 then
    term.setCursorPos(2, listTop)
    term.setTextColor(colors.gray)
    write("No recipes")
    term.setTextColor(colors.white)
  else
    for i = 1, visibleCount do
      local idx = i + scrollOffset
      if idx > #entries then break end

      local entry = entries[idx]
      local y = listTop + i - 1

      term.setCursorPos(1, y)

      if idx == selected then
        term.setTextColor(colors.black)
        term.setBackgroundColor(colors.white)
        local line = " > " .. entry.displayName
        write(line)
        local cx, _ = term.getCursorPos()
        if cx <= w then
          write(string.rep(" ", w - cx + 1))
        end
        term.setBackgroundColor(colors.black)
        term.setTextColor(colors.white)
      else
        term.setTextColor(colors.lightGray)
        write("   " .. entry.displayName)
        term.setTextColor(colors.white)
      end
    end
  end

  statusBar("[E]nter  [N]ew  [D]elete  [B]ack")
end

local function filterRecipeEntries(allEntries, query)
  if query == "" then return allEntries end
  local q = query:lower()
  local result = {}
  for _, e in ipairs(allEntries) do
    local name = e.displayName:lower()
    local key = e.key:lower()
    if name:find(q, 1, true) or key:find(q, 1, true) then
      result[#result + 1] = e
    end
  end
  return result
end

---------------------------------------------------------------------------
-- CREATE flow
---------------------------------------------------------------------------

local function createRecipe()
  -- Step 1: Pick output item (from existing recipes or create new)
  local outputItem = pickItemUnified("New Recipe - Pick Output", buildRecipeItemList())
  if not outputItem then return false end

  -- Step 2: Display name
  clearScreen("New Recipe - Display Name")
  print("Output: " .. outputItem.displayName .. " (" .. outputItem.item .. ")")
  print("")
  write("Display name [" .. outputItem.displayName .. "]: ")
  local nameInput = read()
  local displayName = (nameInput ~= "") and nameInput or outputItem.displayName

  -- Step 3: Destination
  local destination = pickDestination()
  if not destination then return false end

  -- Step 4: Output amount per batch
  clearScreen("New Recipe - Output Amount")
  print("Output: " .. displayName)
  print("Destination: " .. destination)
  print("")
  local outputAmount = askNumber("Output per batch: ", true)

  -- Step 5: Edit inputs
  local inputs = {}
  editInputsScreen(inputs)

  -- Step 6: Summary + confirm
  clearScreen("New Recipe - Summary")
  print("Output: " .. outputAmount .. "x " .. displayName)
  print("Item ID: " .. outputItem.item)
  print("Destination: " .. destination)
  print("")
  print("Inputs:")
  if #inputs == 0 then
    print("  (none)")
  else
    for _, inp in ipairs(inputs) do
      print("  " .. formatInput(inp))
    end
  end
  print("")
  print("Saving...")

  -- Build requires list
  local requires = {}
  for _, inp in ipairs(inputs) do
    local req = { item = inp.item, amount = inp.amount }
    if inp.fluid then req.fluid = true end
    if inp.tag then req.tag = true end
    if inp.displayName then req.displayName = inp.displayName end
    requires[#requires + 1] = req
  end

  Recipes[outputItem.item] = {
    output = outputItem.item,
    displayName = displayName,
    outputAmount = outputAmount,
    destination = destination,
    requires = requires,
    outputTag = outputItem.tag or nil,
    outputFluid = outputItem.fluid or nil,
  }
  Recipes.save()
  return true
end

---------------------------------------------------------------------------
-- EDIT flow
---------------------------------------------------------------------------

local function editRecipe(recipeKey)
  local recipe = Recipes[recipeKey]
  if not recipe then return false end

  local originalKey = recipeKey

  -- Work on a copy so we can cancel
  local edited = {
    output = recipe.output,
    displayName = recipe.displayName,
    outputAmount = recipe.outputAmount,
    destination = recipe.destination,
    outputTag = recipe.outputTag,
    outputFluid = recipe.outputFluid,
    requires = {},
  }
  for _, req in ipairs(recipe.requires or {}) do
    edited.requires[#edited.requires + 1] = {
      item = req.item,
      amount = req.amount,
      fluid = req.fluid,
      tag = req.tag,
      displayName = req.displayName,
    }
  end

  while true do
    clearScreen("Edit Recipe")
    print("Recipe: " .. edited.displayName .. " (" .. recipeKey .. ")")
    print("")
    print("1. Display Name: " .. edited.displayName)
    print("2. Destination:  " .. tostring(edited.destination))
    print("3. Output/batch: " .. tostring(edited.outputAmount))
    print("4. Inputs (" .. #edited.requires .. "):")
    if #edited.requires == 0 then
      print("   (none)")
    else
      for _, req in ipairs(edited.requires) do
        print("   " .. formatInput(req))
      end
    end
    print("5. Item ID:      " .. recipeKey)
    print("6. Tag:          " .. (edited.outputTag and "Yes" or "No"))
    print("7. Fluid:        " .. (edited.outputFluid and "Yes" or "No"))
    print("")
    statusBar("[1-7] Edit  [B]ack")

    local event, param1 = os.pullEvent("key")

    if param1 == keys.one then
      clearScreen("Edit - Display Name")
      write("New name [" .. edited.displayName .. "]: ")
      local input = read()
      if input ~= "" then
        edited.displayName = input
      end

    elseif param1 == keys.two then
      local dest = pickDestination()
      if dest then
        edited.destination = dest
      end

    elseif param1 == keys.three then
      clearScreen("Edit - Output Amount")
      edited.outputAmount = askNumber("Output per batch: ", true)

    elseif param1 == keys.four then
      editInputsScreen(edited.requires)

    elseif param1 == keys.five then
      local newItem = pickItemUnified("Edit - Item ID")
      if newItem then
        recipeKey = newItem.item
        edited.output = newItem.item
        edited.outputTag = newItem.tag or nil
        edited.outputFluid = newItem.fluid or nil
      end

    elseif param1 == keys.six then
      os.pullEvent("char")
      edited.outputTag = not edited.outputTag

    elseif param1 == keys.seven then
      os.pullEvent("char")
      edited.outputFluid = not edited.outputFluid

    elseif param1 == keys.backspace then
      -- Auto-save on back (clean up old key if item ID changed)
      if recipeKey ~= originalKey then
        Recipes[originalKey] = nil
      end
      Recipes[recipeKey] = edited
      Recipes.save()
      return true
    end
  end
end

---------------------------------------------------------------------------
-- DELETE flow
---------------------------------------------------------------------------

local function deleteRecipe(recipeKey)
  local recipe = Recipes[recipeKey]
  if not recipe then return false end

  clearScreen("Delete Recipe")
  print("Recipe: " .. (recipe.displayName or recipeKey))
  print("Item ID: " .. recipeKey)
  print("Destination: " .. tostring(recipe.destination))
  print("Output: " .. tostring(recipe.outputAmount) .. " per batch")
  print("")
  print("Inputs:")
  for _, req in ipairs(recipe.requires or {}) do
    print("  " .. formatInput(req))
  end
  print("")

  Recipes[recipeKey] = nil
  Recipes.save()
  return true
end

---------------------------------------------------------------------------
-- Main screen: searchable recipe list with CRUD keys
---------------------------------------------------------------------------

function RecipesUI.show()
  local query = ""
  local selected = 1
  local scrollOffset = 0

  while true do
    -- Reload recipes to pick up any external changes
    Recipes.load()

    local allEntries = buildRecipeEntries()
    local filtered = filterRecipeEntries(allEntries, query)

    drawRecipeList(filtered, selected, query, scrollOffset)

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
        -- Edit selected recipe
        if #filtered > 0 and filtered[selected] then
          editRecipe(filtered[selected].key)
          query = ""
          selected = 1
          scrollOffset = 0
        end

      elseif param1 == keys.n then
        os.pullEvent("char") -- consume pending 'n'
        createRecipe()
        query = ""
        selected = 1
        scrollOffset = 0

      elseif param1 == keys.d then
        os.pullEvent("char") -- consume pending 'd'
        if #filtered > 0 and filtered[selected] then
          deleteRecipe(filtered[selected].key)
          query = ""
          selected = 1
          scrollOffset = 0
        end

      elseif param1 == keys.delete then
        if #filtered > 0 and filtered[selected] then
          deleteRecipe(filtered[selected].key)
          query = ""
          selected = 1
          scrollOffset = 0
        end

      elseif param1 == keys.backspace then
        if #query > 0 then
          query = query:sub(1, -2)
          selected = 1
          scrollOffset = 0
        else
          return -- back to main menu
        end

      end

    elseif event == "char" then
      query = query .. param1
      selected = 1
      scrollOffset = 0
    end
  end
end

return RecipesUI
