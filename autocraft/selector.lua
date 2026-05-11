local Recipes = require("/autocraft/recipes")
local Stock = require("/autocraft/stock")
local Util = require("/autocraft/util")

local Selector = {}

---------------------------------------------------------------------------
-- Recipe list helpers (for Screen 0: recipe picker)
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

local function filterList(allRecipes, query)
  if not query or query == "" then
    return allRecipes
  end

  local q = query:lower()
  local filtered = {}

  for _, entry in ipairs(allRecipes) do
    local name = entry.displayName:lower()
    local key = entry.key:lower()
    if name:find(q, 1, true) or key:find(q, 1, true) then
      filtered[#filtered + 1] = entry
    end
  end

  return filtered
end

---------------------------------------------------------------------------
-- Dependency tree builder
---------------------------------------------------------------------------

-- Recursively builds a tree node for an item.
-- detailed: result from Stock.readDetailed() (includes merged fluid data)
-- visited:  set of item keys already in the current branch (cycle guard).
-- Returns: { item, displayName, stock, isFluid, children? }
local function buildTree(itemKey, detailed, visited, isFluid)
  visited = visited or {}

  local recipe = Recipes[itemKey]
  local displayName

  if recipe and recipe.displayName then
    displayName = recipe.displayName
  else
    displayName = Stock.resolveDisplayName(detailed, itemKey)
  end

  local stockCount
  if isFluid then
    -- Check the fluids sub-map for tank data; nil means no tanks connected
    -- (will display "piped" in the tree).
    local fluidAmount = detailed.fluids[itemKey]
    if fluidAmount then
      stockCount = fluidAmount
    else
      stockCount = nil
    end
  else
    stockCount = Stock.resolve(detailed, itemKey)
  end

  local node = {
    item = itemKey,
    displayName = displayName,
    stock = stockCount,
    isFluid = isFluid or false,
    children = nil,
  }

  -- If there's a recipe and we haven't visited this item yet, recurse.
  if recipe and not visited[itemKey] then
    visited[itemKey] = true
    node.children = {}

    for _, req in ipairs(recipe.requires) do
      local child = buildTree(req.item, detailed, visited, req.fluid)
      child.amountPerBatch = req.amount
      node.children[#node.children + 1] = child
    end

    visited[itemKey] = nil
  end

  return node
end

---------------------------------------------------------------------------
-- Flatten tree into printable lines (Unicode box-drawing)
---------------------------------------------------------------------------

local function flattenTree(node, lines, prefix, isLast, isRoot)
  lines = lines or {}
  prefix = prefix or ""

  -- Format stock display: items show "Nx", fluids show formatted fluid amount or "piped"
  local stockStr
  if node.isFluid then
    if node.stock then
      stockStr = Util.formatFluid(node.stock)
    else
      stockStr = "piped"
    end
  else
    stockStr = (node.stock or 0) .. "x"
  end

  local line

  if isRoot then
    line = node.displayName .. ": " .. stockStr
  else
    local branch = isLast and "'-- " or "|-- "
    line = prefix .. branch .. node.displayName .. " " .. stockStr
  end

  lines[#lines + 1] = line

  if node.children then
    local childPrefix
    if isRoot then
      childPrefix = ""
    else
      childPrefix = prefix .. (isLast and "    " or "|   ")
    end

    for i, child in ipairs(node.children) do
      local last = (i == #node.children)
      flattenTree(child, lines, childPrefix, last, false)
    end
  end

  return lines
end

---------------------------------------------------------------------------
-- Raw resource calculator
---------------------------------------------------------------------------

-- Walks the recipe tree and collects leaf items (no recipe) with total
-- amounts needed for `amount` of `itemKey`.
-- detailed: result from Stock.readDetailed() (for display names).
-- Returns: { [itemKey] = { item, displayName, needed, isFluid } }
local function calcRawResources(itemKey, amount, detailed, visited)
  visited = visited or {}
  local raw = {}

  local recipe = Recipes[itemKey]

  if not recipe or visited[itemKey] then
    -- Leaf node / raw material / cycle guard
    local displayName
    if recipe and recipe.displayName then
      displayName = recipe.displayName
    else
      displayName = Stock.resolveDisplayName(detailed, itemKey)
    end

    raw[itemKey] = raw[itemKey] or { item = itemKey, displayName = displayName, needed = 0, isFluid = false }
    raw[itemKey].needed = raw[itemKey].needed + amount
    return raw
  end

  visited[itemKey] = true

  local batches = math.ceil(amount / recipe.outputAmount)

  for _, req in ipairs(recipe.requires) do
    local inputNeeded = req.amount * batches
    local childRaw = calcRawResources(req.item, inputNeeded, detailed, visited)

    for k, v in pairs(childRaw) do
      if raw[k] then
        raw[k].needed = raw[k].needed + v.needed
      else
        raw[k] = v
      end
    end

    -- Propagate fluid flag from the recipe requirement
    if req.fluid and raw[req.item] then
      raw[req.item].isFluid = true
    end
  end

  visited[itemKey] = nil

  return raw
end

---------------------------------------------------------------------------
-- Screen 0: Recipe picker (unchanged from before)
---------------------------------------------------------------------------

local function drawList(filtered, selected, query, scrollOffset)
  local w, h = term.getSize()

  term.clear()
  term.setCursorPos(1, 1)

  term.setTextColor(colors.yellow)
  print("AUTOCRAFT - Select Recipe")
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

      term.setCursorPos(1, y)

      if idx == selected then
        term.setTextColor(colors.black)
        term.setBackgroundColor(colors.white)
        write(" > " .. entry.displayName)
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

  term.setCursorPos(1, h)
  term.setTextColor(colors.gray)
  write("[E]nter  [B]ack")
  term.setTextColor(colors.white)
end

local function selectRecipe()
  local allRecipes = buildRecipeList()
  local query = ""
  local selected = 1
  local scrollOffset = 0

  local filtered = filterList(allRecipes, query)

  while true do
    drawList(filtered, selected, query, scrollOffset)

    local w, h = term.getSize()
    local visibleCount = (h - 2) - 5 + 1

    local event, param1 = os.pullEvent()

    if event == "key" then
      local key = param1

      if key == keys.up then
        if selected > 1 then
          selected = selected - 1
          if selected <= scrollOffset then
            scrollOffset = selected - 1
          end
        end

      elseif key == keys.down then
        if selected < #filtered then
          selected = selected + 1
          if selected > scrollOffset + visibleCount then
            scrollOffset = selected - visibleCount
          end
        end

      elseif key == keys.enter then
        if #filtered > 0 and filtered[selected] then
          return filtered[selected].key
        end

      elseif key == keys.backspace then
        if #query > 0 then
          query = query:sub(1, -2)
          filtered = filterList(allRecipes, query)
          selected = 1
          scrollOffset = 0
        else
          return nil -- go back to main menu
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
-- Screen 1: Storage tree
---------------------------------------------------------------------------

local function showStorageTree(recipeKey)
  local detailed = Stock.readDetailed()
  local tree = buildTree(recipeKey, detailed)
  local lines = flattenTree(tree, nil, "", true, true)

  local scrollOffset = 0

  while true do
    local w, h = term.getSize()

    term.clear()
    term.setCursorPos(1, 1)

    term.setTextColor(colors.yellow)
    print("AUTOCRAFT - Storage")
    term.setTextColor(colors.white)

    local listTop = 3
    local listBottom = h - 2
    local visibleCount = listBottom - listTop + 1

    for i = 1, visibleCount do
      local idx = i + scrollOffset
      if idx > #lines then break end

      term.setCursorPos(1, listTop + i - 1)
      term.setTextColor(colors.lightGray)
      write(lines[idx])
      term.setTextColor(colors.white)
    end

    -- Scroll indicator
    if #lines > visibleCount then
      term.setCursorPos(1, h - 1)
      term.setTextColor(colors.gray)
      local pos = scrollOffset + 1
      local total = math.max(1, #lines - visibleCount + 1)
      write("(" .. pos .. "/" .. total .. ")")
      term.setTextColor(colors.white)
    end

    term.setCursorPos(1, h)
    term.setTextColor(colors.gray)
    write("[Up/Down] Scroll  [Enter] Continue  [Bksp] Back")
    term.setTextColor(colors.white)

    local event, param1 = os.pullEvent("key")

    if param1 == keys.enter then
      return true -- continue to amount screen

    elseif param1 == keys.backspace then
      return false -- go back to recipe picker

    elseif param1 == keys.up then
      if scrollOffset > 0 then
        scrollOffset = scrollOffset - 1
      end

    elseif param1 == keys.down then
      if scrollOffset < #lines - visibleCount then
        scrollOffset = scrollOffset + 1
      end
    end
  end
end

---------------------------------------------------------------------------
-- Screen 2: Combined amount input + raw resource display
---------------------------------------------------------------------------

-- Builds and returns a sorted raw resource list with stock for the given
-- recipe and amount. Returns nil if amount is invalid.
local function buildRawList(recipeKey, amount)
  if not amount or amount <= 0 then return nil end

  local detailed = Stock.readDetailed()
  local rawMap = calcRawResources(recipeKey, amount, detailed)

  local rawList = {}
  for _, v in pairs(rawMap) do
    if v.isFluid then
      v.inStock = detailed.fluids[v.item]
    else
      v.inStock = Stock.resolve(detailed, v.item)
    end
    rawList[#rawList + 1] = v
  end

  table.sort(rawList, function(a, b)
    return a.displayName:lower() < b.displayName:lower()
  end)

  return rawList
end

-- Returns amount on success, or nil to go back to recipe picker.
local function askAmountWithResources(recipeKey)
  local recipe = Recipes[recipeKey]
  local name = recipe.displayName or Util.shortItemName(recipeKey)
  local batchSize = recipe.outputAmount

  local input = ""
  local errorMsg = nil
  local rawList = nil
  local scrollOffset = 0

  while true do
    local w, h = term.getSize()

    term.clear()
    term.setCursorPos(1, 1)

    term.setTextColor(colors.yellow)
    print("AUTOCRAFT - Request Amount")
    term.setTextColor(colors.white)

    print("")
    print("Recipe: " .. name .. " " .. batchSize .. "x")
    print("Machine: " .. tostring(recipe.destination))
    print("")

    -- Amount input line
    write("Amount: " .. input)
    local inputY = select(2, term.getCursorPos())
    print("")

    -- Error message (if any)
    if errorMsg then
      term.setTextColor(colors.red)
      print(errorMsg)
      term.setTextColor(colors.white)
    end

    print("")

    -- Raw resources section
    local resTop = select(2, term.getCursorPos())
    local resBottom = h - 2
    local visibleCount = resBottom - resTop + 1

    if rawList and #rawList > 0 then
      term.setTextColor(colors.lightGray)
      print("Raw Resources:")
      term.setTextColor(colors.white)
      resTop = select(2, term.getCursorPos())
      visibleCount = resBottom - resTop + 1

      for i = 1, visibleCount do
        local idx = i + scrollOffset
        if idx > #rawList then break end

        local res = rawList[idx]

        term.setCursorPos(1, resTop + i - 1)

        if res.isFluid then
          local needed = res.needed

          if res.inStock ~= nil then
            local have = res.inStock
            local stockColor = have >= needed and colors.green or colors.red
            write("  " .. res.displayName .. ": ")
            term.setTextColor(stockColor)
            write(Util.formatFluid(have) .. "/" .. Util.formatFluid(needed))
            term.setTextColor(colors.white)
          else
            write("  " .. res.displayName .. ": ")
            term.setTextColor(colors.cyan)
            write("piped")
            term.setTextColor(colors.gray)
            write(" (need " .. Util.formatFluid(needed) .. ")")
            term.setTextColor(colors.white)
          end
        else
          local needed = res.needed
          local have = res.inStock
          local stockColor = have >= needed and colors.green or colors.red

          write("  " .. res.displayName .. ": ")
          term.setTextColor(stockColor)
          write(have .. "/" .. needed)
          term.setTextColor(colors.white)
        end
      end

      -- Scroll indicator
      if #rawList > visibleCount then
        term.setCursorPos(1, h - 1)
        term.setTextColor(colors.gray)
        local pos = scrollOffset + 1
        local total = math.max(1, #rawList - visibleCount + 1)
        write("(" .. pos .. "/" .. total .. ")")
        term.setTextColor(colors.white)
      end
    elseif rawList and #rawList == 0 then
      term.setTextColor(colors.gray)
      print("No raw resources needed.")
      term.setTextColor(colors.white)
    end

    term.setCursorPos(1, h)
    term.setTextColor(colors.gray)
    write("[E]nter  [B]ack")
    term.setTextColor(colors.white)

    -- Place cursor back at input
    term.setCursorPos(8 + #input + 1, inputY - 1)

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
          -- Update resource preview
          local amt = tonumber(input)
          if amt and amt > 0 and amt % batchSize == 0 then
            rawList = buildRawList(recipeKey, amt)
            scrollOffset = 0
          end
        else
          return nil -- go back
        end

      elseif param1 == keys.up then
        if scrollOffset > 0 then
          scrollOffset = scrollOffset - 1
        end

      elseif param1 == keys.down then
        if rawList and scrollOffset < #rawList - (visibleCount or 1) then
          scrollOffset = scrollOffset + 1
        end
      end

    elseif event == "char" then
      input = input .. param1
      errorMsg = nil
      -- Live-update resource preview when amount is valid
      local amt = tonumber(input)
      if amt and amt > 0 and amt % batchSize == 0 then
        rawList = buildRawList(recipeKey, amt)
        scrollOffset = 0
      end
    end
  end
end

---------------------------------------------------------------------------
-- Main flow: recipe picker -> amount (with resources)
---------------------------------------------------------------------------

function Selector.askForRequest()
  while true do
    -- Screen 0: Pick a recipe
    local recipeKey = selectRecipe()
    if not recipeKey then
      return nil, nil -- go back to main menu
    end

    -- Screen 1: Enter amount (with live raw resource display)
    local amount = askAmountWithResources(recipeKey)
    if amount then
      return recipeKey, amount
    end

    -- User pressed backspace on empty input, go back to recipe picker
  end
end

return Selector
