--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_groups.lua

--- ==============================================================================
--- MODULE: Hotstring Category Switch Tests (Linux)
--- DESCRIPTION:
--- Switches categories alone and all together, and counts what each one fires:
--- which calls commit, which change nothing, what each answers and redraws.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local CHOICES = "[hotstrings.groups]\nrolls = true\n[hotstrings.modules.rolls]\nhc = true\n"

local function common(body, choices, extra)
	local categories = { rolls = { sections = { hc = {}, sx = {} } }, sfb = {} }
	for id, category in pairs(extra or {}) do categories[id] = category end
	World.booted({ choices = choices or CHOICES, categories = categories }, body)
end

--- What a call answered, with no engine load and no redraw.
local function untouched(w, expected, ...)
	helpers.assert_eq({ ... }, expected)
	helpers.assert_eq(w.engine.loads, 0)
	helpers.assert_eq(w.changes, 0)
end

helpers.describe("switching one category", function()
	helpers.it("commits nothing when it already is as asked", function()
		common(function(w, config)
			untouched(w, { true }, config.enable_group("rolls"))
			untouched(w, { true }, config.disable_group("sfb"))
		end)
	end)

	helpers.it("refuses a name that is no configuration key, quietly", function()
		common(function(w, config)
			untouched(w, { false }, config.enable_group("a.b"))
			untouched(w, { false }, config.disable_group("a.b"))
			untouched(w, { false }, config.toggle_group("a.b"))
			helpers.assert_eq(World.logged(w, "error", "a.b"), 0)
		end)
	end)

	helpers.it("names each change in the log", function()
		common(function(w, config)
			helpers.assert_eq(config.enable_group("sfb"), true)
			helpers.assert_eq(config.disable_group("sfb"), true)
			helpers.assert_eq(config.toggle_group("sfb"), true)
			for _, label in ipairs({ "enable", "disable", "toggle" }) do
				helpers.assert_eq(World.logged(w, "info", "Category 'sfb' " .. label .. " committed"), 1)
			end
		end)
	end)

	helpers.it("redraws after a committed toggle only", function()
		common(function(w, config)
			helpers.assert_eq(config.toggle_group("sfb"), true)
			helpers.assert_eq(w.changes, 1)
			w.refuse.write = true
			helpers.assert_eq(config.toggle_group("sfb"), false)
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("names the scope that refuses a toggle", function()
		common(function(w, config)
			config.acquire({})
			local committed, reason = config.toggle_group("sfb")
			helpers.assert_eq({ committed, reason }, { false, "scope-pending" })
			helpers.assert_eq(World.logged(w, "error", "toggle refused"), 0)
		end)
	end)

	helpers.it("reads every category off while the choices are unreadable", function()
		World.run(function(w)
			World.write(w.config_path, "[hotstrings\n")
			helpers.assert_eq(w.config.init(w.engine, w.hot), false)
			helpers.assert_eq(w.config.is_group_enabled("rolls"), false)
			helpers.assert_eq(w.config.is_section_checked("rolls", "hc"), false)
			helpers.assert_eq(w.config.any_enabled(), false)
			helpers.assert_nil(w.config.configuration_snapshot())
		end)
	end)
end)

helpers.describe("switching every category", function()
	helpers.it("enables exactly what is off, passing over an unaddressable one", function()
		common(function(w, config)
			-- rolls.sx, then sfb's gate: the open gate and ticked section stay.
			helpers.assert_eq(config.enable_all(), 2)
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(World.logged(w, "info", "Enable every category committed (2 choice(s))."), 1)
			helpers.assert_eq(config.is_section_checked("rolls", "sx"), true)
			w.engine.loads, w.changes = 0, 0
			untouched(w, { 0 }, config.enable_all())
		end, nil, { ["a.b"] = { sections = { hc = {} } } })
	end)

	helpers.it("disables exactly the open gates and keeps the section choices", function()
		common(function(w, config)
			helpers.assert_eq(config.any_enabled(), true)
			helpers.assert_eq(config.disable_all(), 2)
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(World.logged(w, "info", "Disable every category committed (2 choice(s))."), 1)
			helpers.assert_eq(config.any_enabled(), false)
			helpers.assert_eq(config.is_section_checked("rolls", "hc"), true)
			w.engine.loads, w.changes = 0, 0
			untouched(w, { 0 }, config.disable_all())
		end, "[hotstrings.groups]\nrolls = true\nmagickey = true\n[hotstrings.modules.rolls]\nhc = true\n",
			{ magickey = {}, ["a.b"] = {} })
	end)

	helpers.it("answers false when the change is refused", function()
		common(function(w, config)
			w.refuse.write = true
			helpers.assert_eq(config.enable_all(), false)
			helpers.assert_eq(config.disable_all(), false)
			helpers.assert_eq(w.changes, 0)
		end)
	end)
end)

helpers.describe("the count of what a category fires", function()
	local function count(category, id)
		local answer
		common(function(_, config) answer = config.active_count(id) end,
			"[hotstrings.groups]\nrolls = true\n[hotstrings.modules.rolls]\nhc = true\nsx = true\n",
			{ rolls = category })
		return answer
	end

	helpers.it("is nothing for an unknown or switched off category", function()
		helpers.assert_eq(count({ count = 7 }, "gone"), 0)
		common(function(_, config)
			helpers.assert_eq(config.active_count("sfb"), 0)
		end, nil, { sfb = { count = 7 } })
		-- A choice outliving its category is still on, and counts nothing.
		common(function(_, config)
			helpers.assert_eq(config.active_count("gone"), 0)
		end, "[hotstrings.groups]\ngone = true\n")
	end)

	helpers.it("is the whole count of a category without sections", function()
		helpers.assert_eq(count({ count = 7 }, "rolls"), 7)
		helpers.assert_eq(count({ count = 7, sections_order = {} }, "rolls"), 7)
		helpers.assert_eq(count({}, "rolls"), 0)
	end)

	helpers.it("adds the ticked sections only", function()
		local sections = { hc = { count = 3 }, sx = { count = 4 }, comma = { count = 50 }, bare = {} }
		helpers.assert_eq(count({ count = 99, sections = sections,
			sections_order = { "hc", "comma", "sx", "bare", "absent" } }, "rolls"), 7)
		helpers.assert_eq(count({ count = 99, sections_order = { "hc" } }, "rolls"), 0)
	end)
end)

return helpers
