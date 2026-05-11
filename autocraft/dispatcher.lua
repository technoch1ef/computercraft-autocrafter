local Config = require("/autocraft/config")
local Peripherals = require("/autocraft/peripherals")
local Promises = require("/autocraft/promises")
local Planner = require("/autocraft/planner")
local Stock = require("/autocraft/stock")
local Util = require("/autocraft/util")

local Dispatcher = {}

local function buildRequest(job, detailed)
  local request = {}

  for _, input in ipairs(job.inputs or {}) do
    local name = input.item

    -- Always try to resolve via tags first.
    -- Tag IDs (e.g. "forge:gravel") can't be sent to the requester —
    -- they must be resolved to a concrete item ID (e.g. "tfc:gravel/granite").
    -- This is safe for concrete IDs: they won't be in the tagItems map,
    -- so resolveTagToItem returns nil and we keep the original name.
    if detailed then
      local concrete = Stock.resolveTagToItem(detailed, name)
      if concrete then
        name = concrete
      end
    end

    local entry = {
      name = name,
      count = input.amount,
    }

    -- Fluids need the generic key so the parser routes to
    -- the fluid handler instead of the item registry.
    if input.fluid then
      entry.key = "create_factory_logistics:fluid"
    end

    table.insert(request, entry)
  end

  return request
end

function Dispatcher.dispatchJob(state, job, detailed)
  local address = job.destination

  if not address or address == "" then
    job.status = "failed"
    Promises.markFailed(state, job.promiseId)
    Util.log("No destination address for job #" .. tostring(job.id))
    return false
  end

  local request = buildRequest(job, detailed)

  if #request == 0 then
    job.status = "failed"
    Promises.markFailed(state, job.promiseId)
    Util.log("Job #" .. job.id .. " has no request inputs.")
    return false
  end

  -- Log exact request payload before dispatch.
  for slot, item in ipairs(request) do
    Util.log("  slot " .. slot .. ": " .. item.name .. " x" .. item.count)
  end

  local ok, err = pcall(function()
    Peripherals.requester.setAddress(address)

    -- setRequest is variadic: setRequest(item1, item2, ...)
    -- Each call replaces the entire encoded request, so no clearing needed.
    Peripherals.requester.setRequest(table.unpack(request))

    Peripherals.requester.request()
  end)

  if not ok then
    job.status = "failed"
    Promises.markFailed(state, job.promiseId)
    Util.log("Dispatch failed for job #" .. job.id .. ": " .. tostring(err))
    return false
  end

  job.status = "in_progress"
  job.dispatched = true
  Promises.markInProgress(state, job.promiseId)

  Util.log("Dispatched job #" .. job.id .. ": " .. job.outputAmount .. "x " .. job.output)
  return true
end

function Dispatcher.updatePendingJobs(state)
  for _, job in ipairs(state.jobs) do
    if job.status == "pending" and Planner.isConsumerReady(job) then
      Util.log("Job #" .. job.id .. " (" .. job.output .. ") pending -> ready")
      job.status = "ready"
    end
  end

  for _, request in ipairs(state.requests) do
    if request.status == "pending" and Planner.isConsumerReady(request) then
      request.status = "ready"
    end
  end
end

function Dispatcher.dispatchReadyJobs(state)
  if not Config.enableDispatch then
    return
  end

  -- Read detailed stock once for tag resolution during dispatch.
  local detailed = Stock.readDetailed()

  for _, job in ipairs(state.jobs) do
    if job.status == "ready" and not job.dispatched then
      Util.log("Dispatching job #" .. job.id .. " (" .. job.output .. ") to " .. tostring(job.destination))
      Dispatcher.dispatchJob(state, job, detailed)
      sleep(0.5)
    end
  end
end

local function findPromise(state, id)
  return Promises.findById(state, id)
end

function Dispatcher.updateRequestStatuses(state)
  for _, request in ipairs(state.requests) do
    local allResolved = true
    local anyInProgress = false

    for _, dep in ipairs(request.waitsFor or {}) do
      if dep.source == "promise" then
        local promise = findPromise(state, dep.promiseId)
        if not promise or promise.status ~= "resolved" then
          allResolved = false
        end
        if promise and promise.status == "in_progress" then
          anyInProgress = true
        end
      end
    end

    if allResolved then
      request.status = "resolved"
    elseif anyInProgress then
      request.status = "in_progress"
    else
      request.status = "pending"
    end
  end
end

return Dispatcher
