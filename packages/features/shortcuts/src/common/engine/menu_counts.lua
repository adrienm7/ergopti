--- _shared/shortcuts/engine/menu_counts.lua

--- ==============================================================================
--- MODULE: Shortcuts Menu Counts (Shared)
--- DESCRIPTION:
--- The counts the Shortcuts submenus show in parentheses, « caption (n) »
--- (caption_count_policy, maintainer 2026-12-21), that macOS and Linux read the
--- same way; Windows counts the same rows in its own menu.
--- ==============================================================================

local M = {}

--- How many of the personal file's parts are switched on.
--- @return number count 0 while no personal file registered a part.
function M.personal_parts()
	local Personal, count = require("shortcuts.engine.personal_features"), 0
	for _, part in ipairs(Personal.is_initialised() and Personal.rows() or {}) do
		if part.checked == true then count = count + 1 end
	end
	return count
end

--- How many presets « Anti-veille » lists, the user's own included.
--- @return number count
function M.awake_preset_count()
	return #require("shortcuts.engine.actions.auto_click").preset_rows()
end

--- How many entries an extension's admitted menu rows hold, separators and
--- greyed rows aside; never its raw items, which the admission may drop.
--- @param rows table|nil The admitted rows of one extension.
--- @return number count
function M.extension_entries(rows)
	local count = 0
	for _, row in ipairs(type(rows) == "table" and rows or {}) do
		if row.separator ~= true and row.disabled ~= true then count = count + 1 end
	end
	return count
end

return M
