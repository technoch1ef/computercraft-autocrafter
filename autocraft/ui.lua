local Peripherals = require("/autocraft/peripherals")
local Util = require("/autocraft/util")
local Recipes = require("/autocraft/recipes")

local UI = {}

-- Persistent completed items (survives across requests until reboot).
local completedHistory = {}

local function writeLine(mon, y, text)
  local w, _ = mon.getSize()

  mon.setCursorPos(1, y)
  mon.clearLine()

  text = tostring(text)
  if #text > w then
    text = string.sub(text, 1, w)
  end

  mon.write(text)
end

---------------------------------------------------------------------------
-- Monitor: unified progress list
---------------------------------------------------------------------------

local STATUS_COLORS = {
  active   = colors.blue,
  pending  = colors.yellow,
  complete = colors.green,
  missing  = colors.red,
  failed   = colors.red,
}

local STATUS_LABELS = {
  active   = "Processing",
  pending  = "Pending",
  complete = "Resolved",
  missing  = "Missing",
  failed   = "Failed",
}

-- Build a flat list of progress items from current state.
-- Each entry: { name, current, target, unit, status, jobId }
local function buildProgressList(state)
  local items = {}

  -- Map promise ID -> promise for quick lookup.
  local promiseMap = {}
  for _, p in ipairs(state.promises) do
    promiseMap[p.id] = p
  end

  -- Build entries from jobs (ordered by ID descending = children first).
  for i = #state.jobs, 1, -1 do
    local job = state.jobs[i]

    -- Determine display name
    local recipe = Recipes[job.output]
    local name
    if type(recipe) == "table" and recipe.displayName then
      name = recipe.displayName
    else
      name = Util.shortItemName(job.output)
    end

    -- Determine if this is a fluid output
    local isFluid = false
    if type(recipe) == "table" then
      for _, req in ipairs(recipe.requires or {}) do
        if req.item == job.output and req.fluid then
          isFluid = true
          break
        end
      end
    end

    local unit = isFluid and "fluid" or "x"

    -- Determine progress from the associated promise.
    local current = 0
    local target = job.outputAmount
    if job.promiseId and promiseMap[job.promiseId] then
      current = promiseMap[job.promiseId].resolved or 0
    end

    -- Determine status.
    local status
    if job.status == "dispatched" or job.status == "ready" or job.status == "in_progress" then
      status = "active"
    elseif job.status == "pending" or job.status == "planning" then
      status = "pending"
    elseif job.status == "blocked" then
      status = "missing"
    elseif job.status == "failed" then
      status = "failed"
    elseif job.status == "resolved" or job.status == "complete" then
      status = "complete"
    else
      status = "pending"
    end

    -- If promise is fully resolved, mark complete.
    if current >= target then
      status = "complete"
    end

    items[#items + 1] = {
      name = name,
      current = current,
      target = target,
      unit = unit,
      status = status,
      jobId = job.id,
    }
  end

  return items
end

