--- tests/unit/hotstrings/engine/expander/owners/test_personal_info_fields_reports.lua

--- ==============================================================================
--- MODULE: Personal-Info Classification, What It Reports
--- DESCRIPTION:
--- A declaration that cannot be trusted masks from the very first question, and
--- the log says which failure it was.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.personal_info_fields"
local LOG = "hotstrings.engine.catalogue.personal_info_fields"
local VALID = '[policy]\nmask_char = "*"\nreveal_head = 1\nreveal_tail = 1\nmin_length_to_reveal = 4\n'
	.. 'preserve_separators = true\n[fields.city]\nmasked = false\n'

local function with_fields(body, answer, callback)
	local path = os.tmpname()
	local handle = assert(io.open(path, "w"))
	handle:write(body)
	handle:close()
	local lines = {}
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.fs.engine.paths",
		"core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(tag, format, ...) lines[#lines + 1] = { level, tag, format:format(...) } end
		end })
		package.loaded["core.fs.engine.paths"] = { shared = function() return answer or path end }
		callback(require(NAME), lines, path)
	end)
	os.remove(path)
	if not ok then error(detail, 0) end
end

helpers.describe("personal-info classification: reports", function()
	local cases = {
		{ "an unresolved path", VALID, "", "Cannot resolve the shared field declaration" },
		{ "an absent file", VALID, "/nonexistent/fields.toml", "Cannot open '/nonexistent/fields.toml'" },
		{ "no policy", "[fields.city]\nmasked = false\n", nil, "(malformed)" },
		{ "a broken file", "[policy\n", nil, "Could not parse" },
		{ "an unsafe policy", (VALID:gsub("reveal_head = 1", "reveal_head = 9")), nil,
			"invalid at 'reveal_window'" },
	}
	for _, case in ipairs(cases) do
		helpers.it("masks from the first question and names " .. case[1], function()
			with_fields(case[2], case[3], function(Fields, lines)
				helpers.assert_eq(Fields.is_masked("city"), true)
				helpers.assert_eq(#lines, 1)
				helpers.assert_eq({ lines[1][1], lines[1][2] }, { "error", LOG })
				helpers.assert_contains(lines[1][3], case[4])
			end)
		end)
	end

	helpers.it("gives the parser's own message when decoding raises", function()
		helpers.with_fresh_modules({ "core.text.engine.toml.codec" }, function()
			package.loaded["core.text.engine.toml.codec"] = { decode = function() error("bad line 3", 0) end }
			with_fields(VALID, nil, function(Fields, lines)
				Fields.is_masked("city")
				helpers.assert_contains(lines[1][3], "(bad line 3)")
			end)
		end)
	end)

	helpers.it("keeps the separators of a masked value and counts the fields", function()
		with_fields(VALID, nil, function(Fields, lines)
			helpers.assert_eq(Fields.for_preview("ab-cd ef", "iban"), "a*-** *f")
			helpers.assert_eq(lines, { { "debug", LOG, "Field classification loaded (1 field(s) declared)." } })
		end)
	end)

	helpers.it("closes the declaration it read", function()
		local open, closed = io.open, 0
		with_fields(VALID, nil, function(Fields, _, path)
			io.open = function(target, mode)
				local handle = open(target, mode)
				if target ~= path or not handle then return handle end
				return { read = function(_, how) return handle:read(how) end,
					close = function() closed = closed + 1; return handle:close() end }
			end
			local ok, detail = pcall(Fields.is_masked, "city")
			io.open = open
			assert(ok, detail)
			helpers.assert_eq(closed, 1)
		end)
	end)
end)
