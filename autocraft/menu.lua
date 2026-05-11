local Menu = {}

---------------------------------------------------------------------------
-- Top-level menu: Request / Recipes
---------------------------------------------------------------------------

local options = {
  { id = "request", label = "Request" },
  { id = "status",  label = "Status" },
  { id = "recipes", label = "Recipes" },
  { id = "stock",   label = "Stock Levels" },
}

local function draw(selected)
  local w, h = term.getSize()

  term.clear()
  term.setCursorPos(1, 1)

  term.setTextColor(colors.yellow)
  print("AUTOCRAFT")
  term.setTextColor(colors.white)
  print("")

  for i, opt in ipairs(options) do
    if i == selected then
      term.setTextColor(colors.black)
      term.setBackgroundColor(colors.white)
      local line = " > " .. opt.label
      write(line)
      local cx, _ = term.getCursorPos()
      if cx <= w then
        write(string.rep(" ", w - cx + 1))
      end
      term.setBackgroundColor(colors.black)
      term.setTextColor(colors.white)
    else
      term.setTextColor(colors.white)
      write("   " .. opt.label)
    end
    print("")
  end

  term.setCursorPos(1, h)
  term.setTextColor(colors.gray)
  write("[E]nter")
  term.setTextColor(colors.white)
end

--- Shows the top-level menu and returns the selected option id.
--- @return string "request" or "recipes"
function Menu.show()
  local selected = 1

  while true do
    draw(selected)

    local event, param1 = os.pullEvent("key")

    if param1 == keys.up then
      if selected > 1 then
        selected = selected - 1
      end

    elseif param1 == keys.down then
      if selected < #options then
        selected = selected + 1
      end

    elseif param1 == keys.enter then
      return options[selected].id
    end
  end
end

return Menu
