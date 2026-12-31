--- common/tests/lua/keyboard/tap_hold_migration_registry_contract.lua

--- ==============================================================================
--- MODULE: Tap-Hold Migration Registry Contract
--- DESCRIPTION:
--- Every defect of a migration registry the shared migrator refuses, with its
--- message, and what a migration does with steps already run.
--- ==============================================================================

local Migrate = require("tap_hold.engine.migrate")

local M = {}

local REGISTRY = "tap-hold migration registry: "

local function is_table(value) return type(value) == "table" and value[1] == nil end

local function delete_op(over)
	local op = { op = "delete", section = "a.b", key = "k" }
	for name, value in pairs(over or {}) do op[name] = value end
	return op
end

--- A registry of `count` steps, one op each.
local function decoded(count, over)
	local steps = {}
	for from = 0, count - 1 do
		steps["v" .. from .. "_to_v" .. (from + 1)] = { from = from, to = from + 1, ops = { delete_op({ key = "k" .. from }) } }
	end
	local registry = { registry = { current_version = count, unstamped_version = 0 }, steps = steps }
	for name, value in pairs(over or {}) do registry[name] = value end
	return registry
end

local function refusal(helpers, call, message, note)
	local ok, err = pcall(call)
	helpers.assert_eq({ ok, err }, { false, message }, note)
end

local function step_of(fields)
	local step = { from = 0, to = 1, ops = {} }
	for name, value in pairs(fields) do step[name] = value end
	return { registry = { current_version = 1, unstamped_version = 0 }, steps = { v0_to_v1 = step } }
end

