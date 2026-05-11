local Config = require("/autocraft/config")
local Util = require("/autocraft/util")

local Peripherals = {
  ticker = nil,
  requester = nil,
  monitor = nil,
}

function Peripherals.init()
  local ticker, tickerType = Util.findPeripheralByTypes(Config.stockTickerTypeNames)
  local requester, requesterType = Util.findPeripheralByTypes(Config.requesterTypeNames)

  Peripherals.ticker = ticker
  Peripherals.requester = requester
  Peripherals.monitor = peripheral.find("monitor")

  if Peripherals.monitor then
    Peripherals.monitor.setTextScale(1)
  end

  if not Peripherals.ticker then
    Util.listPeripherals()
    error("No Stock Ticker peripheral found.")
  end

  if not Peripherals.requester then
    Util.listPeripherals()
    error("No Redstone Requester peripheral found.")
  end

  Util.log("Stock ticker type: " .. tostring(tickerType))
  Util.log("Requester type: " .. tostring(requesterType))
end

return Peripherals
