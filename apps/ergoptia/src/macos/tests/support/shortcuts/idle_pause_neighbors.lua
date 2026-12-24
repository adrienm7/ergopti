--- tests/support/shortcuts/idle_pause_neighbors.lua

--- ==============================================================================
--- MODULE: Idle Pause Neighbors
--- DESCRIPTION:
--- The global pause also asks the WPM views, the tooltip and the metrics engine.
--- A test about another pause owner installs them idle, so only its own subject
--- can delay or refuse the pause.
--- ==============================================================================

local M = {}

--- Installs the idle doubles in package.loaded; the caller's stub scope restores them.
function M.install()
	for _, module_name in ipairs({ "metrics.ui.wpm.menubar", "metrics.ui.wpm.widget" }) do
		package.loaded[module_name] = {
			is_running = function() return false end,
			stop = function() return true end,
			resume_after_pause = function() return true end,
		}
	end
	package.loaded["core.ui.ui.tooltip"] = { hide_forced = function() return true end }
	package.loaded["metrics.engine"] = {
		resync_context = function() return true end,
		log_shortcut = function() return true end,
	}
end

return M
