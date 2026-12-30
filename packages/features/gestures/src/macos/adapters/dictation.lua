--- gestures/adapters/dictation.lua

--- ==============================================================================
--- MODULE: System Dictation (macOS)
--- DESCRIPTION:
--- Starts the dictation of macOS in the application in front, or ends it: the
--- item AppKit adds by itself to the Edit menu of an application.
---
--- FEATURES & RATIONALE:
--- 1. The item is found by its identifier, which AppKit names after its command
---    (« startDictation: »), never by its title, which follows the language. The
---    keyboard shortcut is the user's to choose, and can be none.
--- 2. An application without that item (one that is not made with AppKit), or
---    where it is gray because no text field has the focus, answers false.
--- 3. Every element answers within one deadline: an application that hangs must
---    not hold the key callback.
--- ==============================================================================

local M = {}

local hs = hs
local Logger = require("core.logger.engine.logger")
local Timings = require("core.timing.engine.timings")

local LOG = "gestures.dictation"

-- What AppKit names the item that starts dictation.
local ITEM_IDENTIFIER = "startDictation:"
-- The first menu of a menu bar is the Apple menu, the system's own.
local FIRST_OWN_MENU = 2 -- system-api: the place AppKit gives the first menu of an application

--- Reads one attribute; an error is an absent answer.
--- @param element userdata|table
--- @param name string
--- @return any
local function read(element, name)
	local ok, value = pcall(function()
		return element:setTimeout(Timings.sec("gestures", "dictation_menu_timeout_ms")):attributeValue(name)
	end)
	return ok and value or nil
end

--- The item that starts dictation in a menu bar.
--- @param bar userdata|table
--- @return userdata|table|nil
local function item_of(bar)
	for index, menu in ipairs(read(bar, "AXChildren") or {}) do
		local list = index >= FIRST_OWN_MENU and (read(menu, "AXChildren") or {})[1] or nil
		for _, item in ipairs(list and read(list, "AXChildren") or {}) do
			if read(item, "AXIdentifier") == ITEM_IDENTIFIER then return item end
		end
	end
	return nil
end

--- Chooses the item in the application in front.
--- @return boolean chosen
function M.start()
	local application = hs.application.frontmostApplication()
	local root = application and hs.axuielement.applicationElement(application)
	if not root then
		Logger.warn(LOG, "Dictation: the application in front cannot be read.")
		return false
	end
	local bar = read(root, "AXMenuBar")
	local item = bar and item_of(bar)
	if not item or read(item, "AXEnabled") ~= true then
		Logger.info(LOG, "Dictation: the application in front %s.", item and "takes no text here" or "has no dictation item")
		return false
	end
	local ok, pressed = pcall(item.performAction, item, "AXPress")
	return ok and pressed ~= nil and pressed ~= false
end

return M
