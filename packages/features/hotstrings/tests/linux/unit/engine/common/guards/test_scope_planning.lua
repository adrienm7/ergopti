--- tests/unit/hotstrings/engine/common/guards/test_scope_planning.lua

--- ==============================================================================
--- MODULE: Override Scope Planning Guards
--- DESCRIPTION:
--- A restore plans each table field once, keeps distinct tables distinct and
--- refuses, by name, a request it cannot turn into rows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("hotstrings.engine.scope_overrides")

--- A restore request over one bundled group of manifest category `rolls`.
local function request(sections, seconds, extra)
	return { mode = "recommended", extra = extra,
		features = { { id = "s", section = "hotstrings.rolls", path = "hotstrings.rolls.s", default = {},
			recommended = { time_activation_seconds = seconds } } },
		groups = { { id = "rolls", override = { "rolls" }, sections = sections, bundled = true } },
		inherited = function() return 1 end }
end

local function refused(words, callback, ...)
	local ok, err = pcall(callback, ...)
	helpers.assert_eq(ok, false, words)
	helpers.assert_contains(tostring(err), words)
end

helpers.describe("common override scope: planning", function()
	helpers.it("plans a repeated section once, with its recommended delay", function()
		local changes = Scope.plan(request({ "s", "s" }, 2))
		helpers.assert_eq(#changes, 2 * #Scope.FIELDS)
		local delays = {}
		for _, change in ipairs(changes) do
			if change.section == "s" and change.field == "delay" then delays[#delays + 1] = change.value end
		end
		helpers.assert_eq(delays, { 2 })
	end)

	helpers.it("keeps two tables apart when their names and fields run together", function()
		local changes = Scope.plan(request({}, 1, { { override = { "a" }, fields = { "bc" } },
			{ override = { "ab" }, fields = { "c" } } }))
		helpers.assert_eq(#changes, #Scope.FIELDS + 2)
	end)

	helpers.it("names the row whose recommended delay is invalid", function()
		refused("manifest recommended delay is invalid for hotstrings.rolls.s", Scope.plan, request({ "s" }, -1))
	end)
end)

helpers.describe("common override scope: writer rows", function()
	helpers.it("needs the planned changes and the base delay", function()
		refused("override scope rows require planned changes", Scope.writer_rows, nil)
		refused("writing a delay needs the base expansion delay", Scope.writer_rows,
			{ { override = { "rolls" }, field = "delay", value = 2 } })
	end)
end)
