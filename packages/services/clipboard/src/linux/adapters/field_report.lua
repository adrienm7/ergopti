--- clipboard/adapters/field_report.lua

--- ==============================================================================
--- MODULE: What the Focused Field Took of a Paste (Linux)
--- DESCRIPTION:
--- Where the clipboard owner cannot say when an application read the text
--- (GNOME's Wayland, a refused owner), asks the accessibility focus watcher
--- instead: the field's caret jumps over the pasted characters
--- (platform/focus/atspi/paste_watch.lua). It answers as the owner's report does
--- (paste_report.lua), so a paste waits the same way for both.
--- ==============================================================================

local M = {}

local Utf8 = require("core.lifecycle.engine.compat.utf8")

-- The daemon's focus watcher; nil in a process that has none.
local _watch = nil

--- Lends the daemon's focus watcher; nil takes it back.
--- @param watch table|nil { announce_paste, paste_taken } of atspi_focus_watch.
--- @return table|nil watch The same.
function M.attach(watch)
	_watch = watch
	return watch
end

--- A report of the paste of `text`, or nil when no watcher runs or the text has
--- no length to compare.
--- @param text string
--- @return table|nil report { announce, taken, close, inserted }
function M.open(text)
	local watch = _watch
	local length = Utf8.len(text)
	if not watch or not length or length == 0 then return nil end
	local announced = false
	return {
		-- The text is in the field when the caret has moved: nothing is left to read.
		inserted = true,
		--- Called right before the paste chord.
		announce = function() announced = watch.announce_paste(length) end,
		taken = function() return announced and watch.paste_taken() and { M.TAKEN } or {} end,
		close = function() announced = false end,
	}
end

--- The format name a field's report gives.
M.TAKEN = "UTF8_STRING"

return M
