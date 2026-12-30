--- _shared/tests/lua/settings_migration/migration_conditions_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Conditions Contract
--- DESCRIPTION:
--- What a registry may write in the `when` list of a set_if_absent_when op, and
--- what makes a condition hold for a configuration and its companion files.
--- ==============================================================================

local helpers, Conditions

local SCALAR = "set_if_absent_when writes a scalar"
local EMPTY = "set_if_absent_when needs a non-empty when"
local SHAPE = "each when entry is { file?, section, key, value | absent = true }"

local function refusal(condition) return Conditions.refusal({ value = true, when = { condition } }) end

local function registry_cases()
	helpers.it("writes only a scalar", function()
		local when = { { section = "a", key = "b", value = 1 } }
		for _, value in ipairs({ "text", 0, true }) do
			helpers.assert_nil(Conditions.refusal({ value = value, when = when }))
		end
		helpers.assert_nil(Conditions.refusal({ value = false, when = when }))
		helpers.assert_eq(Conditions.refusal({ value = {}, when = when }), SCALAR)
		helpers.assert_eq(Conditions.refusal({ when = when }), SCALAR)
	end)

	helpers.it("needs at least one condition", function()
		helpers.assert_eq(Conditions.refusal({ value = 1 }), EMPTY)
		helpers.assert_eq(Conditions.refusal({ value = 1, when = "always" }), EMPTY)
		helpers.assert_eq(Conditions.refusal({ value = 1, when = {} }), EMPTY)
	end)

	helpers.it("admits a scalar value or an absence, in config.toml or a companion", function()
		for _, condition in ipairs({
			{ section = "a", key = "b", value = "x" },
			{ section = "a.b-c.d_1", key = "k_1-z", value = 0 },
			{ section = "a", key = "b", value = false },
			{ section = "a", key = "b", absent = true },
			{ file = "tap_hold-1.toml", section = "a", key = "b", value = true },
		}) do helpers.assert_nil(refusal(condition)) end
	end)

	helpers.it("refuses every other shape", function()
		for _, condition in ipairs({
			"a.b",
			{ key = "b", value = 1 },
			{ section = 5, key = "b", value = 1 },
			{ section = "", key = "b", value = 1 },
			{ section = "a..b", key = "b", value = 1 },
			{ section = "a.", key = "b", value = 1 },
			{ section = ".a", key = "b", value = 1 },
			{ section = "a.b c", key = "b", value = 1 },
			{ section = "!a", key = "b", value = 1 },
			{ section = "a", value = 1 },
			{ section = "a", key = 5, value = 1 },
			{ section = "a", key = "b.c", value = 1 },
			{ section = "a", key = "", value = 1 },
			{ section = "a", key = "b", value = 1, file = "tap_hold" },
			{ section = "a", key = "b", value = 1, file = "sub/tap_hold.toml" },
			{ section = "a", key = "b", value = 1, file = "tap_hold.tomlx" },
			{ section = "a", key = "b", value = 1, file = "tap_hold_toml" },
			{ section = "a", key = "b", value = 1, file = false },
			{ section = "a", key = "b", value = 1, unless = true },
			{ section = "a", key = "b" },
			{ section = "a", key = "b", value = {} },
			{ section = "a", key = "b", absent = false },
			{ section = "a", key = "b", absent = "yes" },
			{ section = "a", key = "b", absent = true, value = 1 },
		}) do
			helpers.assert_eq(refusal(condition), SHAPE, helpers.inspect(condition))
		end
	end)

	helpers.it("checks every entry, a later or a named one included", function()
		local good = { section = "a", key = "b", value = 1 }
		helpers.assert_nil(Conditions.refusal({ value = 1, when = { good, good } }))
		helpers.assert_eq(Conditions.refusal({ value = 1, when = { good, { section = "a" } } }), SHAPE)
		helpers.assert_eq(Conditions.refusal({ value = 1, when = { good, extra = 5 } }), SHAPE)
	end)
end

