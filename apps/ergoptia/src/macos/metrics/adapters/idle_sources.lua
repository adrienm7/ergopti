--- metrics/adapters/idle_sources.lua

--- ==============================================================================
--- MODULE: Presence Sources (macOS)
--- DESCRIPTION:
--- Tells the shared rule (presence.lua) when the keyboard or a pointer was last
--- used and whether an application keeps the screen on, and hands its verdict to
--- the context tracker, which stops and resumes the time of the application in
--- front.
---
--- FEATURES & RATIONALE:
--- 1. macOS keeps the instant of the last input itself: no event is watched.
--- 2. A video is known by the assertion every player and browser takes so that
---    the screen stays on.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Presence = require("metrics.engine.system.presence")
local SystemInfo = require("platform.system.info")

local LOG = "metrics.idle_sources"

--- The assertions that keep the screen on; the second is the older name, still in use.
local SCREEN_ASSERTIONS = { PreventUserIdleDisplaySleep = true, NoDisplaySleepAssertion = true }

local _presence = nil

--- Whether an application keeps the screen on, as a video does.
--- @return boolean
function M.display_held()
	local answered, by_process = pcall(hs.caffeinate.currentAssertions)
	if not answered or type(by_process) ~= "table" then
		Logger.warn(LOG, "macOS did not say whether the screen is kept on: %s.", tostring(by_process))
		return false
	end
	for _, assertions in pairs(by_process) do
		for _, assertion in pairs(type(assertions) == "table" and assertions or {}) do
			if type(assertion) == "table" and SCREEN_ASSERTIONS[assertion.AssertType]
				and assertion.AssertLevel ~= 0 then return true end
		end
	end
	return false
end

--- Somebody is there: a run begins.
function M.start()
	_presence = Presence.here(math.floor(hs.timer.absoluteTime() / 1000000))
end

--- One look at the last input.
--- @param idle_minutes integer The pause the user chose, 0 for never.
--- @param on_absence function (boolean, integer) Told when nobody is there any more, then when somebody is, and the
---   monotonic milliseconds of that look.
function M.look(idle_minutes, on_absence)
	if not _presence then M.start() end
	local now = math.floor(hs.timer.absoluteTime() / 1000000)
	-- A Mac that does not say when it was last used counts as used: no time is lost for an unread value.
	Presence.note_input(_presence, now, math.floor((SystemInfo.input_idle_seconds() or 0) * 1000))
	local shown = Presence.must_ask(_presence, now, idle_minutes) and M.display_held()
	if not Presence.settle(_presence, now, idle_minutes, shown) then return end
	Logger.debug(LOG, _presence.away and "Nobody uses the computer; the time stops." or "Somebody is back; the time goes on.")
	on_absence(_presence.away, now)
end

return M
