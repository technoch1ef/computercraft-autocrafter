return {
  [ "forge:gravel" ] = {
    requires = {
      {
        item = "forge:cobblestone",
        amount = 1,
        fluid = false,
        tag = true,
        displayName = "Cobblestone",
      },
    },
    output = "forge:gravel",
    outputTag = true,
    destination = "Forge Hammer",
    outputAmount = 1,
    displayName = "Gravel",
  },
  [ "tfc:mortar" ] = {
    requires = {
      {
        item = "forge:sand",
        amount = 1,
        displayName = "Sand",
        tag = true,
      },
      {
        item = "tfc:limewater",
        amount = 100,
        fluid = true,
        displayName = "Limewater",
      },
    },
    displayName = "Mortar",
    destination = "Mixer",
    outputAmount = 16,
    output = "tfc:mortar",
  },
  [ "forge:sand" ] = {
    requires = {
      {
        item = "forge:gravel",
        amount = 1,
        fluid = false,
        tag = true,
        displayName = "Gravel  [tag]",
      },
    },
    output = "forge:sand",
    outputTag = true,
    destination = "Forge Hammer",
    outputAmount = 1,
    displayName = "Sand",
  },
}