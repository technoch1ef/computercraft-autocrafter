local Config = require("/autocraft/config")
local StateModule = require("/autocraft/state")
local Stock = require("/autocraft/stock")
local Peripherals = require("/autocraft/peripherals")
local Promises = require("/autocraft/promises")
local Planner = require("/autocraft/planner")
local Dispatcher = require("/autocraft/dispatcher")
local UI = require("/autocraft/ui")
local Util = require("/autocraft/util")
local Selector = require("/autocraft/selector")
local Recipes = require("/autocraft/recipes")
local Menu = require("/autocraft/menu")
local RecipesUI = require("/autocraft/recipes_ui")
local StockMonitor = require("/autocraft/stock_monitor")
local StockTargetsUI = require("/autocraft/stock_targets_ui")

local function main()
  Peripherals.init()

  local state = StateModule.new()

  -- Initialize stock baseline so the first tick doesn't see false arrivals.
  local initDetailed = Stock.readDetailed()
  state.previousStock = Util.copyMap(initDetailed.items)
  state.previousTags = Util.copyMap(initDetailed.tags)

  local function backgroundTick()
    while true do
      local detailed = Stock.readDetailed()
      local currentStock = detailed.items
      local currentTags = detailed.tags

      -- Order matters:
      -- 1. Resolve promises from new stock arrivals (items + tags).
      -- 2. Reserve resolved promise items for their waiting jobs.
      -- 3. Mark jobs ready.
      -- 4. Dispatch ready jobs.
      -- 5. Update per-request statuses.
      Promises.resolveFromStockDelta(state, state.previousStock, currentStock,
                                     state.previousTags, currentTags)
      Promises.materializeResolvedClaims(state)

      Dispatcher.updatePendingJobs(state)
      Dispatcher.dispatchReadyJobs(state)
      Dispatcher.updateRequestStatuses(state)

      -- Check stock targets and auto-request any deficits.
      StockMonitor.check(state, detailed)

      UI.renderMonitor(state, currentStock)

      state.previousStock = Util.copyMap(currentStock)
      state.previousTags = Util.copyMap(currentTags)

      sleep(Config.tickSeconds)
    end
  end

  local function menuLoop()
    while true do
      local choice = Menu.show()

      if choice == "recipes" then
        RecipesUI.show()

      elseif choice == "request" then
        Recipes.load() -- pick up any recipe changes
        local item, amount = Selector.askForRequest()

        if item and amount then
          local detailed = Stock.readDetailed()
          state.previousStock = Util.copyMap(detailed.items)
          state.previousTags = Util.copyMap(detailed.tags)

          local request = StateModule.addRequest(state, item, amount)
          Planner.planRequest(state, request, detailed)
        end

      elseif choice == "status" then
        UI.renderStatus(state)

        -- Wait for Backspace to return to menu.
        while true do
          local event, param1 = os.pullEvent("key")
          if param1 == keys.backspace then
            break
          end
        end

      elseif choice == "stock" then
        StockTargetsUI.show()
      end
    end
  end

  parallel.waitForAll(backgroundTick, menuLoop)
end

local ok, err = pcall(main)

if not ok then
  term.clear()
  term.setCursorPos(1, 1)

  print("AUTOCRAFT ERROR")
  print(tostring(err))
  print("")

  Util.listPeripherals()
end