local function holding_cases()
	local sections = { ["a.b"] = { flag = { value = false }, count = { value = 1 }, name = { value = "x" } } }
	local function forbidden() error("config.toml needs no companion") end
	local function holds(...) return Conditions.hold({ ... }, sections, nil, forbidden, forbidden) end

	helpers.it("compares the exact value and type of one key", function()
		helpers.assert_eq(holds({ section = "a.b", key = "flag", value = false }), true)
		helpers.assert_eq(holds({ section = "a.b", key = "flag", value = true }), false)
		helpers.assert_eq(holds({ section = "a.b", key = "count", value = 1 }), true)
		helpers.assert_eq(holds({ section = "a.b", key = "count", value = 2 }), false)
		helpers.assert_eq(holds({ section = "a.b", key = "count", value = "1" }), false)
		helpers.assert_eq(holds({ section = "a.b", key = "missing", value = "x" }), false)
		helpers.assert_eq(holds({ section = "missing", key = "flag", value = false }), false)
	end)

	helpers.it("reads an absence as a key or a section nobody wrote", function()
		helpers.assert_eq(holds({ section = "a.b", key = "missing", absent = true }), true)
		helpers.assert_eq(holds({ section = "missing", key = "flag", absent = true }), true)
		helpers.assert_eq(holds({ section = "a.b", key = "flag", absent = true }), false)
	end)

	helpers.it("needs every condition", function()
		local yes = { section = "a.b", key = "name", value = "x" }
		local no = { section = "a.b", key = "name", value = "y" }
		helpers.assert_eq(holds(yes, { section = "a.b", key = "count", value = 1 }), true)
		helpers.assert_eq(holds(yes, no), false)
		helpers.assert_eq(holds(no, yes), false)
		helpers.assert_eq(holds({ section = "a.b", key = "missing", absent = true }, no), false)
	end)

	helpers.it("reads a companion through the driver's reader, never config.toml", function()
		local condition = { file = "other.toml", section = "a.b", key = "name", value = "companion" }
		local model = { ["a.b"] = { name = { value = "companion" } } }
		for _, context in ipairs({
			{ companions = { ["other.toml"] = { status = "ok", content = "valid" } } },
			{ companions = { ["other.toml"] = { status = "error", content = "malformed" } } },
			{ companions = { ["other.toml"] = { status = "ok" } } },
			{ companions = { ["other.toml"] = "text" } },
			{ companions = {} },
			{},
			"no context",
		}) do
			local read, parsed = {}, {}
			helpers.assert_eq(Conditions.hold({ condition }, sections, context,
				function(file) read[#read + 1] = file; return model end,
				function(content) parsed[#parsed + 1] = content; return content == "valid" and {} or nil end), true)
			helpers.assert_eq(read, { "other.toml" })
			local handed = type(context) == "table" and context.companions and context.companions["other.toml"]
			local whole = type(handed) == "table" and handed.status == "ok" and handed.content ~= nil
			helpers.assert_eq(parsed, whole and { "valid" } or {})
		end
	end)

	helpers.it("lets the reader's refusal of a file the driver never handed through", function()
		local message = helpers.assert_throws(function()
			Conditions.hold({ { file = "other.toml", section = "a", key = "b", absent = true } }, {}, nil,
				function(file) error("not handed: " .. file, 0) end, forbidden)
		end)
		helpers.assert_eq(message, "not handed: other.toml")
	end)

	helpers.it("reads a malformed companion as holding nothing", function()
		local context = { companions = { ["other.toml"] = { status = "ok", content = "[broken" } } }
		local function hold(condition)
			condition.file, condition.section, condition.key = "other.toml", "a.b", "name"
			return Conditions.hold({ condition }, sections, context,
				function() error("a malformed companion is never read as a model") end,
				function() return nil end)
		end
		helpers.assert_eq(hold({ absent = true }), true)
		helpers.assert_eq(hold({ value = "x" }), false)
	end)
end

return function(shared_helpers)
	helpers = shared_helpers
	Conditions = require("settings.engine.migration.conditions")
	helpers.describe("migration conditions: what a registry may write", registry_cases)
	helpers.describe("migration conditions: whether they hold", holding_cases)
end
