--- _shared/tests/lua/core_text/toml_record_list/builders.lua

--- ==============================================================================
--- MODULE: Saved Model Record List Builders
--- DESCRIPTION:
--- Spells saved model records and runs whole saves for the contracts of this
--- folder, and checks captures and refusals by their exact bytes and texts.
--- ==============================================================================

local M = {}
local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
local Records = require("core.text.engine.toml_codec.record_list")

--- The first line of every array-of-tables record.
M.HEADER = "[[llm.models.user_models]]\n"

--- Spells one array-of-tables record whose name is the capital of its backend.
--- @param letter string Lower-case backend.
--- @param extra string|nil Further complete lines.
--- @return string
function M.block(letter, extra)
	return M.HEADER .. "backend = '" .. letter .. "'\nname = '" .. letter:upper() .. "'\n" .. (extra or "")
end

--- Spells one inline record the same way.
--- @param letter string Lower-case backend.
--- @return string
function M.cell(letter)
	return "{backend='" .. letter .. "',name='" .. letter:upper() .. "'}"
end

--- Builds a row no source ever held.
--- @param backend string
--- @param name string
--- @return table
function M.fresh(backend, name)
	return { backend = backend, name = name }
end

--- Reads the admitted rows the way a native owner does: detached, with origins.
--- @param source string
--- @return table
function M.rows_of(source)
	local capture, rows = Records.capture(source), {}
	for index, element in ipairs(capture.elements) do
		if element.valid then rows[#rows + 1] = LeafRows.clone_value(capture.rows[index]) end
	end
	return rows
end

--- Selects rows by position, detached from the originals.
--- @param rows table
--- @param positions table
--- @return table
function M.pick_list(rows, positions)
	local picked = {}
	for index, position in ipairs(positions) do picked[index] = LeafRows.clone_value(rows[position]) end
	return picked
end

--- Selects rows by position given as arguments.
--- @param rows table
--- @param ... number
--- @return table
function M.pick(rows, ...)
	return M.pick_list(rows, { ... })
end

--- Renames one row in place and returns the list, to keep cases on one line.
--- @param rows table
--- @param position number
--- @param name string
--- @return table
function M.renamed(rows, position, name)
	rows[position].name = name
	return rows
end

--- Prepares and applies one edit without acknowledging it.
--- @param source string
--- @param desired table
--- @param path string
--- @return string encoded
--- @return table operation
function M.edit(source, desired, path)
	local operation = Records.prepare(source, desired, path)
	return Records.apply(operation, source, source), operation
end

--- Runs an action while the decoder reads one text as another. The last checks
--- of this owner are there for a decoder and a line scanner that disagree.
--- @param text string Text the decoder misreads.
--- @param as string Text it decodes in its place.
--- @param action function
function M.misread(text, as, action)
	local decode = LeafRows.decode_source
	LeafRows.decode_source = function(source) return decode(source == text and as or source) end
	local okay, detail = pcall(action)
	LeafRows.decode_source = decode
	if not okay then error(detail, 0) end
end

--- Runs one complete acknowledged save.
--- @param source string
--- @param desired table
--- @param path string
--- @return string encoded
function M.save(source, desired, path)
	local encoded, operation = M.edit(source, desired, path)
	Records.acknowledge(operation, encoded)
	return encoded
end

--- Drops metatables and evidence so a capture compares as positions and bytes.
--- @param source string
--- @return table
local function physical(source)
	local capture = Records.capture(source)
	local out = { kind = capture.kind, before = source:sub(1, capture.first - 1),
		list = source:sub(capture.first, capture.last), trailing = capture.trailing, elements = {} }
	for index, element in ipairs(capture.elements) do
		local fields = {}
		for name, span in pairs(element.fields) do fields[name] = source:sub(span.first, span.last) end
		out.elements[index] = { before = source:sub(1, element.first - 1), raw = element.raw,
			span = source:sub(element.first, element.last), valid = element.valid, fields = fields }
	end
	return out
end

--- Builds the exact-refusal check of one runner.
--- @param helpers table Existing registered test helper.
--- @return function refuses
function M.refuses(helpers)
	local eq = helpers.assert_eq

	--- Requires one exact refusal; only the runtime's own position is dropped.
	--- @param message string Exact text the caller receives.
	--- @param label string What is refused.
	--- @param action function
	--- @param ... any Arguments of the action.
	return function(message, label, action, ...)
		local okay, detail = pcall(action, ...)
		eq(okay, false, label .. " must be refused")
		eq((tostring(detail):gsub("^.-%.lua:%d+: ", "")), message, label)
	end
end

--- Builds the physical-capture check of one runner.
--- @param helpers table Existing registered test helper.
--- @return function captures
function M.captures(helpers)
	local eq = helpers.assert_eq

	--- Requires a capture whose elements are the given consecutive fragments.
	--- @param source string
	--- @param expected table Kind, list bytes, and each element's bytes and fields.
	return function(source, expected)
		local actual = physical(source)
		eq(actual.kind, expected.kind, "list spelling of " .. source)
		eq(actual.before, expected.before, "bytes before the list")
		eq(actual.list, expected.list, "bytes of the list")
		eq(actual.trailing, expected.trailing, "bytes after the last element")
		eq(#actual.elements, #expected.elements, "number of physical elements")
		for index, element in ipairs(expected.elements) do
			local found = actual.elements[index]
			eq(found.before, element.before, "bytes before element " .. index)
			eq(found.raw, element.raw, "bytes of element " .. index)
			eq(found.span, element.raw, "span of element " .. index)
			eq(found.valid, element.valid, "admission of element " .. index)
			eq(found.fields, element.fields, "string tokens of element " .. index)
		end
	end
end

return M
