--- _shared/tests/lua/core_text/toml_leaf_rows/leaf_rows_support.lua

--- ==============================================================================
--- MODULE: TOML Leaf Rows Contract Support
--- DESCRIPTION:
--- Builds the operations, and the checks of rows, refusals and file bytes, that
--- the leaf-row contracts of this folder share.
--- ==============================================================================

local M = {}

--- One operation that sets a leaf.
--- @param value any Desired value.
--- @param ... string Path segments.
--- @return table operation
function M.set(value, ...) return { path = { ... }, value = value } end

--- One operation that deletes a leaf.
--- @param ... string Path segments.
--- @return table operation
function M.delete(...) return { path = { ... }, delete = true } end

--- Builds the checks on the modules the running suite has loaded.
--- @param helpers table Driver test helpers.
--- @return table tools
function M.new(helpers)
	local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
	local Writer = require("core.text.engine.toml_codec.writer")
	local tools = { LeafRows = LeafRows, set = M.set, delete = M.delete }

	--- Asserts a refusal by its exact message, without the source position.
	--- @param reason string Expected message.
	--- @param label string What is promised.
	--- @param fn function Refused call, given the remaining arguments.
	function tools.refuses(reason, label, fn, ...)
		local ok, detail = pcall(fn, ...)
		helpers.assert_eq(ok, false, label .. " is refused")
		helpers.assert_eq((tostring(detail):gsub("^.-:%d+: ", "")), reason, label)
	end

	--- Plans operations and renders each row as one comparable line.
	--- @param source string Exact source bytes.
	--- @param operations table Leaf operations.
	--- @return table lines `[section] key = literal` or `[section] key deleted`.
	--- @return table rows Prepared rows.
	function tools.planned(source, operations)
		local rows = LeafRows.prepare(source, operations)
		local lines = {}
		for index, row in ipairs(rows) do
			local literal = LeafRows.publication_literal(row, source)
			if row.delete then
				helpers.assert_nil(row.value, "a deletion row carries no value")
				helpers.assert_nil(literal, "a deletion row has no literal")
			end
			lines[index] = "[" .. row.section .. "] " .. row.key
				.. (row.delete and " deleted" or " = " .. tostring(literal))
		end
		return lines, rows
	end

	--- Prepares rows through the batch writer.
	--- @param source string Exact source bytes.
	--- @param rows table Prepared rows.
	--- @return boolean ok
	--- @return string|nil detail
	--- @return string|nil candidate Exact resulting bytes.
	function tools.batch(source, rows)
		return Writer.prepare_batch("/virtual/leaf_rows_edges.toml", rows,
			{ read_with_status = function() return source, "ok" end })
	end

	--- Applies accepted operations through the batch writer.
	--- @param source string Exact source bytes.
	--- @param operations table Leaf operations.
	--- @return string candidate Exact resulting bytes.
	function tools.written(source, operations)
		local ok, detail, candidate = tools.batch(source, LeafRows.prepare(source, operations))
		helpers.assert_eq(ok, true, tostring(detail))
		return candidate
	end

	return tools
end

return M
