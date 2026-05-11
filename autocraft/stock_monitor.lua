-- stock_monitor.lua — background "keep in stock" logic.
--
-- Called once per background tick.  For every enabled stock target it
-- calculates an *effective* stock level that accounts for items already
-- being crafted (promises heading to general stock), and requests more
-- when the effective level falls below the target.
--
-- Promise awareness rules:
--   • A promise's output that is claimed by a JOB (consumerJobId ~= 0)
--     is intermediate material — it will be consumed by another recipe
--     and should NOT count toward stock.
--   • A promise's output claimed by a top-level REQUEST (consumerJobId == 0)
--     or not claimed at all will arrive in general storage and SHOULD count.
--   • effectiveIncoming = promise.expected - sum(job-only claims)

local Recipes       = require("/autocraft/recipes")
local StockTargets  = require("/autocraft/stock_targets")
local Stock         = require("/autocraft/stock")
local StateModule   = require("/autocraft/state")
local Planner       = require("/autocraft/planner")
local Util          = require("/autocraft/util")

local StockMonitor = {}

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

--- Calculate how many units of `item` are currently "in flight" toward
--- general storage — i.e. promised output that isn't consumed by another job.
local function incomingToStock(state, item)
  local total = 0

  for _, promise in ipairs(state.promises) do
    if promise.item == item
       and promise.status ~= "resolved"
       and promise.status ~= "failed"
    then
      -- Sum the portion claimed by other jobs (intermediate material).
      local jobClaimed = 0
      for _, claim in ipairs(promise.claims or {}) do
        if claim.consumerJobId ~= 0 then
          jobClaimed = jobClaimed + claim.amount
        end
      end

      -- The rest will end up in general stock.
      local toStock = promise.expected - jobClaimed
      if toStock > 0 then
        total = total + toStock
      end
    end
  end

  return total
end

---------------------------------------------------------------------------
-- Main entry point — call once per background tick
---------------------------------------------------------------------------

--- Check all enabled stock targets against current inventory and
--- create crafting requests for any deficits.
---
--- @param state   table   The central application state.
--- @param detailed table  Result of Stock.readDetailed() for this tick.
function StockMonitor.check(state, detailed)
  local targets = StockTargets.all()

  for item, entry in pairs(targets) do
    if entry.enabled then
      -- The item must have a recipe; otherwise we can't craft it.
      local recipe = Recipes[item]
      if recipe then
        local physical  = Stock.resolve(detailed, item)
        local incoming  = incomingToStock(state, item)
        local effective = physical + incoming

        local deficit = entry.target - effective

        if deficit > 0 then
          -- Round up to full batches.
          local outputAmount = recipe.outputAmount or 1
          local batches = math.ceil(deficit / outputAmount)
          local amount  = batches * outputAmount

          Util.log("Stock target: " .. item
                   .. "  physical=" .. physical
                   .. "  incoming=" .. incoming
                   .. "  target=" .. entry.target
                   .. "  requesting=" .. amount)

          local ok, err = pcall(function()
            local request = StateModule.addRequest(state, item, amount)
            Planner.planRequest(state, request, detailed)
          end)

          if not ok then
            Util.log("Stock target FAILED for " .. item .. ": " .. tostring(err))
          end
        end
      end
    end
  end
end

return StockMonitor
