--- _shared/keyboard/engine/runtime_install_names.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Progress Names (shared)
--- DESCRIPTION:
--- The event kinds and failure reasons of the remap engine install progress,
--- held once (structure plan, Rule A). The reasons also name the translated
--- texts karabiner.install_progress.<reason>. Only macOS installs the remap
--- engine today. An unknown name raises instead of reading as nil.
--- ==============================================================================

local M = {}

--- Raises on a name the table does not hold: a typo would otherwise compare
--- against nil and never match.
--- @param kind string What the table names, for the error.
--- @param values table Name to value.
--- @return table The same table, closed.
local function closed(kind, values)
	return setmetatable(values, {
		__index = function(_, name) error("unknown remap install " .. kind .. " " .. tostring(name), 2) end,
		__newindex = function(_, name) error("the remap install " .. kind .. " names are fixed: " .. tostring(name), 2) end,
	})
end

--- The kinds of event the progress observers receive.
M.EVENT = closed("event", {
	STEP = "step",
	-- One action inside a step (the administrator password, the file copy, …).
	NOTE = "note",
	DONE = "done",
	FAILED = "failed",
	CANCELLED = "cancelled",
	RELEASED = "released",
})

--- The reasons an approval watch ends without the approval.
M.APPROVAL_REASON = closed("approval reason", {
	TIMEOUT = "approval_timeout",
	STOPPED = "approval_watch_stopped",
})

return M