local function registry_cases(helpers)
	local needs = REGISTRY .. "[registry] needs current_version above unstamped_version"
	helpers.it("refuses a registry without its two versions in order", function()
		for index, meta in ipairs({ { current_version = 1 }, { unstamped_version = 0 },
			{ current_version = "1", unstamped_version = 0 }, { current_version = 1.5, unstamped_version = 0 },
			{ current_version = 1, unstamped_version = -1 }, { current_version = 1, unstamped_version = 1 },
			{ current_version = 1, unstamped_version = 2 } }) do
			refusal(helpers, function() return Migrate.parse_registry({ registry = meta, steps = {} }) end, needs, index)
		end
		for _, broken in ipairs({ 3, {}, { registry = 3 } }) do
			refusal(helpers, function() return Migrate.parse_registry(broken) end, needs)
		end
	end)

	helpers.it("refuses a step that is not the next one by name and number", function()
		local named = REGISTRY .. "[steps.v0_to_v1] must be named v<from>_to_v<to> with to = from + 1"
		for index, fields in ipairs({ { from = "0" }, { from = -1, to = 0 }, { to = 2 }, { to = false } }) do
			refusal(helpers, function() return Migrate.parse_registry(step_of(fields)) end, named, index)
		end
		refusal(helpers, function() return Migrate.parse_registry(step_of({ from = 1, to = 2 })) end, named, "the name disagrees")
		refusal(helpers, function() return Migrate.parse_registry(decoded(1, { steps = { v0_to_v1 = 3 } })) end, named)
		refusal(helpers, function() return Migrate.parse_registry(step_of({ ops = 3 })) end,
			REGISTRY .. "[steps.v0_to_v1] needs an ops array")
	end)

	helpers.it("orders the steps and refuses a gap in the chain", function()
		-- The steps come in the order of a table's keys, which a longer chain changes.
		for count = 1, 40 do
			local registry = Migrate.parse_registry(decoded(count))
			for index, step in ipairs(registry.steps) do helpers.assert_eq({ step.from, step.to }, { index - 1, index }) end
			helpers.assert_eq(#registry.steps, count)
		end
		local gap = decoded(3)
		gap.steps.v1_to_v2 = nil
		refusal(helpers, function() return Migrate.parse_registry(gap) end, REGISTRY .. "no step leaves version 1")
		local short = decoded(3)
		short.steps.v2_to_v3 = nil
		refusal(helpers, function() return Migrate.parse_registry(short) end, REGISTRY .. "the steps stop at version 2")
		refusal(helpers, function()
			return Migrate.parse_registry(decoded(1, { steps = 3 }))
		end, REGISTRY .. "the steps stop at version 0")
	end)
end

local function op_cases(helpers)
	local where = REGISTRY .. "[steps.v0_to_v1] op 1"
	local function parse(op) return Migrate.parse_registry(step_of({ ops = { op } })) end

	helpers.it("refuses an op it does not know or cannot place", function()
		refusal(helpers, function() return parse(3) end, where .. " names no known op")
		refusal(helpers, function() return parse(delete_op({ op = "rename" })) end, where .. " names no known op")
		for _, field in ipairs({ "section", "key" }) do
			for _, bad in ipairs({ "", "a..b", "a.", ".a", "a b", "a!b", 3, false }) do
				refusal(helpers, function() return parse(delete_op({ [field] = bad })) end,
					where .. " needs a section path and a key", field .. " " .. tostring(bad))
			end
		end
		helpers.assert_eq(#parse(delete_op({ section = "a.b-c_d", key = "k" })).steps[1].ops, 1)
	end)

	helpers.it("asks a drop for its retired table and a whole guard", function()
		local function drop(over)
			local op = delete_op({ op = "drop_retired_values", retired = "r" })
			for name, value in pairs(over or {}) do op[name] = value end
			return op
		end
		helpers.assert_eq(#parse(drop()).steps[1].ops, 1)
		helpers.assert_eq(#parse(drop({ unless = { section = "a", key = "k", value = false } })).steps[1].ops, 1)
		for _, retired in ipairs({ false, "a..b" }) do
			refusal(helpers, function() return parse(drop({ retired = retired })) end, where .. " needs the name of its retired table")
		end
		for index, unless in ipairs({ 3, { key = "k", value = 1 }, { section = "a", value = 1 }, { section = "a", key = "k" },
			{ section = "a..b", key = "k", value = 1 } }) do
			refusal(helpers, function() return parse(drop({ unless = unless })) end, where .. " has an invalid unless condition", index)
		end
	end)
end

local function import_cases(helpers)
	local function entry(over)
		local out = { source = "old.toml", translate = "karabiner", retired_suffix = ".migrated" }
		for name, value in pairs(over or {}) do out[name] = value end
		return out
	end

	helpers.it("reads an old file's import for each driver column", function()
		helpers.assert_eq(Migrate.parse_legacy_imports(nil), {})
		for _, platform in ipairs({ "ahk", "hs", "linux" }) do
			helpers.assert_eq(Migrate.parse_legacy_imports({ [platform] = entry() }), { [platform] = entry() })
		end
		helpers.assert_eq(Migrate.parse_registry(decoded(1, { legacy_imports = { hs = entry() } })).legacy_imports, { hs = entry() })
	end)

	helpers.it("refuses an import it cannot run", function()
		refusal(helpers, function() return Migrate.parse_legacy_imports(3) end, REGISTRY .. "[legacy_imports] is not a table")
		refusal(helpers, function() return Migrate.parse_legacy_imports({ mac = entry() }) end,
			REGISTRY .. "[legacy_imports.mac] names no driver column")
		local where = REGISTRY .. "[legacy_imports.hs]"
		local source = where .. " needs a source file name beside tap_hold.toml"
		for index, bad in ipairs({ 3, entry({ source = 3 }), entry({ source = "a/b.toml" }), entry({ source = "old.json" }) }) do
			refusal(helpers, function() return Migrate.parse_legacy_imports({ hs = bad }) end, source, index)
		end
		refusal(helpers, function() return Migrate.parse_legacy_imports({ hs = entry({ translate = "other" }) }) end,
			where .. " names no known translation")
		for index, suffix in ipairs({ false, 3, "migrated", ".a/b" }) do
			refusal(helpers, function() return Migrate.parse_legacy_imports({ hs = entry({ retired_suffix = suffix }) }) end,
				where .. " needs a retired_suffix such as \".migrated\"", index)
		end
		refusal(helpers, function() return Migrate.parse_legacy_imports({ hs = entry({ extra = 1 }) }) end,
			where .. " has an unknown field 'extra'")
	end)

	helpers.it("names the registry file its reader cannot give or decode", function()
		refusal(helpers, function() return Migrate.load_registry("gone.toml", function() return nil end) end,
			"cannot read the tap-hold migration registry: gone.toml")
		refusal(helpers, function() return Migrate.load_registry("bad.toml", function() return "[[[" end) end,
			"the tap-hold migration registry does not parse: bad.toml")
	end)
end

local function document_cases(helpers)
	local registry = Migrate.parse_registry(decoded(2))

	helpers.it("runs only the steps after the file's version, and keeps the rest of its stamp", function()
		local function document() return { a = { b = { k0 = 1, k1 = 2 } }, _meta = { schema_version = 1, other = "x" } } end
		local edited = document()
		helpers.assert_eq({ Migrate.apply(edited, registry, {}, is_table) }, { "migrated", 1 })
		helpers.assert_eq(edited, { a = { b = { k0 = 1 } }, _meta = { schema_version = 2, other = "x" } })
		local outcome, from, ops = Migrate.file_operations(document(), registry, {}, is_table)
		helpers.assert_eq({ outcome, from, ops }, { "migrated", 1, {
			{ op = "delete", section = "a.b", key = "k1" },
			{ op = "delete", section = "_meta", key = "schema_version" },
			{ op = "set_if_absent", section = "_meta", key = "schema_version", value = 2 },
		} })
	end)

	helpers.it("removes each table a delete leaves empty, up to the top", function()
		local document = { a = { b = { k0 = 1 } } }
		Migrate.apply(document, registry, {}, is_table)
		helpers.assert_eq(document, { _meta = { schema_version = 2 } })
	end)

	helpers.it("drops a retired value with no guard to ask", function()
		local drop = { op = "drop_retired_values", section = "s", key = "delay", retired = "r" }
		local once = Migrate.parse_registry(step_of({ ops = { drop } }))
		local document = { s = { x = { delay = 3 }, y = { delay = 4 } } }
		Migrate.apply(document, once, { x = 3, y = 9 }, is_table)
		helpers.assert_eq(document.s, { y = { delay = 4 } })
	end)

	helpers.it("says why a stamp cannot be used, and edits nothing", function()
		local cases = {
			{ { _meta = 3 }, "[_meta] is not a table" },
			{ { _meta = { schema_version = "1" } }, "[_meta] schema_version is not a non-negative integer" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq({ Migrate.version(case[1], registry, is_table) }, { nil, case[2] })
			helpers.assert_eq({ Migrate.apply(case[1], registry, {}, is_table) }, { "invalid", case[2] })
			helpers.assert_eq({ Migrate.file_operations(case[1], registry, {}, is_table) }, { "invalid", case[2] })
		end
		helpers.assert_eq(Migrate.version({ _meta = {} }, registry, is_table), 0)
		helpers.assert_eq(Migrate.version({}, registry, is_table), 0)
		helpers.assert_eq({ Migrate.apply({ _meta = { schema_version = 3 } }, registry, {}, is_table) }, { "newer", 3 })
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	helpers.describe("tap-hold migration registry (" .. driver .. ") (tap-hold-migration-registry)", function()
		registry_cases(helpers)
		op_cases(helpers)
		import_cases(helpers)
		document_cases(helpers)
	end)
end

return M
