--- _shared/core/text/engine/toml_codec/line_edits.lua

--- ==============================================================================
--- MODULE: TOML Line Edits (shared)
--- DESCRIPTION:
--- Rebuilds a document from the edits a batch planned on its physical lines: the
--- lines it replaces or removes, the lines it adds below one, and the tables the
--- file does not hold yet. Every other line keeps its exact bytes and ending.
---
--- FEATURES & RATIONALE:
--- 1. New tables go to the end of the file, unless a list another owner edits
---    ends it: the bytes up to the next header belong to that list's last record,
---    so a table appended there would change it. They then go above the list and
---    the comment lines that introduce it.
--- 2. The planner decides what to write and spells it; this module only places it.
--- ==============================================================================

local M = {}

local Bom = require("core.text.engine.toml_codec.bom")

--- Whether a header names a table path or one below it.
--- @param segments table Decoded header segments.
--- @param path table Decoded table path.
--- @return boolean
local function names(segments, path)
	for index, segment in ipairs(path) do
		if segments[index] ~= segment then return false end
	end
	return true
end

--- Finds the line above which a list that ends the document starts, with the
--- comment lines right above it.
--- @param scan table Record scanner result of the document.
--- @param path table|nil Decoded path of the list.
--- @return number|nil index Nil when another table, or no header, ends the document.
local function last_list_start(scan, path)
	local start = nil
	for _, header in ipairs(path and scan.headers or {}) do
		-- A header no path can be read from is another table.
		if header.segments and names(header.segments, path) then start = start or header.index else start = nil end
	end
	if not start then return nil end
	-- A line of a value may look like a comment: only lines below it are one.
	local held = 0
	for _, record in ipairs(scan.records) do
		if record.last < start then held = record.last end
	end
	while start - 1 > held and scan.lines[start - 1].text:find("^[ \t]*#") do start = start - 1 end
	return start
end

--- Renders new tables, one blank line above each.
--- @param tables table Array of `{ section, rows }`.
--- @param eol string Line break of each added line.
--- @return string text
local function render_tables(tables, eol)
	local parts = {}
	for _, entry in ipairs(tables) do
		parts[#parts + 1] = eol .. "[" .. entry.section .. "]" .. eol .. table.concat(entry.rows)
	end
	return table.concat(parts)
end

--- Applies planned edits to a scanned document.
--- @param scan table Record scanner result of the document.
--- @param edits table `replaced` (line index to its new bytes), `removed` (line
---   index to true), `added` (line index to the complete lines below it),
---   `tables` (array of `{ section, rows }`, rows being complete lines) and
---   `eol` (line break of the added lines),
---   `list_path` (decoded path of a list whose records must keep their bytes, or nil).
--- @return string document
function M.apply(scan, edits)
	local tables = render_tables(edits.tables, edits.eol)
	local above = tables ~= "" and last_list_start(scan, edits.list_path) or nil
	local out = {}
	for index, line in ipairs(scan.lines) do
		local text = line.text
		if index == above then
			-- The first line keeps its byte order mark in front of the document.
			local bare = index == 1 and Bom.strip_prefix(text) or text
			local joined = index == 1 or scan.lines[index - 1].text:find("^[ \t]*$") ~= nil
			out[#out + 1] = text:sub(1, #text - #bare) .. tables:sub(joined and #edits.eol + 1 or 1) .. edits.eol
			text = bare
		end
		if edits.replaced[index] then out[#out + 1] = edits.replaced[index]
		elseif not edits.removed[index] then out[#out + 1] = text .. line.eol end
		if edits.added[index] then
			if line.eol == "" then out[#out + 1] = edits.eol end
			out[#out + 1] = table.concat(edits.added[index])
		end
	end
	if not above then out[#out + 1] = tables end
	return table.concat(out)
end

return M
