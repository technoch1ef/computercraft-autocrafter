local State = {}

function State.new()
  return {
    requests = {},
    jobs = {},
    promises = {},
    reservedStock = {},

    previousStock = {},

    nextJobId = 1,
    nextPromiseId = 1,
  }
end

function State.addRequest(state, item, amount)
  local request = {
    item = item,
    amount = amount,
    waitsFor = {},
    status = "planning",
    missing = {},
  }

  table.insert(state.requests, request)

  return request
end

return State
