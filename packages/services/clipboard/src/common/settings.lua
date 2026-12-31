--- common/clipboard/engine/settings.lua

--- ==============================================================================
--- MODULE: Clipboard History Settings (Shared)
--- DESCRIPTION:
--- Turns the settings of the clipboard section into what the keeping rules read
--- (history.lua), and says in one line how much room the history takes, on macOS
--- and Linux. The Windows twin is in clipboard/engine/history.ahk.
---
--- FEATURES & RATIONALE:
--- 1. One table names each key once: a new limit is one line here.
--- 2. A driver gives its own reader of a key, so nothing here knows a file.
--- ==============================================================================

local M = {}

local Keys = require("settings._generated.keys").KEY
local Timings = require("core.timing.engine.timings")

local MEGABYTE = Timings.count("adapters", "clipboard_history_megabyte")
-- The most bytes one character takes in UTF-8.
local LONGEST_CHARACTER = 4

-- What the rules call each setting, and what one unit of the setting weighs.
local NAMES = {
	{ "days", Keys.CLIPBOARD_DAYS },
	{ "most", Keys.CLIPBOARD_MOST },
	{ "longest", Keys.CLIPBOARD_LONGEST },
	{ "heaviest", Keys.CLIPBOARD_HEAVIEST },
	{ "codeMinutes", Keys.CLIPBOARD_CODE_MINUTES },
	{ "sensitiveMinutes", Keys.CLIPBOARD_SENSITIVE_MINUTES },
	{ "private", Keys.CLIPBOARD_PRIVATE_WINDOWS },
	{ "pictures", Keys.CLIPBOARD_PICTURES_ENABLED },
	{ "pictureCount", Keys.CLIPBOARD_PICTURES_MOST },
	{ "pictureDays", Keys.CLIPBOARD_PICTURES_DAYS },
	{ "pictureSize", Keys.CLIPBOARD_PICTURE_MEGABYTES, MEGABYTE },
	{ "pictureTotal", Keys.CLIPBOARD_PICTURES_MEGABYTES, MEGABYTE },
}

--- Reads what the user chose.
--- @param read function (key) -> value of the configuration, its default when unset.
--- @return boolean enabled Whether the history records.
--- @return table settings What history.lua reads.
--- @return boolean clean Whether a link is pasted without its trackers.
function M.read(read)
	if type(read) ~= "function" then error("The clipboard settings need a reader.", 2) end
	local settings = {}
	for _, name in ipairs(NAMES) do
		local value = read(name[2])
		if value == nil then error("The clipboard setting " .. name[2] .. " has no value.", 2) end
		settings[name[1]] = name[3] and value * name[3] or value
	end
	return read(Keys.CLIPBOARD_HISTORY_ENABLED) == true, settings, read(Keys.CLIPBOARD_CLEAN_LINKS) == true
end

--- The most bytes a text the user lets in takes.
--- @param longest integer Its most characters.
--- @return integer
function M.text_bytes(longest) return longest * LONGEST_CHARACTER end

--- A whole number with its thousands apart, as the menu's choices write it.
local function grouped(value)
	local text, times = string.format("%d", value), nil
	repeat text, times = text:gsub("^(%d+)(%d%d%d)", "%1\226\128\175%2") until times == 0
	return text
end

--- The line of the menu that says what the history holds.
--- @param usage table See service.lua `usage`.
--- @param translate function (key, ...) -> text, filling {1}, {2}, {3}.
--- @return string
function M.usage_text(usage, translate)
	return translate("menu.clipboard_history.usage", grouped(usage.count), grouped(usage.letters),
		grouped(math.ceil(usage.bytes / MEGABYTE)))
end

return M
