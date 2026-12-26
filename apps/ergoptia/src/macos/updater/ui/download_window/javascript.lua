--- updater/ui/download_window/javascript.lua

--- ==============================================================================
--- MODULE: Download Window JavaScript Execution Boundary
--- DESCRIPTION:
--- Makes native submission and asynchronous script failures visible without
--- exposing payloads. Each operation owns its bounded diagnostic context.
--- ==============================================================================

local M = {}
local WebviewResult = require("core.ui.adapters.webview_result")

local Logger = require("core.logger.engine.logger")
local LOG = "download_window.javascript"

--- Creates diagnostic ownership for one progress-window operation.
--- @param session integer Positive operation identifier.
--- @param kind string Stable kind identifier, never user-provided content.
--- @return table context Explicit operation-owned diagnostic state.
function M.new_context(session, kind)
	assert(type(session) == "number" and session > 0 and session < math.huge
		and session % 1 == 0, "JavaScript diagnostics require a positive integer session")
	assert(type(kind) == "string" and kind:match("^[a-z][a-z0-9_]*$"),
		"JavaScript diagnostics require a stable kind identifier")
	return { session = session, kind = kind, reported = {} }
end

--- Revokes diagnostics before an operation is hidden or replaced.
--- @param context table State returned by new_context for the retiring operation.
function M.retire(context)
	assert(type(context) == "table" and type(context.reported) == "table",
		"JavaScript retirement requires an operation diagnostic context")
	context.retired = true
end

--- Reports each failure category once per operation, before returning control.
--- @param context table Operation-owned diagnostic state.
--- @param category string Fixed internal failure category.
local function report(context, category)
	if context.retired or context.reported[category] then return end
	context.reported[category] = true
	-- Native errors may echo script literals; neither their messages nor the
	-- submitted JavaScript belong in diagnostic logs
	Logger.error(LOG, "JavaScript %s (session=%d, kind=%s); repeats suppressed for this operation.",
		category, context.session, context.kind)
end

--- Submits one script and observes its independently delivered execution result.
--- @param view table|userdata Exact native WebView receiving the script.
--- @param code string JavaScript payload, never logged.
--- @param context table State returned by new_context for the owning operation.
--- @return boolean submitted True only when native submission returned the exact view.
function M.execute(view, code, context)
	assert(type(code) == "string", "JavaScript execution requires a string payload")
	assert(type(context) == "table" and type(context.reported) == "table",
		"JavaScript execution requires an operation diagnostic context")
	if context.retired then return false end
	local ok, result = pcall(function()
		return view:evaluateJavaScript(code, function(_, script_error)
			if WebviewResult.is_error(script_error) then report(context, "execution failed") end
		end)
	end)
	if not ok then
		report(context, "submission raised")
		return false
	end
	if result == nil or result ~= view then
		report(context, "submission refused")
		return false
	end
	return not context.retired
end

--- Runs `on_loaded` once the page defines one of its own functions, for a page
--- whose navigation event has not come. A delay alone proves nothing: on a busy
--- first start the page took three seconds, and what one second had sent to the
--- blank view was lost, so the window kept its default title and no step.
--- @param view table|userdata Exact native WebView being loaded.
--- @param name string A function the page's script defines.
--- @param context table State returned by new_context for the owning operation.
--- @param waiting function Returns true while the page is still awaited.
--- @param on_loaded function Called once, with the page able to run its functions.
function M.when_loaded(view, name, context, waiting, on_loaded)
	local function ask_later() M.when_loaded(view, name, context, waiting, on_loaded) end
	local delay = require("core.timing.engine.timings").sec("ui", "download_window_flush_safety_ms")
	require("core.timing.engine.deferred_work").after(delay, function()
		if not waiting() then return end
		local ok, result = pcall(function()
			return view:evaluateJavaScript("typeof " .. name, function(answer)
				if not waiting() then return end
				if answer == "function" then on_loaded() else ask_later() end
			end)
		end)
		if ok and result == view then return end
		report(context, ok and "submission refused" or "submission raised")
		ask_later()
	end, "download_window.ready_fallback")
end

return M
