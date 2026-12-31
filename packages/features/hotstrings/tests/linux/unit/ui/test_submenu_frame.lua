--- tests/unit/hotstrings/ui/test_submenu_frame.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Frame Test (Linux driver)
--- DESCRIPTION:
--- The parent row of the Hotstrings submenu, its switch, the scope restore and
--- clear, the reload and the search rows: what each one shows and what a click
--- asks of its owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")

local find, at = World.find, World.at

--- Gives the world's menu context a dynamic-hotstrings manager.
local function with_dynamic(world) world.ctx.dyn_hotstrings = Owners.dynamic(world) end

--- The switch, first row of the submenu.
local function switch(world) return at(world.rows(), "menu.hotstrings.enable") end





-- =============================
-- =============================
-- ======= 1/ The parent =======
-- =============================
-- =============================

--- Two loaded categories of three and four active hotstrings.
local function two_categories(world)
	world.groups = { "autocorrection", "rolls" }
	world.categories = { autocorrection = { count = 9 }, rolls = { count = 9 } }
	world.active = { autocorrection = 3, rolls = 4 }
end

helpers.describe("Hotstrings parent row (linux)", function()
	helpers.it("totals the active hotstrings and ticks when one can expand", function()
		World.run(two_categories, function(world)
			local parent = world.build()
			helpers.assert_eq(parent.label, "Hotstrings (7)")
			helpers.assert_eq(parent.checked, true)
		end)
	end)

	helpers.it("counts nothing without a group list, a count reader or groups", function()
		for _, strip in ipairs({ function(c) c.get_groups = nil end, function(c) c.active_count = nil end,
			function(c) c.get_groups = function() return nil end end,
			function(c) c.active_count = function() return nil end end }) do
			World.run(function(world)
				two_categories(world)
				strip(world.config)
			end, function(world)
				helpers.assert_eq(world.build().label, "Hotstrings")
			end)
		end
	end)

	helpers.it("is unchecked with every gate closed and no dynamic hotstrings", function()
		for _, case in ipairs({
			{ dyn = nil },
			{ dyn = "not a manager" },
			{ dyn = { active_count = function() return 0 end } },
			{ dyn = { is_enabled = function() return false end } },
			{ dyn = { is_enabled = function() return "yes" end } },
		}) do
			World.run(function(world)
				world.any = false
				world.ctx.dyn_hotstrings = case.dyn
			end, function(world)
				helpers.assert_eq(world.build().checked, false)
				helpers.assert_eq(switch(world).checked, false)
			end)
		end
	end)

	helpers.it("is ticked by the dynamic hotstrings alone", function()
		for _, strip in ipairs({ false, true }) do
			World.run(function(world)
				world.any = false
				with_dynamic(world)
				if strip then world.config.any_enabled = nil end
			end, function(world)
				helpers.assert_eq(world.build().checked, true)
				helpers.assert_eq(switch(world).checked, true)
			end)
		end
	end)
end)

