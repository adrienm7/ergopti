--- core/ui/adapters/first_paint.lua

--- ==============================================================================
--- MODULE: First Paint of a Page Window (macOS)
--- DESCRIPTION:
--- Keeps a page's window transparent until its page is drawn, on a dark Mac. A
--- Hammerspoon web view has a white window and a white page until then, whatever
--- the page's colour, and offers no way to choose another: every dark window
--- opened with a white flash.
---
--- FEATURES & RATIONALE:
--- 1. Only the dark appearance needs it: a light page is white too, so its
---    window shows at once, as before.
--- 2. It never keeps a window away: a page still loading after the limit, or a
---    view that does not answer, is shown as it is.
--- 3. The title bar needs nothing: AppKit draws it in the system's appearance.
--- ==============================================================================

local M = {}

local DeferredWork = require("core.timing.engine.deferred_work")
local Logger = require("core.logger.engine.logger")

local LOG = "core.ui.adapters.first_paint"

--- Shows the window as it is. A closed view refuses, which needs no word.
--- @param wv table The hs.webview window.
local function reveal(wv)
	pcall(function() wv:alpha(1) end)
end

--- Asks again until the page has loaded, then leaves it one turn to be drawn.
--- @param wv table The hs.webview window.
--- @param pace table { poll, limit } in seconds.
--- @param waited number The seconds waited so far.
local function await_page(wv, pace, waited)
	local asked, loading = pcall(function() return wv:loading() end)
	local done = not asked or loading ~= true or waited >= pace.limit
	local committed = DeferredWork.after(pace.poll, function()
		if done then reveal(wv) else await_page(wv, pace, waited + pace.poll) end
	end, "webview first paint")
	if not committed then reveal(wv) end
end

--- Hides the window until its page is drawn, when that page is dark. Called
--- while the window is built, before its page is given and before it shows.
--- A flash is no reason to lose the window: a refusal is logged, never raised.
--- @param wv table The hs.webview window.
--- @return boolean held Whether the window waits for its page.
function M.hold(wv)
	if hs.host.interfaceStyle() ~= "Dark" then return false end
	local held, refusal = pcall(function()
		local Timings = require("core.timing.engine.timings")
		local pace = { poll = Timings.sec("ui", "first_paint_poll_ms"), limit = Timings.sec("ui", "first_paint_limit_ms") }
		wv:alpha(0)
		-- The page is given later in this same turn: the first question comes after.
		assert(DeferredWork.after(pace.poll, function() await_page(wv, pace, pace.poll) end, "webview first paint"),
			"the wait was refused")
	end)
	if held then return true end
	Logger.warn(LOG, "A dark window shows before its page: %s.", tostring(refusal))
	reveal(wv)
	return false
end

return M
