local Recipes = require("/autocraft/recipes")
local Stock = require("/autocraft/stock")
local Promises = require("/autocraft/promises")
local Util = require("/autocraft/util")

local Planner = {}

local function addMissing(request, item, amount)
  request.missing[item] = (request.missing[item] or 0) + amount
end

local function addStockDependency(consumer, item, amount)
  if not consumer or amount <= 0 then
    return
  end

  table.insert(consumer.waitsFor, {
    item = item,
    amount = amount,
    source = "stock",
    satisfied = true,
  })
end

local function createJob(state, recipe, neededAmount)
  local outputAmount = recipe.outputAmount or 1
  local batches = math.ceil(neededAmount / outputAmount)
  local produced = batches * outputAmount

  local id = state.nextJobId
  state.nextJobId = state.nextJobId + 1

  local job = {
    id = id,
    output = recipe.output,
    outputAmount = produced,
    batches = batches,
    destination = recipe.destination,

    inputs = {},
    waitsFor = {},

    promiseId = nil,
    status = "planning",
    dispatched = false,
  }

  local promise = Promises.create(state, recipe.output, produced, id)
  job.promiseId = promise.id

  table.insert(state.jobs, job)

  return job, promise
end

local function isConsumerReady(consumer)
  for _, dep in ipairs(consumer.waitsFor or {}) do
    if not dep.satisfied then
      return false
    end
  end

  return true
end

local function resolveNeed(state, request, item, needed, detailed, consumer, path)
  path = path or {}

  if needed <= 0 then
    return
  end

  if path[item] then
    error("Recipe cycle detected at " .. item)
  end

  local remaining = needed

  -- Top-level requests (consumer == nil) must always craft.
  -- Only check stock / existing promises for INPUT materials.
  if consumer then
    -- 1. Use visible, unreserved stock first (tag-aware).
    local afterStock, usedStock = Stock.resolveAvailable(state, detailed, item, remaining)
    remaining = afterStock

    if usedStock > 0 then
      addStockDependency(consumer, item, usedStock)
    end

    if remaining <= 0 then
      return
    end

    -- 2. Attach to existing promises.
    remaining = Promises.attachExisting(state, item, remaining, consumer)

    if remaining <= 0 then
      return
    end
  end

  -- 3. Craft it if a recipe exists.
  local recipe = Recipes[item]

  if not recipe then
    addMissing(request, item, remaining)
    return
  end

  path[item] = true

  local job, promise = createJob(state, recipe, remaining)

  -- The consumer claims the newly-created promise.
  if consumer then
    local claimed = math.min(remaining, Promises.claimable(promise))

    promise.claimed = promise.claimed + claimed

    table.insert(promise.claims, {
      consumerJobId = consumer.id,
      amount = claimed,
      materialized = false,
    })

    table.insert(consumer.waitsFor, {
      item = item,
      amount = claimed,
      source = "promise",
      promiseId = promise.id,
      satisfied = false,
    })
  else
    -- Top-level request uses id = 0 for claims.
    local claimed = math.min(remaining, Promises.claimable(promise))

    promise.claimed = promise.claimed + claimed

    table.insert(promise.claims, {
      consumerJobId = 0,
      amount = claimed,
      materialized = false,
    })

    table.insert(request.waitsFor, {
      item = item,
      amount = claimed,
      source = "promise",
      promiseId = promise.id,
      satisfied = false,
    })
  end

  -- Resolve this job's inputs.
  for _, req in ipairs(recipe.requires or {}) do
    local inputAmount = req.amount * job.batches

    table.insert(job.inputs, {
      item = req.item,
      amount = inputAmount,
      tag = req.tag,
      fluid = req.fluid,
      displayName = req.displayName,
    })

    resolveNeed(state, request, req.item, inputAmount, detailed, job, path)
  end

  if Util.hasEntries(request.missing) then
    job.status = "blocked"
  elseif isConsumerReady(job) then
    job.status = "ready"
  else
    job.status = "pending"
  end

  path[item] = nil
end

function Planner.planRequest(state, request, detailed)
  resolveNeed(state, request, request.item, request.amount, detailed, nil, {})

  if Util.hasEntries(request.missing) then
    request.status = "blocked"
  elseif isConsumerReady(request) then
    request.status = "ready"
  else
    request.status = "pending"
  end
end

function Planner.isConsumerReady(consumer)
  return isConsumerReady(consumer)
end

return Planner
