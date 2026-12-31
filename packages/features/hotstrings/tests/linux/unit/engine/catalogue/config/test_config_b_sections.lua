--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_sections.lua

--- ==============================================================================
--- MODULE: Hotstring Section Switch Tests (Linux)
--- DESCRIPTION:
--- Toggles, creates and bulk-switches sections and category scopes, checking
--- each refusal, the choices written, the menu redraw and the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local ID = World.ID
local CHOICES = "[hotstrings.groups]\nrolls = true\n[hotstrings.modules.rolls]\nhc = true\n"

local function categories()
	return { rolls = { sections = { hc = {}, sx = {}, ["a.b"] = {}, bound = { extension = { id = "demo" } } } },
		sfb = { sections = { hc = {} } } }
end

local function common(body, choices)
	World.booted({ choices = choices or CHOICES, categories = categories() }, body)
end

local function written(w, id, section)
	return ((World.written(w).hotstrings.modules or {})[id] or {})[section]
end

--- Every entry point, refused while a scope holds the configuration.
local CALLS = {
	function(c) return c.toggle_section("rolls", "hc") end,
	function(c) return c.enable_new_sections("rolls", { "sx" }) end,
	function(c) return c.set_all_sections("rolls", true) end,
	function(c) return c.set_categories_sections({ "rolls" }, true) end,
	function(c) return c.set_category_scope_enabled({ "sfb" }, true) end,
	function(c) return c.set_category_gates_enabled({ "rolls" }, true) end,
	function(c) return c.set_extension_sections_enabled({ "rolls" }, {}, true) end,
}

helpers.describe("section switches under another scope", function()
	helpers.it("name the scope and leave everything alone", function()
		common(function(w, config)
			config.acquire({})
			for _, call in ipairs(CALLS) do
				local committed, reason = call(config)
				helpers.assert_eq({ committed, reason }, { false, "scope-pending" })
			end
			helpers.assert_eq(w.engine.loads, 0)
			helpers.assert_eq(World.logged(w, "error", ""), 0)
		end)
	end)

	helpers.it("redraw once per committed switch and name it in the log", function()
		local labels = { "Section 'rolls.hc' toggle", "New sections of 'rolls'", "Category 'rolls' sections",
			"Language sections", "Hotstring category selection", "Hotstring category gate selection",
			"Extension hotstring selection" }
		for index, call in ipairs(CALLS) do
			common(function(w, config)
				helpers.assert_eq(call(config), true)
				helpers.assert_eq(w.changes, 1)
				helpers.assert_eq(World.logged(w, "info", labels[index] .. " committed"), 1)
			end)
		end
	end)

	helpers.it("answer false and keep the menu when the file refuses", function()
		common(function(w, config)
			w.refuse.write = true
			for _, call in ipairs(CALLS) do helpers.assert_eq(call(config), false) end
			helpers.assert_eq(w.changes, 0)
		end)
	end)

	helpers.it("carry the refused write out to the caller", function()
		common(function(w, config)
			w.refuse.write = true
			for index, call in ipairs(CALLS) do
				if index == 2 or index > 4 then
					local committed, reason = call(config)
					helpers.assert_eq({ committed, reason }, { false, "injected write refusal" })
				end
			end
		end)
	end)
end)

helpers.describe("toggling one section", function()
	helpers.it("flips it both ways", function()
		common(function(w, config)
			helpers.assert_eq(config.toggle_section("rolls", "sx"), true)
			helpers.assert_eq(written(w, "rolls", "sx"), true)
			helpers.assert_eq(config.toggle_section("rolls", "sx"), true)
			helpers.assert_nil(written(w, "rolls", "sx"))
		end)
	end)

	helpers.it("refuses a name that is no configuration key, quietly", function()
		common(function(w, config)
			for _, call in ipairs({ { "a.b", "hc" }, { "rolls", "a.b" }, { "sfb", "x.y" } }) do
				helpers.assert_eq({ config.toggle_section(call[1], call[2]) }, { false })
			end
			helpers.assert_eq(World.logged(w, "error", ""), 0)
			helpers.assert_eq(w.engine.loads, 0)
		end)
	end)

	helpers.it("takes a dotted name only from the personal file that declares it", function()
		local known = { [ID] = { sections = { ["x.y"] = {} } } }
		World.personal({ categories = known, prepare = function(w) w.blind = true end }, function(w, config)
			local before = World.read(w.config_path)
			helpers.assert_eq({ config.toggle_section(ID, "z.z") }, { false })
			helpers.assert_eq({ config.toggle_section(World.OTHER, "x.y") }, { false })
			config._set_categories_for_test({ [ID] = {} })
			helpers.assert_eq({ config.toggle_section(ID, "x.y") }, { false })
			helpers.assert_eq(World.read(w.config_path), before)
			helpers.assert_eq(w.engine.loads, 0)
		end)
	end)
end)

