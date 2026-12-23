--- core/ui/ui/tooltip/prewarm.lua

--- ==============================================================================
--- MODULE: Preview Prewarm (Linux)
--- DESCRIPTION:
--- Does the first preview's one-time work ahead of it. Pango finds and opens its
--- fonts, then GTK loads its theme and creates the window: about 14 and 38 ms,
--- against less than 1 ms for a later draw, and the first preview comes in the
--- middle of a word, on the loop that reads the keyboard.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is shown. The rows are painted off screen and the window is
---    created unmapped: it appears with its first preview, as before. The
---    preview, the renderer's owner, supplies both steps.
--- 2. One step per turn, and only while the keyboard is quiet, so no key waits
---    for more than a step begun before it.
--- 3. Never needed: a preview asked for meanwhile, or after a failed step, does
---    the remaining work itself.
--- ==============================================================================

local M = {}

--- What the prewarm measures and paints off screen: a label, a glyph and a text,
--- so Pango opens the main font and its symbol fallback.
M.ROWS = { { text = "Aa", label = "a", glyph = "✎" } }

local InputActivity = require("core.events.input_activity")
local Logger = require("core.logger.engine.shim")
local Scheduler = require("core.events.timer_scheduler")
local Timings = require("core.timing.engine.timings")

local LOG = "core.ui.ui.tooltip.prewarm"

-- Between two steps: the preview's own draw window, a few turns of the loop.
local STEP_SEC = Timings.sec("tooltip", "preview_render_throttle_ms")
-- Before asking again whether the keyboard is quiet.
local RETRY_SEC = Timings.sec("debounce", "config_folder_idle_ms")

--- Starts the work on a later turn of the loop.
--- @param steps table Array of zero-argument functions, in order.
function M.start(steps)
	local index = 1
	local function run_next()
		if not InputActivity.config_folder_quiet() then
			Scheduler.after(RETRY_SEC, run_next)
			return
		end
		local ok, failure = pcall(steps[index])
		if not ok then
			Logger.warn(LOG, "Preview prewarm stopped: %s; the first preview does this work itself.", tostring(failure))
			return
		end
		index = index + 1
		if steps[index] then
			Scheduler.after(STEP_SEC, run_next)
		else
			Logger.debug(LOG, "Preview fonts and window are ready.")
		end
	end
	Scheduler.after(0, run_next)
end

return M
