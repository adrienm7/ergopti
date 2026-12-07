--- diagnostics/adapters/progress_banner.lua

--- ==============================================================================
--- MODULE: Timed Test Progress Banner (Hammerspoon)
--- DESCRIPTION:
--- The on-screen line a timed Debug test shows while it runs (« About 26 s
--- left »): an hs.alert banner, the transient notice the keep-awake banner
--- already uses. A banner is drawn above every window without becoming the
--- key window, so the keys the person types during the key accounting check
--- keep going to their own application.
---
--- FEATURES & RATIONALE:
--- 1. One banner at a time: each new line closes the previous one by its own
---    handle. A Hammerspoon build that returns no handle leaves only the
---    screen-wide close, as for the keep-awake banner, and only while a
---    banner of this module is up.
--- 2. The banner has no accessibility element, so its first line is spoken
---    once through the system announcement; the later ones are not, so a
---    screen reader is not interrupted every second while the person types.
--- 3. Each owner of a held line draws its own banner (M.new): the game chat
---    badge (platform/system/game_chat_ports.lua) is the same banner, so the
---    keys keep reaching the game while it is up, and closing one owner's line
---    never takes another's.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "progress_banner"

--- Closes one banner.
--- @param id any Its handle, or nil.
local function close_banner(id)
	if id ~= nil then
		pcall(hs.alert.closeSpecific, id, 0)
	else
		pcall(hs.alert.closeAll, 0)
	end
end

--- One banner owner: one line on screen at a time.
--- @return table banner { show = function(text) -> boolean, close = function() }
function M.new()
	-- The banner on screen (its handle, nil on a build that returns none),
	-- whether one is up, and whether its first line was announced.
	local alert_id, shown, announced = nil, false, false
	local banner = {}

	--- Closes this owner's banner, if one is up.
	function banner.close()
		local id, was_shown = alert_id, shown
		alert_id, shown, announced = nil, false, false
		if was_shown then close_banner(id) end
	end

	--- Shows one line in place of this owner's previous one.
	--- @param text string The localized line.
	--- @return boolean shown
	function banner.show(text)
		assert(type(text) == "string" and text ~= "", "progress banner: no text")
		-- Closed first: without a handle the screen-wide close would take the new line too.
		if shown then close_banner(alert_id) end
		alert_id, shown = nil, false
		-- Up until the next line replaces it; the caller closes the last one.
		local ok, id = pcall(hs.alert.show, text, math.huge)
		if not ok then
			Logger.error(LOG, "The banner could not be drawn: %s", tostring(id))
			return false
		end
		alert_id, shown = id, true
		if not announced then
			announced = true
			require("core.ui.adapters.system_accessibility").announce_event(text)
		end
		return true
	end

	return banner
end

-- The timed Debug tests' banner.
local _progress = M.new()

--- Closes the timed test banner, if one is up.
function M.close()
	_progress.close()
end

--- Shows one progress line in place of the previous one.
--- @param text string The localized line.
--- @return boolean shown
function M.show(text)
	return _progress.show(text)
end

return M
