--- common/extensions/ergopti-demo/shortcuts/menu.lua
---
--- The demo's own submenu in the Shortcuts menu, on macOS and Linux.
--- The app runs this file when it builds the menu. Two names are ready to use:
--- `add_item(row)` adds one row, and `ext_name` is the name of the manifest.

local WEBSITE = "https://ergopti.fr"

--- Shows a message in a window: Hammerspoon's on macOS, the desktop's on Linux.
local function show(text)
	if hs then
		hs.dialog.blockAlert(ext_name, text, "OK")
	else
		require("core.ui.ui.async_dialog").message("info", ext_name, text)
	end
end

--- Opens an address in the browser.
local function browse(address)
	if hs then
		hs.urlevent.openURL(address)
	else
		require("apps.adapters.desktop_opener").open(address, function() end)
	end
end

add_item({ title = "Say hello", fn = function() show("Hello from " .. ext_name .. "!") end })
add_item({ title = "-" }) -- a line between two groups of rows
add_item({ title = "Open the website", fn = function() browse(WEBSITE) end })
