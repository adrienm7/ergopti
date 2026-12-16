--- core/ui/ui/tooltip/preview_requests.lua

--- ==============================================================================
--- MODULE: Preview Render Requests
--- DESCRIPTION:
--- Counts the hotstring preview renders the keyboard path has requested, so the
--- tooltip's keyDown dismissal can tell a keystroke that asked for a new preview
--- from one that did not.
---
--- FEATURES & RATIONALE:
--- 1. A keystroke that continues a word queues a render that replaces or hides
---    the rows itself. Hiding them first made the canvas flash and its watchers
---    be torn down and rebuilt on every character.
--- 2. Pure state, no Hammerspoon call: the bridge writes it from the keyboard
---    callback and the dismissal reads it from a timer.
--- ==============================================================================

local M = {}

local _serial = 0





-- =============================
-- =============================
-- ======= 1/ Public API =======
-- =============================
-- =============================

--- Records that a preview render was requested for the current buffer.
function M.note()
	_serial = _serial + 1
end

--- The number of render requests so far, compared before and after a keystroke.
--- @return integer serial
function M.serial()
	return _serial
end

return M
