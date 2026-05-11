local Stock = require("/autocraft/stock")
local Util = require("/autocraft/util")

local Promises = {}

function Promises.findById(state, id)
  for _, promise in ipairs(state.promises) do
    if promise.id == id then
      return promise
    end
  end

  return nil
end

function Promises.create(state, item, expected, producerJobId)
  local id = state.nextPromiseId
  state.nextPromiseId = state.nextPromiseId + 1

  local promise = {
    id = id,
    item = item,
    expected = expected,
    resolved = 0,
    claimed = 0,
    status = "planned",
    producerJobId = producerJobId,
    claims = {},
  }

  table.insert(state.promises, promise)

  return promise
end

function Promises.claimable(promise)
  if promise.status == "failed" then
    return 0
  end

  return math.max(0, promise.expected - promise.claimed)
end

function Promises.attachExisting(state, item, needed, consumer)
  local remaining = needed

  for _, promise in ipairs(state.promises) do
    if remaining <= 0 then
      break
    end

    if promise.item == item and promise.status ~= "failed" then
      local claimable = Promises.claimable(promise)

      if claimable > 0 then
        local claimed = math.min(remaining, claimable)

        promise.claimed = promise.claimed + claimed
        remaining = remaining - claimed

        local claim = {
          consumerJobId = consumer.id,
          amount = claimed,
          materialized = false,
        }

        table.insert(promise.claims, claim)

        table.insert(consumer.waitsFor, {
          item = item,
          amount = claimed,
          source = "promise",
          promiseId = promise.id,
          satisfied = promise.status == "resolved",
        })
      end
    end
  end

  return remaining
end

function Promises.applyArrival(state, item, arrived)
  for _, promise in ipairs(state.promises) do
    if arrived <= 0 then
      return
    end

    if promise.item == item and promise.status == "in_progress" then
      local unresolved = promise.expected - promise.resolved
      local used = math.min(arrived, unresolved)

      if used > 0 then
        promise.resolved = promise.resolved + used
        arrived = arrived - used

        if promise.resolved >= promise.expected then
          promise.status = "resolved"
          Util.log("Promise #" .. promise.id .. " resolved: " .. promise.item)
        end
      end
    end
  end
end

function Promises.resolveFromStockDelta(state, previousStock, currentStock, previousTags, currentTags)
  -- Check concrete item deltas.
  for item, current in pairs(currentStock) do
    local previous = previousStock[item] or 0
    local arrived = current - previous

    if arrived > 0 then
      Promises.applyArrival(state, item, arrived)
    end
  end

  -- Check tag-level deltas (handles tag-based recipe outputs like "forge:gravel").
  if currentTags and previousTags then
    for tag, current in pairs(currentTags) do
      local previous = previousTags[tag] or 0
      local arrived = current - previous

      if arrived > 0 then
        Util.log("Tag delta: " .. tag .. " +" .. arrived)
        Promises.applyArrival(state, tag, arrived)
      end
    end
  end
end

local function findJobById(state, id)
  for _, job in ipairs(state.jobs) do
    if job.id == id then
      return job
    end
  end

  return nil
end

local function markPromiseDependencySatisfied(job, promiseId)
  for _, dep in ipairs(job.waitsFor or {}) do
    if dep.source == "promise" and dep.promiseId == promiseId then
      dep.satisfied = true
    end
  end
end

function Promises.materializeResolvedClaims(state)
  for _, promise in ipairs(state.promises) do
    if promise.status == "resolved" then
      for _, claim in ipairs(promise.claims or {}) do
        if not claim.materialized then
          -- Immediately reserve the arrived items for the consumer.
          -- This prevents unrelated future jobs from stealing them as free stock.
          Stock.reserve(state, promise.item, claim.amount)

          local job = findJobById(state, claim.consumerJobId)
          if job then
            markPromiseDependencySatisfied(job, promise.id)
            Util.log("Promise #" .. promise.id .. " (" .. promise.item .. ") materialized for job #" .. job.id .. " (" .. job.output .. ")")
          else
            Util.log("Promise #" .. promise.id .. " (" .. promise.item .. ") materialized for consumer #" .. claim.consumerJobId .. " (not found as job)")
          end

          claim.materialized = true
        end
      end
    end
  end
end

function Promises.markInProgress(state, promiseId)
  local promise = Promises.findById(state, promiseId)
  if promise then
    promise.status = "in_progress"
  end
end

function Promises.markFailed(state, promiseId)
  local promise = Promises.findById(state, promiseId)
  if promise then
    promise.status = "failed"
  end
end

return Promises
