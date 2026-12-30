--- tests/unit/hotstrings/engine/common/store/test_scope_plan.lua

--- What « restore recommended » and « clear » write in the override file, and
--- which requests the planner refuses.
local helpers = require("tests.helpers")
local Scope = require("hotstrings.engine.scope_overrides")

local FEATURES = {
	{ section = "hotstrings.auto_fix", id = "slow", path = "p.slow", default = {},
		recommended = { time_activation_seconds = 2 } },
	{ section = "hotstrings.auto_fix", id = "same", path = "p.same", default = {},
		recommended = { time_activation_seconds = 1 } },
	{ section = "hotstrings.auto_fix", id = "bad", path = "p.bad", default = {},
		recommended = { time_activation_seconds = -1 } },
	{ section = "hotstrings.auto_fix", id = "zero", path = "p.zero", default = {},
		recommended = { time_activation_seconds = 0 } },
}

local function request(overrides)
	local value = { mode = "recommended", features = FEATURES, inherited = function() return 1 end,
		groups = { { id = "autofix", override = { "autofix" }, sections = { "slow", "same", "none" }, bundled = true } } }
	for key, entry in pairs(overrides or {}) do value[key] = entry end
	return value
end

local function written(changes)
	local out = {}
	for _, change in ipairs(changes) do
		if change.value ~= nil then out[#out + 1] = { change.section, change.field, change.value } end
	end
	return out
end

helpers.describe("common override scope: the plan", function()
	helpers.it("clears every field and writes only a differing recommendation", function()
		local changes, recommendations = Scope.plan(request())
		helpers.assert_eq(#changes, 16)
		helpers.assert_eq(changes[1], { override = { "autofix" }, field = "delay" })
		helpers.assert_eq(changes[4], { override = { "autofix" }, field = "priority" })
		helpers.assert_eq(changes[5], { override = { "autofix" }, section = "slow", field = "delay", value = 2 })
		helpers.assert_eq(written(changes), { { "slow", "delay", 2 } })
		helpers.assert_eq(recommendations, { { group = "autofix", section = "slow", seconds = 2, inherited = 1 } })
		local cleared, none = Scope.plan(request({ mode = "clear" }))
		helpers.assert_eq(#cleared, 16)
		helpers.assert_eq(written(cleared), {})
		helpers.assert_eq(none, {})
	end)

	helpers.it("accepts an unlimited recommendation and skips user content", function()
		local groups = { { id = "autofix", override = { "autofix" }, sections = { "zero" }, bundled = true } }
		helpers.assert_eq(written(Scope.plan(request({ groups = groups }))), { { "zero", "delay", 0 } })
		groups[1].bundled = false
		helpers.assert_eq(written(Scope.plan(request({ groups = groups }))), {})
	end)

	helpers.it("restores everything but the user's own group, which a clear resets", function()
		local groups = { { id = "personal", override = { "personal" }, sections = { "s" }, bundled = false,
			personal = true } }
		helpers.assert_eq(#Scope.plan(request({ groups = groups })), 0)
		helpers.assert_eq(#Scope.plan(request({ groups = groups, mode = "clear" })), 8)
		groups[1].personal = false
		helpers.assert_eq(#Scope.plan(request({ groups = groups })), 8)
	end)

	helpers.it("merges two paths that differ by case and adds the extra tables", function()
		local groups = {
			{ id = "a", override = { "Dup" }, sections = {}, bundled = false },
			{ id = "b", override = { "dup" }, sections = {}, bundled = false },
		}
		local extra = { { override = { "base" }, fields = { "delay" } }, { override = { "DUP" }, fields = { "color" } } }
		local changes = Scope.plan(request({ groups = groups, extra = extra }))
		helpers.assert_eq(#changes, 5)
		helpers.assert_eq(changes[5], { override = { "base" }, field = "delay" })
	end)
end)

helpers.describe("common override scope: refusals", function()
	local function refused(part, value)
		helpers.assert_contains(tostring(helpers.assert_throws(function() Scope.plan(value) end)), part)
	end
	local function group(key, value)
		local entry = { id = "autofix", override = { "autofix" }, sections = { "slow" }, bundled = true }
		entry[key] = value
		return request({ groups = { entry } })
	end

	helpers.it("refuses a malformed request", function()
		refused("requires a request", nil)
		refused("mode", request({ mode = "other" }))
		refused("features", request({ features = 1 }))
		refused("inventory", request({ groups = 1 }))
		refused("inheritance", request({ inherited = 1 }))
	end)

	helpers.it("refuses a malformed group or extra table", function()
		refused("malformed at 1", request({ groups = { "x" } }))
		for _, case in ipairs({ { "id", 1 }, { "id", "" }, { "override", "a" }, { "override", {} },
			{ "override", { "" } }, { "override", { 1 } }, { "override", { nil, "a" } },
			{ "override", { "a", x = "b" } }, { "sections", "x" }, { "bundled", 1 } }) do
			refused("malformed at 1", group(case[1], case[2]))
		end
		refused("personal flag", group("personal", 1))
		refused("section is malformed", group("sections", { "" }))
		refused("section is malformed", group("sections", { 1 }))
		local twice = request().groups[1]
		refused("duplicated", request({ groups = { twice, twice } }))
		for _, extra in ipairs({ "x", { fields = { "a" } }, { override = { "a" }, fields = "a" },
			{ override = { "a" }, fields = {} } }) do
			refused("extra table", request({ extra = { extra } }))
		end
		refused("extra field", request({ extra = { { override = { "a" }, fields = { "" } } } }))
		refused("extra field", request({ extra = { { override = { "a" }, fields = { 1 } } } }))
	end)

	helpers.it("refuses an invalid recommendation or missing inheritance", function()
		refused("p.bad", group("sections", { "bad" }))
		refused("unavailable for autofix.slow", request({ inherited = function() return nil end }))
	end)
end)

helpers.describe("common override scope: writer rows", function()
	local function change(field, value, section)
		return { override = { "g" }, section = section, field = field, value = value }
	end

	helpers.it("renders a delay as its stored leaves", function()
		helpers.assert_eq(Scope.writer_rows({ change("delay", 3, "s") }, 1), {
			{ section = "g.s", key = "delay_offset", value = 2 },
			{ section = "g.s", key = "delay_unlimited", delete = true },
			{ section = "g.s", key = "delay", delete = true },
		})
		helpers.assert_eq(Scope.writer_rows({ change("delay", 0) }), {
			{ section = "g", key = "delay_offset", delete = true },
			{ section = "g", key = "delay_unlimited", value = true },
			{ section = "g", key = "delay", delete = true },
		})
		for _, row in ipairs(Scope.writer_rows({ change("delay") })) do helpers.assert_eq(row.delete, true) end
	end)

	helpers.it("deletes or writes another field", function()
		helpers.assert_eq(Scope.writer_rows({ change("color"), change("priority", 4, "s") }), {
			{ section = "g", key = "color", delete = true }, { section = "g.s", key = "priority", value = 4 } })
	end)

	helpers.it("refuses malformed changes", function()
		helpers.assert_throws(function() Scope.writer_rows(1) end)
		for _, bad in ipairs({ "x", { field = "a" }, { override = { "g" }, field = 1 } }) do
			helpers.assert_contains(helpers.assert_throws(function() Scope.writer_rows({ bad }) end), "malformed at 1")
		end
		helpers.assert_contains(helpers.assert_throws(function()
			Scope.writer_rows({ change("delay", 2) })
		end), "base expansion delay")
	end)
end)