helpers.describe("sections the user has just created", function()
	helpers.it("are switched on with their category", function()
		common(function(w, config)
			local committed, reason = config.enable_new_sections("sfb", { "hc" })
			helpers.assert_eq({ committed, reason }, { true })
			helpers.assert_eq(World.written(w).hotstrings.groups.sfb, true)
			helpers.assert_eq(written(w, "sfb", "hc"), true)
		end)
	end)

	helpers.it("need a list of names in a known category", function()
		common(function(w, config)
			for _, call in ipairs({ { "rolls", "sx" }, { "rolls", {} }, { "gone", { "sx" } }, { "rolls" } }) do
				local committed, reason = config.enable_new_sections(call[1], call[2])
				helpers.assert_eq({ committed, reason }, { false, "unknown" })
			end
			helpers.assert_eq(w.engine.loads, 0)
		end)
	end)

	helpers.it("are refused unless the category itself declares them", function()
		common(function(w, config)
			for _, name in ipairs({ "gone", "bound" }) do
				local committed, reason = config.enable_new_sections("rolls", { "sx", name })
				helpers.assert_eq({ committed, reason }, { false, "unknown" })
				helpers.assert_eq(World.logged(w, "error",
					"New section 'rolls." .. name .. "' is not in the reloaded category."), 1)
			end
			helpers.assert_eq(w.engine.loads, 0)
		end)
	end)
end)

helpers.describe("switching whole categories", function()
	helpers.it("sets the gate and every own section, skipping what has no key", function()
		common(function(w, config)
			helpers.assert_eq(config.set_all_sections("rolls", true), true)
			helpers.assert_eq(written(w, "rolls", "sx"), true)
			helpers.assert_nil(written(w, "rolls", "bound"))
			helpers.assert_eq(config.set_categories_sections({ "rolls", "sfb" }, false), true)
			helpers.assert_eq(config.is_group_enabled("rolls"), false)
			helpers.assert_eq(config.is_section_checked("rolls", "sx"), false)
		end)
	end)

	helpers.it("refuses an unknown category and a state that is no Boolean", function()
		common(function(w, config)
			helpers.assert_eq({ config.set_all_sections("rolls", "yes") }, { false })
			helpers.assert_eq({ config.set_all_sections("gone", true) }, { false })
			helpers.assert_eq({ config.set_categories_sections("rolls", true) }, { false })
			helpers.assert_eq({ config.set_categories_sections({ "rolls" }, "yes") }, { false })
			helpers.assert_eq({ config.set_categories_sections({ "rolls", "gone" }, true) }, { false })
			helpers.assert_eq(w.engine.loads, 0)
			helpers.assert_eq(World.logged(w, "error", "Unknown or unaddressable category 'gone'"), 2)
			helpers.assert_eq(World.logged(w, "error", ""), 2)
		end)
	end)
end)

helpers.describe("switching a scope of categories", function()
	helpers.it("names why the plan was refused", function()
		common(function(w, config)
			local committed, reason = config.set_category_scope_enabled({ "gone" }, true)
			helpers.assert_eq({ committed, reason }, { false, "unknown-category" })
			helpers.assert_eq(World.logged(w, "error", "Category selection refused: unknown-category."), 1)
			committed, reason = config.set_category_gates_enabled({ "gone" }, true)
			helpers.assert_eq({ committed, reason }, { false, "unknown-category" })
			helpers.assert_eq(World.logged(w, "error", "Category gate selection refused: unknown-category."), 1)
		end)
	end)

	helpers.it("moves gates without touching section choices", function()
		common(function(w, config)
			helpers.assert_eq(config.set_category_gates_enabled({ "rolls", "sfb" }, false), true)
			helpers.assert_eq(config.is_group_enabled("rolls"), false)
			helpers.assert_eq(config.is_section_checked("rolls", "hc"), true)
		end)
	end)

	helpers.it("switches an extension's gates, its bound sections and no other choice", function()
		local declared = { rolls = { sections = { hc = {}, bound = {}, other = {} } }, sfb = { sections = { hc = {}, sx = {} } } }
		World.booted({ choices = CHOICES, categories = declared }, function(_, config)
			local bound = { { group = "rolls", section = "bound" } }
			helpers.assert_eq(config.toggle_section("sfb", "hc"), true)
			helpers.assert_eq(config.set_extension_sections_enabled({ "sfb" }, bound, true), true)
			helpers.assert_eq(config.is_group_enabled("sfb"), true)
			helpers.assert_eq(config.is_section_checked("rolls", "bound"), true)
			helpers.assert_eq(config.is_section_checked("rolls", "other"), false)
			helpers.assert_eq(config.is_section_checked("sfb", "hc"), true)
			helpers.assert_eq(config.is_section_checked("sfb", "sx"), false)
		end)
	end)

	helpers.it("opens an extension none of whose sections is on with all of them", function()
		World.booted({ choices = CHOICES, categories = { sfb = { sections = { hc = {}, sx = {} } } } }, function(_, config)
			helpers.assert_eq(config.set_extension_sections_enabled({ "sfb" }, {}, false), true)
			helpers.assert_eq(config.is_section_checked("sfb", "hc"), false)
			helpers.assert_eq(config.set_extension_sections_enabled({ "sfb" }, {}, true), true)
			helpers.assert_eq(config.is_section_enabled("sfb", "hc"), true)
			helpers.assert_eq(config.is_section_enabled("sfb", "sx"), true)
		end)
	end)

	helpers.it("refuses an extension request it cannot plan", function()
		common(function(w, config)
			for _, case in ipairs({ { { "gone" }, "unknown-category" }, { "sfb", "invalid-request" } }) do
				local committed, reason = config.set_extension_sections_enabled(case[1], {}, true)
				helpers.assert_eq({ committed, reason }, { false, case[2] })
			end
			helpers.assert_eq(w.engine.loads, 0)
		end)
	end)
end)

return helpers
