--- _shared/tests/lua/core_text/toml_batch/rows.lua

--- ==============================================================================
--- MODULE: TOML Batch Rows
--- DESCRIPTION:
--- The row builders, the prepare step and the checks every contract of the shared
--- TOML batch writer uses. A case is a row of (label, source, updates, expected):
--- the whole document or the exact reason, never a part of either.
--- ==============================================================================

local M = {}

local pack = require("tests.lua.core_text.toml_writer.fixture").pack

-- An expected document equal to the source: the promise made to a user whose
-- setting already holds the requested value.
M.KEPT = {}
-- A source literal can lose its zero sign on some LuaJIT builds.
M.NEGATIVE_ZERO = tonumber("-0.0")

--- A row setting one value.
function M.set(section, key, value)
	return { section = section, key = key, value = value }
end

--- A row deleting one key.
function M.del(section, key)
	return { section = section, key = key, delete = true }
end

--- A row whose key is one literal segment, dots included.
function M.literal(section, key, value)
	return { section = section, key = key, value = value, literal_key = true }
end

--- Prepares a batch against in-memory bytes; a preparation never publishes.
--- @param writer table The writer under test.
--- @param source string|nil Bytes of the file; nil means it is absent.
--- @param rows table Update rows.
--- @param options table|nil path, expected (source precondition), on_error.
--- @return table result Packed return values.
function M.prepare(writer, source, rows, options)
	options = options or {}
	return pack(writer.prepare_batch(options.path or "/controlled/batch.toml", rows, {
		read_with_status = function()
			if source == nil then return nil, "absent" end
			return source, "ok"
		end,
		write = function() error("a preparation never publishes") end,
	}, options.expected, options.on_error))
end

--- Checks a table of (label, source, updates, expected document).
function M.check(helpers, writer, cases, options)
	for _, case in ipairs(cases) do
		local label, source, rows, expected = case[1], case[2], case[3], case[4]
		if expected == M.KEPT then expected = source end
		local result = M.prepare(writer, source, rows, options)
		helpers.assert_eq(result, { count = 4, true, nil, expected, { status = source and "ok" or "absent", content = source or "" } },
			label)
	end
end

--- What a refused batch answers: the reason, no candidate and no precondition.
function M.refused(reason) return { count = 4, false, reason } end

--- Runs body with one module function replaced, then restores it.
function M.with_function(owner, name, replacement, body)
	local original = owner[name]
	owner[name] = replacement(original)
	local called, detail = pcall(body)
	owner[name] = original
	if not called then error(detail, 0) end
end

return M