function UI.renderMonitor(state, stock)
  local mon = Peripherals.monitor
  if not mon then
    return
  end

  mon.clear()

  local w, h = mon.getSize()
  local y = 1

  -- Column widths: Name ~50%, Status ~30%, Amount ~20%
  local colName   = math.floor(w * 0.5)
  local colStatus = math.floor(w * 0.3)
  local colAmount = w - colName - colStatus

  -- Title
  mon.setTextColor(colors.yellow)
  writeLine(mon, y, "AUTOCRAFT")
  mon.setTextColor(colors.white)
  y = y + 1

  y = y + 1

  -- Build active progress items.
  local activeItems = buildProgressList(state)

  -- Separate active/pending/missing from completed.
  local liveItems = {}
  local newlyCompleted = {}

  for _, item in ipairs(activeItems) do
    if item.status == "complete" then
      newlyCompleted[#newlyCompleted + 1] = item
    else
      liveItems[#liveItems + 1] = item
    end
  end

  -- Add newly completed items to persistent history.
  for _, item in ipairs(newlyCompleted) do
    -- Avoid duplicates (by name + target).
    local isDup = false
    for _, existing in ipairs(completedHistory) do
      if existing.name == item.name and existing.target == item.target then
        isDup = true
        break
      end
    end
    if not isDup then
      completedHistory[#completedHistory + 1] = item
    end
  end

  -- Render live items first, then completed history at the bottom.
  local allDisplay = {}
  for _, item in ipairs(liveItems) do
    allDisplay[#allDisplay + 1] = item
  end
  for _, item in ipairs(completedHistory) do
    allDisplay[#allDisplay + 1] = item
  end

  -- Render rows as numbered table.
  for idx, item in ipairs(allDisplay) do
    if y > h then break end

    local color = STATUS_COLORS[item.status] or colors.white
    local statusLabel = STATUS_LABELS[item.status] or item.status

    -- Format amount: fluids in mB/B, items as plain numbers
    local amountStr
    if item.unit == "fluid" then
      amountStr = Util.formatFluid(item.current) .. "/" .. Util.formatFluid(item.target)
    else
      amountStr = item.current .. "/" .. item.target
    end

    -- Name column: numbered
    mon.setCursorPos(1, y)
    mon.clearLine()
    mon.setTextColor(colors.white)
    local nameField = tostring(idx) .. ". " .. item.name
    if #nameField > colName then
      nameField = nameField:sub(1, colName)
    end
    mon.write(nameField)

    -- Status column (colored)
    mon.setCursorPos(colName + 1, y)
    mon.setTextColor(color)
    if #statusLabel > colStatus then
      statusLabel = statusLabel:sub(1, colStatus)
    end
    mon.write(statusLabel)

    -- Amount column
    mon.setCursorPos(colName + colStatus + 1, y)
    mon.setTextColor(colors.white)
    if #amountStr > colAmount then
      amountStr = amountStr:sub(1, colAmount)
    end
    mon.write(amountStr)

    y = y + 1
  end

  mon.setTextColor(colors.white)

  -- If no items to display.
  if #allDisplay == 0 and y <= h then
    mon.setTextColor(colors.gray)
    writeLine(mon, y, "No active jobs")
    mon.setTextColor(colors.white)
  end
end

---------------------------------------------------------------------------
-- Terminal: status snapshot (mirrors monitor layout)
---------------------------------------------------------------------------

function UI.renderStatus(state)
  term.clear()
  term.setCursorPos(1, 1)

  local w, h = term.getSize()

  -- Column widths matching monitor proportions.
  local colName   = math.floor(w * 0.5)
  local colStatus = math.floor(w * 0.3)
  local colAmount = w - colName - colStatus

  -- Title
  term.setTextColor(colors.yellow)
  print("AUTOCRAFT")
  term.setTextColor(colors.white)

  local y = 3
  term.setCursorPos(1, y)

  local items = buildProgressList(state)

  if #items == 0 then
    term.setTextColor(colors.gray)
    print("No active jobs")
    term.setTextColor(colors.white)
  else
    for idx, item in ipairs(items) do
      if y > h - 1 then break end

      local color = STATUS_COLORS[item.status] or colors.white
      local statusLabel = STATUS_LABELS[item.status] or item.status

      local amountStr
      if item.unit == "fluid" then
        amountStr = Util.formatFluid(item.current) .. "/" .. Util.formatFluid(item.target)
      else
        amountStr = item.current .. "/" .. item.target
      end

      -- Name column
      term.setCursorPos(1, y)
      term.setTextColor(colors.white)
      local nameField = tostring(idx) .. ". " .. item.name
      if #nameField > colName then
        nameField = nameField:sub(1, colName)
      end
      write(nameField)

      -- Status column (colored)
      term.setCursorPos(colName + 1, y)
      term.setTextColor(color)
      if #statusLabel > colStatus then
        statusLabel = statusLabel:sub(1, colStatus)
      end
      write(statusLabel)

      -- Amount column
      term.setCursorPos(colName + colStatus + 1, y)
      term.setTextColor(colors.white)
      if #amountStr > colAmount then
        amountStr = amountStr:sub(1, colAmount)
      end
      write(amountStr)

      y = y + 1
    end
  end

  -- Footer hint.
  term.setCursorPos(1, h)
  term.setTextColor(colors.gray)
  write("[Bksp] Back")
  term.setTextColor(colors.white)
end

return UI
