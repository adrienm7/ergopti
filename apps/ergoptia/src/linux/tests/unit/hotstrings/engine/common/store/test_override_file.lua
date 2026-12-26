--- tests/unit/hotstrings/engine/common/store/test_override_file.lua

--- What the user's override file keeps: which tables are categories, which
--- leaves are typed, and which stored values are refused out loud.
local helpers = require("tests.helpers")
local Overrides = require("hotstrings.engine.overrides")

--- Parses with the warnings captured.
local function parse(content, policy)
	local Logger = require("core.logger.engine.shim")
	local real, warned = Logger.warn, {}
	Logger.warn = function(_, _, field, value) warned[#warned + 1] = field .. "=" .. value end
	local ok, tree = pcall(Overrides.parse, content, Overrides.POLICIES[policy])
	Logger.warn = real
	assert(ok, tree)
	table.sort(warned)
	return tree, warned
end

helpers.describe("common override file: keys", function()
	helpers.it("lowercases bare categories and sections", function()
		helpers.assert_eq(Overrides.normalize_category("Rolls_2-a"), "rolls_2-a")
		helpers.assert_eq(Overrides.normalize_category("EXT.Demo"), "ext.demo")
		helpers.assert_eq(Overrides.normalize_section("SEC"), "sec")
		for _, value in ipairs({ "a.b", "", "a b", "xext.demo", "ext.a.b", "é" }) do
			helpers.assert_nil(Overrides.normalize_category(value), value)
			helpers.assert_nil(Overrides.normalize_section(value), value)
		end
		helpers.assert_nil(Overrides.normalize_category(3))
		helpers.assert_nil(Overrides.normalize_section(3))
	end)

	helpers.it("reads categories, sections and extension tables, never the global one", function()
		local content = table.concat({
			"version = 1",
			"[__global__]", "delay = 1",
			"[Rolls]", 'color = "#111111"',
			"[Rolls.Sec]", "show_tooltip = false",
			'[Rolls."a.b"]', "priority = 1",
			"[ext.Demo]", "priority = 2",
			"[ext.Demo.One]", "priority = 3",
		}, "\n")
		helpers.assert_eq(parse(content, "lowercase_bare"), {
			rolls = { color = "#111111", sections = { sec = { show_tooltip = false } } },
			["ext.demo"] = { priority = 2, sections = { one = { priority = 3 } } },
		})
		helpers.assert_eq(parse('[ext]\nx = 1\n[Ext."a b"]\npriority = 1', "lowercase_bare"), {})
		local verbatim = parse(content, "verbatim")
		helpers.assert_eq(verbatim.Rolls.sections["a.b"], { priority = 1 })
		helpers.assert_eq(verbatim.ext, { sections = { Demo = { priority = 2 } } })
		helpers.assert_nil(verbatim.__global__)
		helpers.assert_nil(verbatim.version)
	end)

	helpers.it("merges two spellings of one category", function()
		local tree = parse('[a]\ncolor = "#1"\n[a.s]\npriority = 1\n[A]\ndelay = 2\n[A.S]\ndelay = 3', "lowercase_bare")
		helpers.assert_eq(tree, { a = { color = "#1", legacy_delay = 2,
			sections = { s = { priority = 1, legacy_delay = 3 } } } })
	end)

	helpers.it("needs a key policy and valid TOML", function()
		for _, policy in ipairs({ false, {}, { category = print }, { section = print } }) do
			helpers.assert_contains(tostring(helpers.assert_throws(function()
				Overrides.parse("", policy or nil)
			end)), "key policy")
		end
		helpers.assert_throws(function() Overrides.parse("[broken", Overrides.POLICIES.verbatim) end)
	end)
end)

helpers.describe("common override file: leaves", function()
	helpers.it("keeps typed leaves and names the refused ones", function()
		local tree, warned = parse(table.concat({
			"[a]", "delay_offset = -0.5", "delay_unlimited = true", "delay = 0", "priority = 100",
			"[b]", 'delay_offset = "1"', 'delay_unlimited = "true"', 'delay = "2"', "color = 3",
			"show_tooltip = 0", "priority = 101",
		}, "\n"), "verbatim")
		helpers.assert_eq(tree.a, { delay_offset = -0.5, delay_unlimited = true, legacy_delay = 0,
			priority = 100, sections = {} })
		helpers.assert_eq(tree.b, { sections = {} })
		helpers.assert_eq(warned, { "delay=2", "priority=101" })
		local _, silent = parse("[a]\ncolor = 1", "verbatim")
		helpers.assert_eq(silent, {})
	end)

	helpers.it("admits a finite offset, a delay from zero and a whole priority", function()
		helpers.assert_eq(Overrides.is_delay_offset(-3), true)
		for _, value in ipairs({ math.huge, -math.huge, 0 / 0, "1" }) do
			helpers.assert_eq(Overrides.is_delay_offset(value), false, tostring(value))
		end
		helpers.assert_eq({ Overrides.is_delay(0), Overrides.is_delay(-1), Overrides.is_delay("1") },
			{ true, false, false })
		helpers.assert_eq({ Overrides.is_priority(0), Overrides.is_priority(100), Overrides.is_priority(-1),
			Overrides.is_priority(1.5) }, { true, true, false, false })
	end)
end)
