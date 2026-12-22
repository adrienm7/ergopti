--- _shared/core/ui/engine/tooltip/draw_throttle.lua

--- ==============================================================================
--- MODULE: Preview Draw Throttle (Shared)
--- DESCRIPTION:
--- When a requested hotstring preview is drawn, read by macOS and Linux and
--- ported by Windows (maintainer decision 2026-12-22, replacing the fixed wait of
--- 2026-12-12): the first preview at once, then at most one draw per window.
---
--- FEATURES & RATIONALE:
--- 1. At once means on the next turn, off the keyboard callback: the key that
---    asked is delivered first.
--- 2. The window runs from the last draw, not from the last key: a burst neither
---    postpones a draw nor draws twice within it, and each draw shows the newest
---    rows.
--- 3. Hiding drops the draw that waits and leaves the window running, so a
---    preview that goes and comes back within one window does not flicker.
---
--- The drivers replay _shared/tests/corpus/tooltip/draw_throttle_vectors.json.
--- ==============================================================================

local M = {}

--- How long a draw asked for now waits.
--- @param now_ms number Monotonic milliseconds.
--- @param last_draw_ms number|nil When the preview was last drawn, nil for never.
--- @param window_ms number Shortest time between two draws.
--- @return number milliseconds 0 to draw on the next turn.
function M.wait_ms(now_ms, last_draw_ms, window_ms)
	if last_draw_ms == nil then return 0 end
	return math.max(0, window_ms - (now_ms - last_draw_ms))
end

return M
