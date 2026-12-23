--- _shared/hotstrings/engine/template/draws.lua

--- ==============================================================================
--- MODULE: Hotstrings Taken From A Category
--- DESCRIPTION:
--- `{random:#category}` and `{palette:#category}` type another hotstring: this module
--- finds the hotstrings a category names among the rows of the palette, draws one, and
--- turns its output into the operation list a template renders. It also writes the
--- rows of the choice list a trigger with several results shows. The drivers own the
--- catalogue, the window and the output.
---
--- FEATURES & RATIONALE:
--- 1. One catalogue: what can be drawn is what the palette lists (palette_catalogue.lua),
---    so a hotstring that is off, runs an action or is itself a template is never drawn
---    and a draw cannot lead to another draw.
--- 2. A category is named by its id, by the name the user reads, or by a section, in any
---    letter case: a section is how the user groups their own hotstrings.
--- 3. The last hotstring drawn is remembered by its trigger, in memory: the list may
---    change between two draws, its place in it would then name another one.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Case = require("core.text.engine.unicode_case")
local SendInput = require("platform.input.send_input")
local Results = require("hotstrings.engine.template.results")

local M = {}

--- The refusal of a category that names nothing to type.
M.EMPTY = "empty_category"

--- The palette rows a category names.
--- @param entries table Rows of `palette_catalogue.build`.
--- @param records table Its records, by row id.
--- @param category string The text after the `#`.
--- @return table rows The matching rows, in the palette's order; empty when none does.
function M.matching(entries, records, category)
	local wanted, rows = Case.lower(category), {}
	for _, entry in ipairs(entries) do
		for _, name in ipairs({ entry.category, entry.category_label, records[entry.id].section or "" }) do
			if Case.lower(name) == wanted then rows[#rows + 1] = entry; break end
		end
	end
	return rows
end

--- Draws one of the rows, never the last one drawn when there is another.
--- @param compiled table The compiled draw, which remembers the last trigger.
--- @param rows table At least one row, from `matching`.
--- @param random function (min, max) -> integer, inclusive.
--- @return table row
--- @return function typed Call it once the text landed.
function M.take(compiled, rows, random)
	local last
	for index, row in ipairs(rows) do if row.trigger == compiled.last then last = index end end
	local row = rows[Results.draw(#rows, last, random)]
	return row, function() compiled.last = row.trigger end
end

--- The operations that type a hotstring's output, as `engine.render` returns them.
--- @param record table A record of the catalogue: { output, kind, repl? }.
--- @param vocabulary table Decoded send_keys.json.
--- @return table rendered { ok = true, ops, commits }
function M.rendered(record, vocabulary)
	if record.kind ~= "keys" then return { ok = true, ops = { { text = record.output } }, commits = {} } end
	local ops = {}
	for _, token in ipairs(SendInput.parse_output(record.repl or record.output, vocabulary).tokens) do
		if token.kind == "text" then ops[#ops + 1] = { text = token.value }
		else for _ = 1, token.count do ops[#ops + 1] = { key = token.id } end end
	end
	return { ok = true, ops = ops, commits = {} }
end

--- The lines of the choice list, in the written order. A result a preview refuses (an
--- empty clipboard) shows its own text: choosing it says why nothing was typed.
--- @param engine table A template engine.
--- @param compiled table An entry with several results, from `Results.compile`.
--- @param env_of function (result) -> the env of its preview.
--- @return table lines
function M.lines(engine, compiled, env_of)
	local lines = {}
	for index, result in ipairs(compiled.results) do
		lines[index] = engine.preview(result, env_of(result)) or compiled.texts[index]
	end
	return lines
end

return M
