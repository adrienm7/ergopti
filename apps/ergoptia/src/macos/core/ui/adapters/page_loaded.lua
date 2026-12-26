--- core/ui/adapters/page_loaded.lua

--- ==============================================================================
--- MODULE: Page Loaded Without Its Event
--- DESCRIPTION:
--- Tells a window that its page can run its own functions, when neither the
--- navigation event nor the page's « ready » message has come yet.
---
--- FEATURES & RATIONALE:
--- 1. A delay alone proves nothing: on a busy first start a page took three
---    seconds to load. What a window sent after a fixed second went to a blank
---    view and was lost, so it kept its default title for the whole install.
--- 2. The page answers: the window asks whether one of its own functions exists,
---    and asks again until it does or the window stops waiting.
--- ==============================================================================

local M = {}

--- Runs `on_loaded` once the page defines one of its own functions.
--- @param view table|userdata Exact native WebView being loaded.
--- @param opts table {
---   name = string, a function the page's script defines,
---   seconds = number, before each question,
---   label = string, the deferred work's label,
---   waiting = fn() -> boolean, true while the page is still awaited,
---   on_loaded = fn(), called with the page able to run its functions,
---   on_refused = fn(category), called when the native view takes no question }
--- @return boolean|any scheduled What the timer owner answered for the first question.
function M.follow(view, opts)
	return require("core.timing.engine.deferred_work").after(opts.seconds, function()
		if not opts.waiting() then return end
		local ok, result = pcall(function()
			return view:evaluateJavaScript("typeof " .. opts.name, function(answer)
				if not opts.waiting() then return end
				if answer == "function" then opts.on_loaded() else M.follow(view, opts) end
			end)
		end)
		if ok and result == view then return end
		opts.on_refused(ok and "submission refused" or "submission raised")
		M.follow(view, opts)
	end, opts.label)
end

return M