helpers.describe("Hotstrings parent row without its parts (linux)", function()
	helpers.it("says hotstrings are unavailable without a configuration", function()
		World.run(function(world) world.ctx.config = nil end, function(world)
			local parent = world.build()
			helpers.assert_eq(World.titles(parent.submenu), { "menu.hotstrings.unavailable" })
			helpers.assert_eq(parent.label, "Hotstrings")
			helpers.assert_nil(parent.checked)
		end)
	end)

	helpers.it("draws an empty entry when the unavailable row cannot be declared", function()
		World.run(function(world)
			world.ctx.config = "broken"
			world.manifest = function(root) root.linux_hotstrings_absent_rows = nil end
		end, function(world)
			helpers.assert_eq(world.build(), {})
		end)
	end)

	helpers.it("draws nothing when the parent is no longer declared, or no renderer loads", function()
		World.run(function(world)
			world.manifest = function(root) root.top_level = {} end
		end, function(world)
			helpers.assert_nil(world.build())
		end)
		for _, broken in ipairs({ false, "not a renderer" }) do
			World.run(function(world) world.modules["menu.engine.manifest_menu"] = broken end, function(world)
				helpers.assert_nil(world.build())
				world.ctx.config = nil
				helpers.assert_nil(world.build())
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ The master switch =======
-- ====================================
-- ====================================

helpers.describe("Hotstrings switch (linux)", function()
	helpers.it("switches every gate on and announces it", function()
		World.run(function(world) world.any, world.dynamic.on = false, false end, function(world)
			switch(world).fn()
			helpers.assert_eq(#Owners.calls(world, "enable_all"), 1)
			helpers.assert_eq(#Owners.calls(world, "disable_all"), 0)
			helpers.assert_eq(world.features, { { "notify.hotstrings", true } })
			helpers.assert_eq(world.changes, 1)
		end)
	end)

	helpers.it("switches the gates and the dynamic hotstrings off", function()
		World.run(with_dynamic, function(world)
			switch(world).fn()
			helpers.assert_eq(#Owners.calls(world, "disable_all"), 1)
			helpers.assert_eq(#Owners.calls(world, "enable_all"), 0)
			helpers.assert_eq(Owners.calls(world, "dynamic_set_enabled"), { { false } })
			helpers.assert_eq(world.features, { { "notify.hotstrings", false } })
			helpers.assert_eq(world.changes, 1)
		end)
	end)

	helpers.it("leaves dynamic hotstrings that are already off, or cannot say, alone", function()
		for _, dyn in ipairs({ false, "text", { is_enabled = false }, { is_enabled = function() return false end } }) do
			World.run(function(world) world.ctx.dyn_hotstrings = dyn or nil end, function(world)
				switch(world).fn()
				helpers.assert_eq(#Owners.calls(world, "disable_all"), 1)
				helpers.assert_eq(world.changes, 1)
				helpers.assert_eq(#world.features, 1)
			end)
		end
	end)

	helpers.it("announces nothing when a writer refuses", function()
		for _, refused in ipairs({ "disable_all", "dynamic_set_enabled", "enable_all" }) do
			World.run(function(world)
				with_dynamic(world)
				if refused == "enable_all" then
					world.any, world.dynamic.on = false, false
				end
				world.answers[refused] = false
			end, function(world)
				switch(world).fn()
				helpers.assert_eq(world.features, {})
				helpers.assert_eq(world.changes, 0)
				if refused == "disable_all" then
					helpers.assert_eq(#Owners.calls(world, "dynamic_set_enabled"), 0, "a refused gate write stops there")
				end
			end)
		end
	end)

	helpers.it("announces the switch without a repaint listener", function()
		World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
			switch(world).fn()
			helpers.assert_eq(#world.features, 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Scope and tools =======
-- ==================================
-- ==================================

helpers.describe("Hotstrings scope and tool rows (linux)", function()
	for title, mode in pairs({ ["common.restore_recommended"] = "recommended", ["common.clear_to_system"] = "clear" }) do
		helpers.it("applies the " .. mode .. " scope at once and lets the dictionary follow", function()
			World.run(with_dynamic, function(world)
				helpers.assert_eq(at(world.rows(), title).fn(), true)
				local calls = Owners.calls(world, "scope_apply")
				helpers.assert_eq(#calls, 1)
				helpers.assert_eq(calls[1][1], mode)
				helpers.assert_true(rawequal(calls[1][2].dynamic, world.ctx.dyn_hotstrings))
				helpers.assert_true(rawequal(calls[1][2].preview, world.ctx.tooltip_preview))
				helpers.assert_eq(Owners.calls(world, "layer_changed"), { { "hotstrings scope" } })
				helpers.assert_eq(Owners.calls(world, "typography_refresh"), { { "hotstrings scope" } })
				helpers.assert_eq(world.changes, 1)
				helpers.assert_eq(#world.prompts + #world.asks, 0, "neither asks first")
			end)
		end)
	end

	helpers.it("changes nothing downstream when the scope owner refuses", function()
		World.run(function(world) world.answers.scope_apply = false end, function(world)
			helpers.assert_eq(at(world.rows(), "common.clear_to_system").fn(), false)
			helpers.assert_eq(Owners.calls(world, "layer_changed"), {})
			helpers.assert_eq(Owners.calls(world, "typography_refresh"), {})
			helpers.assert_eq(world.changes, 0)
		end)
	end)

	helpers.it("applies a scope without a repaint listener", function()
		World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
			helpers.assert_eq(at(world.rows(), "common.restore_recommended").fn(), true)
		end)
	end)

	helpers.it("rereads the catalogue and opens the search", function()
		World.run(nil, function(world)
			local rows = world.rows()
			at(rows, "menu.global.reload").fn()
			helpers.assert_eq(#Owners.calls(world, "reload"), 1)
			helpers.assert_eq(at(rows, "menu.hotstrings.palette").fn(), "opened")
			helpers.assert_eq(#Owners.calls(world, "palette_open"), 1)
			helpers.assert_eq(at(rows, "menu.hotstrings.learned_words").fn(), "opened")
			helpers.assert_eq(#Owners.calls(world, "learned_words_open"), 1)
			helpers.assert_eq(at(rows, "menu.hotstrings.gif_search").fn(), "opened")
			helpers.assert_eq(#Owners.calls(world, "gif_search_open"), 1)
			world.config.reload = nil
			at(rows, "menu.global.reload").fn()
		end)
	end)

	helpers.it("keeps the context's own header captions", function()
		World.run(function(world)
			world.ctx.section_label = function(key) return "counted " .. key end
			world.ctx.state_getters = { from_the_context = function() return true end }
			world.manifest = function(root)
				table.insert(root.hotstrings_menu, { type = "check", id = "context_check", i18n = "context.check",
					checked_when = { "from_the_context" } })
			end
		end, function(world)
			local rows = world.rows()
			helpers.assert_true(find(rows, "counted menu.hotstrings.header_common") ~= nil, World.text(rows))
		end)
	end)

	helpers.it("keeps the context's state readers for the declared rows", function()
		World.run(function(world)
			world.ctx.state_getters = { from_the_context = function() return true end }
			world.manifest = function(root)
				table.insert(root.hotstrings_menu, { type = "check", id = "scope_clear_check", command = "scope_clear",
					i18n = "context.check", checked_when = { "from_the_context" } })
			end
		end, function(world)
			helpers.assert_eq(at(world.rows(), "context.check").checked, true)
		end)
	end)
end)

helpers.describe("Hotstrings « leave my text alone » row (linux)", function()
	helpers.it("(leave-text-alone) turns the switch over", function()
		World.run(nil, function(world)
			local Quiet = require("hotstrings.engine.matcher.quiet_typing")
			Quiet.install(function() return "★" end)
			helpers.assert_eq(at(world.rows(), "menu.hotstrings.leave_text_alone").fn(), true)
			helpers.assert_eq(Quiet.is_on(), true)
			Quiet.install(function() return "★" end)
		end)
	end)
end)

helpers.describe("Hotstrings submenu diagnostics (linux)", function()
	helpers.it("logs under its own module name", function()
		World.run(function(world) world.ctx.dyn_hotstrings = nil end, function(world)
			world.rows()
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq(world.logs[1].tag, "hotstrings.ui.menu.hotstrings")
		end)
	end)
end)
