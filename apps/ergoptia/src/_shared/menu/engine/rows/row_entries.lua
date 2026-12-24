--- _shared/menu/engine/rows/row_entries.lua

--- ==============================================================================
--- MODULE: Menu Row Entries
--- DESCRIPTION:
--- The stable key of a menu row drawn once per entry: one hotstring category,
--- one prompt profile, one custom symbol. A provider marks the row it draws for
--- an entry; a menu item reference (menu/engine/item_ref.lua) then names that
--- row, or a row of its submenu, as « <menu_key>/<row>@<entry> ».
---
--- FEATURES & RATIONALE:
--- 1. Only a key that survives a restart and a translation is an entry: an id or
---    a file name, never a label or a position.
--- 2. A side table with weak keys, as menu/engine/rows/row_refs.lua: the row shape
---    is closed for every tray adapter and validator.
--- 3. The key is written with the characters a reference may hold, any other
---    byte as %XX, so every key has one spelling.
--- ==============================================================================

local M = {}

local percent_encode = require("core.text.engine.utils_core").percent_encode

local entries = setmetatable({}, { __mode = "k" })

--- What separates the entry of a row from the entry of a row of its submenu.
M.SEPARATOR = "/"

--- Marks a row as the one drawn for an entry.
--- @param row table|nil A provider row.
--- @param key string The entry's stable key.
--- @param switch boolean|nil True for a row a click switches on or off. Its tick
---   does not say so: macOS draws an unticked row without one.
--- @return table|nil row The same row.
function M.mark(row, key, switch)
	assert(type(key) == "string" and key ~= "", "a menu row entry needs its stable key")
	if type(row) == "table" then
		-- A reference has no « ~ », which percent-encoding leaves as it is.
		key = percent_encode(key):gsub("~", "%%7E")
		entries[row] = { key = key, switch = switch == true }
	end
	return row
end

--- Marks the row that switches an entry on or off.
--- @param row table|nil A provider row.
--- @param key string The entry's stable key.
--- @return table|nil row The same row.
function M.switch(row, key) return M.mark(row, key, true) end

--- The entry a row was drawn for.
--- @param row table
--- @return string|nil key As a reference spells it.
function M.of(row) return entries[row] and entries[row].key end

--- Whether a click on the entry's row switches it on or off.
--- @param row table
--- @return boolean
function M.is_switch(row) return entries[row] ~= nil and entries[row].switch end

--- Gives a row rebuilt from another one the same entry.
--- @param target table
--- @param source table
function M.carry(target, source) entries[target] = entries[source] end

return M
