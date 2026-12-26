--- _shared/tests/lua/hotstrings/editor/drafts_file.lua

--- ==============================================================================
--- MODULE: Drafts File of the Hotstring Editor (Test Support)
--- DESCRIPTION:
--- Writes and reads the editor's drafts file as its page does, for the tests of
--- the drivers that keep the drafts of a refused save.
--- ==============================================================================

local Json = require("core.text.engine.json")

local M = {}

--- A draft of one hotstring.
--- @param at string When it was typed.
--- @param output string Its replacement.
--- @return table
function M.draft(at, output)
	return { at = at, section = "a", entry = { trigger = "", output = output } }
end

--- The text of a drafts file.
--- @param drafts table[]
--- @return string
function M.store(drafts)
	return Json.encode({ version = 1, drafts = Json.array(drafts), versions = {} })
end

--- The replacements a drafts file holds, sorted.
--- @param text string
--- @return string[]
function M.outputs(text)
	local found = {}
	for _, item in ipairs(Json.decode(text).drafts) do found[#found + 1] = item.entry.output end
	table.sort(found)
	return found
end

return M
