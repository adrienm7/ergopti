--- tests/unit/hotstrings/engine/catalogue/test_personal_info_fields.lua

--- ==============================================================================
--- MODULE: Personal-Info Field Classification (macOS binding)
--- DESCRIPTION:
--- What the preview may show of a personal value, as the shared declaration says,
--- and that a declaration that cannot be read or trusted hides everything.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.personal_info_fields"
local DOTS = "•••••••••"
local SECRET = "FR76 3000"

local VALID = '[policy]\nmask_char = "*"\nreveal_head = 1\nreveal_tail = 1\nmin_length_to_reveal = 4\n'
	.. 'preserve_separators = true\n[fields.iban]\nmasked = true\n[fields.city]\nmasked = false\n'

--- Runs a case with a declaration file of `body` (nil: the path resolver's answer).
local function with_fields(body, resolve, callback)
	local path = os.tmpname()
	if body then
		local handle = assert(io.open(path, "w"))
		handle:write(body)
		handle:close()
	else
		os.remove(path)
	end
	local errors = {}
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.fs.engine.paths",
		"core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({
			error = function(_, message) errors[#errors + 1] = message end,
		}, { __index = function() return function() end end })
		package.loaded["core.fs.engine.paths"] = { shared = function(relative)
			if resolve then return resolve.answer end
			helpers.assert_eq(relative, "hotstrings/data/personal_info/fields.toml")
			return path
		end }
		callback(require(NAME), errors, path)
	end)
	os.remove(path)
	if not ok then error(detail, 0) end
end

local function assert_hides_everything(Fields, errors)
	helpers.assert_eq(Fields.for_preview(SECRET, "city"), DOTS)
	helpers.assert_eq(Fields.for_preview(SECRET, nil), DOTS)
	helpers.assert_eq(Fields.is_masked("city"), true)
	helpers.assert_eq(#errors, 1, "the failure is reported once, then remembered")
end

helpers.describe("personal-info preview: the shared declaration", function()
	helpers.it("masks secrets, shows public fields and reads the file once", function()
		with_fields(VALID, nil, function(Fields, errors, path)
			helpers.assert_eq(Fields.for_preview("abcdef", "iban"), "a****f")
			helpers.assert_eq(Fields.for_preview("abcdef", "city"), "abcdef")
			helpers.assert_eq(Fields.for_preview("abcdef", "unknown"), "a****f")
			helpers.assert_eq(Fields.is_masked("iban"), true)
			helpers.assert_eq(Fields.is_masked("city"), false)
			helpers.assert_eq(Fields.is_masked(nil), true)
			os.remove(path)
			helpers.assert_eq(Fields.for_preview("abcdef", "city"), "abcdef")
			helpers.assert_eq(#errors, 0)
		end)
	end)

	helpers.it("reads it again after a reset", function()
		with_fields(VALID, nil, function(Fields, errors, path)
			helpers.assert_eq(Fields.is_masked("city"), false)
			os.remove(path)
			Fields._reset()
			assert_hides_everything(Fields, errors)
		end)
	end)

	helpers.it("accepts a declaration without any field, masking all of them", function()
		with_fields((VALID:gsub("%[fields.*", "")), nil, function(Fields, errors)
			helpers.assert_eq(Fields.for_preview("abcdef", "city"), "a****f")
			helpers.assert_eq(Fields.is_masked("city"), true)
			helpers.assert_eq(#errors, 0)
		end)
	end)

	helpers.it("shows the real shipped classification", function()
		helpers.with_fresh_modules({ NAME }, function()
			local Fields = require(NAME)
			helpers.assert_eq(Fields.is_masked("iban"), true)
			helpers.assert_eq(Fields.is_masked("first_name"), false)
			helpers.assert_eq(Fields.for_preview("Ana", "first_name"), "Ana")
		end)
	end)
end)

helpers.describe("personal-info preview: a declaration it cannot trust", function()
	local cases = {
		{ "the shared tree cannot be resolved", nil, { answer = nil } },
		{ "the resolver answers an empty path", nil, { answer = "" } },
		{ "the resolver answers something else than a path", nil, { answer = 7 } },
		{ "the file is absent", nil, nil },
		{ "the file is not TOML", "[policy\n", nil },
		{ "the file declares no policy", "[fields.city]\nmasked = false\n", nil },
		{ "the policy is not a table", 'policy = "x"\n', nil },
		{ "the policy reveals more than it hides", (VALID:gsub("reveal_head = 1", "reveal_head = 9")), nil },
	}
	for _, case in ipairs(cases) do
		helpers.it("hides everything when " .. case[1], function()
			with_fields(case[2], case[3], function(Fields, errors)
				assert_hides_everything(Fields, errors)
			end)
		end)
	end
end)
