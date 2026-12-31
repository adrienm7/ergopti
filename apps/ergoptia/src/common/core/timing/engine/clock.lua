--- common/core/timing/engine/clock.lua

--- ==============================================================================
--- MODULE: Clock Text (Shared)
--- DESCRIPTION:
--- Writes an instant as text on macOS and Linux, so a module outside core reads
--- no clock of its own.
--- ==============================================================================

local M = {}

--- An instant in a given format.
--- @param format string As os.date takes it; a leading "!" gives UTC.
--- @param now number|nil Epoch seconds; the present without one.
--- @return string
function M.text(format, now)
	return tostring(os.date(format, now or os.time()))
end

return M
