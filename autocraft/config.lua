local Config = {}

Config.tickSeconds = 2
Config.debug = false
Config.enableDispatch = true

-- Default request for testing.
-- Later, you can replace this with a terminal menu or monitor buttons.
Config.defaultRequest = {
  item = "mod:aluminum_ingot",
  amount = 16,
}

-- One global requester is enough.
-- The requester sends items to the selected destination address.
Config.requesterTypeNames = {
  "Create_RedstoneRequester",
  "create:redstone_requester",
  "redstone_requester",
}

Config.stockTickerTypeNames = {
  "Create_StockTicker",
  "create:stock_ticker",
  "stock_ticker",
}

-- Peripheral types that expose tanks() for fluid queries.
-- Connect a Create Fluid Tank (or similar) via wired modem to enable fluid tracking.
-- If none are found, fluids show as "piped" in the UI.
Config.fluidTankTypeNames = {
  "create:fluid_tank",
  "Create_FluidTank",
  "fluid_tank",
  "gtceu:lv_super_tank",
  "tfc:barrel",
}

return Config
