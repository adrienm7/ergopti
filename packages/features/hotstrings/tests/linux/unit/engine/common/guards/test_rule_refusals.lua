--- tests/unit/hotstrings/engine/common/guards/test_rule_refusals.lua

--- ==============================================================================
--- MODULE: Shared Hotstring Rule Refusals
--- DESCRIPTION:
--- Malformed input to the small shared rules is refused in words that name the
--- fault, and blank or separator values never pass as real ids.
--- ==============================================================================

local helpers = require("tests.helpers")
local Restore = require("hotstrings.engine.backspace_restore")
local BulkScope = require("hotstrings.engine.bulk_scope")
local Choices = require("hotstrings.engine.choice_catalogue")
local Delay = require("hotstrings.engine.delay_resolver")
local Languages = require("hotstrings.engine.languages")
local Overrides = require("hotstrings.engine.overrides")

--- Asserts that a call raises an error holding `words`.
local function refused(words, callback, ...)
	local ok, err = pcall(callback, ...)
	helpers.assert_eq(ok, false, words)
	helpers.assert_contains(tostring(err), words)
end

helpers.describe("common rule refusals: backspace restore", function()
	helpers.it("blames the caller, so the log names the faulty call site", function()
		local here = debug.getinfo(1, "S").short_src
		for index, call in ipairs({
			function() Restore.restored_text(1) end,
			function() Restore.restored_text("a", nil, 1) end,
			function() Restore.within_window(0, 0, 0) end,
			function() Restore.within_window("0", 0, 1) end,
		}) do
			local ok, err = pcall(call)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, here .. ":", "case " .. index)
		end
	end)
end)

helpers.describe("common rule refusals: bulk scope", function()
	helpers.it("refuses a dotted id and a separator row", function()
		helpers.assert_eq({ BulkScope.plan({ [".a"] = {} }, { ".a" }, true) }, { nil, "invalid-category" })
		helpers.assert_eq({ BulkScope.plan({}, {}, true, { { group = "g", section = "-" } }) },
			{ nil, "invalid-section" })
	end)

	helpers.it("refuses a bound section of a category whose section list is broken", function()
		for _, names in ipairs({ { "s", "-" }, { "s", "s" }, { "s", "a.b" } }) do
			helpers.assert_eq({ BulkScope.plan({ g = names }, {}, true, { { group = "g", section = "s" } }) },
				{ nil, "invalid-section" }, names[2])
		end
	end)
end)

helpers.describe("common rule refusals: delays and catalogues", function()
	helpers.it("needs the catalogue lookup", function()
		refused("the catalogue lookup is required", Choices.is_retired, true, nil, "a")
	end)

	helpers.it("says which side of an offset is wrong", function()
		refused("an offset describes a finite, positive delay", Delay.offset_for, 0, 1)
		refused("the base expansion delay is a non-negative number", Delay.offset_for, 1, -1)
	end)

	helpers.it("asks nothing for a category or a blank section", function()
		local function row(id)
			return { id = id, section = "hotstrings.rolls", default = { time_activation_seconds = 1 } }
		end
		local features = { row(nil), row("") }
		helpers.assert_nil(Languages.section_default_delay(features, "rolls", nil))
		helpers.assert_nil(Languages.section_default_delay(features, "rolls", ""))
	end)

	helpers.it("names the row that declares an invalid delay", function()
		refused("the manifest declares an invalid delay for hotstrings.rolls.x", Languages.section_default_delay,
			{ { id = "x", section = "hotstrings.rolls", path = "hotstrings.rolls.x",
				default = { time_activation_seconds = -1 } } }, "rolls", "x")
	end)
end)

helpers.describe("common rule refusals: the override file", function()
	helpers.it("says that the file is not valid TOML", function()
		refused("the override file is not valid TOML", Overrides.parse, "[broken", Overrides.POLICIES.verbatim)
	end)

	helpers.it("skips a table whose name is no category", function()
		helpers.assert_eq(Overrides.parse('["a b"]\ncolor = "x"\n[rolls]\ncolor = "y"',
			Overrides.POLICIES.lowercase_bare), { rolls = { color = "y", sections = {} } })
	end)
end)
