--- tests/unit/menu/ui/controller/test_menu_init_mut_last_owners.lua

--- ==============================================================================
--- MODULE: Menu Controller Last Owner Tests
--- DESCRIPTION:
--- The personal features and the watchers started last of the menu controller,
--- over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- ====================================
-- ====================================
-- ======= 1/ Personal Features =======
-- ====================================
-- ====================================

helpers.describe("menu controller personal features", function()
	helpers.it("registers the named parts over the live switches", function()
		World.run(function(w)
			w.state.shortcuts = true
			w.start()
			local deps = w.options("personal_features.init")
			helpers.assert_eq(deps.owner, "macos.menu")
			helpers.assert_eq(deps.saved(), {})
			w.state.personal_shortcuts = { part = true }
			helpers.assert_true(deps.saved() == w.state.personal_shortcuts)
			helpers.assert_eq(deps.category_on(), true)
			w.state.shortcuts = "odd"
			helpers.assert_eq(deps.category_on(), false)
			helpers.assert_true(deps.default_for == w.mods["menu.engine.manifest_reader"].default_for)
			w.clear()
			deps.on_changed()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)

	helpers.it("saves a switch, or puts its former value back", function()
		World.run(function(w)
			w.start()
			local persist = w.options("personal_features.init").persist
			helpers.assert_eq(persist("part", true), true)
			helpers.assert_eq(w.state.personal_shortcuts, { part = true })
			helpers.assert_eq(w.lines("error"), {})
			w.on["save"] = "odd"
			helpers.assert_eq(persist("part", false), false)
			helpers.assert_eq(w.state.personal_shortcuts, { part = true })
			helpers.assert_eq(w.lines("error"),
				{ "Personal part 'part' could not be saved — its switch is unchanged." })
		end)
	end)

	helpers.it("loads the user's file once the parts can register, whatever it does", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.order("personal_features.init", "personal.load"),
				{ "personal_features.init", "personal.load" })
		end)
		for _, arrange in ipairs({
			function(w) w.on["personal.load"] = function() error("syntax", 0) end end,
			function(w) w.mods["shortcuts.engine.personal_shortcuts"] = {} end,
			function(w)
				-- A load error that looks like the module is still an error.
				w.break_module("shortcuts.engine.personal_shortcuts", { load = w.port("error.load") })
			end,
		}) do
			World.run(function(w)
				arrange(w)
				helpers.assert_true(w.start() == w.menubar)
				helpers.assert_eq(w.count("error.load"), 0)
			end)
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Watchers =======
-- ===========================
-- ===========================

helpers.describe("menu controller watchers", function()
	helpers.it("watches the configuration, silent for five seconds after the boot", function()
		World.run(function(w)
			w.start()
			local call = w.last("start_config_watcher")
			helpers.assert_eq(call[1], "/base/")
			helpers.assert_eq(call[3](), 105)
			helpers.assert_true(call[4] == w.mods["menu.engine.ui_restore"])
			helpers.assert_eq(call[5], { "/hs/cache" })
			helpers.assert_eq(call[6], { "/cfg/ConfigTomlPath", "/cfg/TapHoldConfigPath" })
			helpers.assert_true(w.logged("debug", "Pathwatcher boot suppression active for 5 s."))
		end)
	end)

	helpers.it("ignores the cache beside the working folder without a Hammerspoon one", function()
		World.run(function(w)
			w.hs.configdir = nil
			w.start()
			helpers.assert_eq(w.last("start_config_watcher")[5], { "./cache" })
		end)
	end)

	helpers.it("watches both layout folders, and redraws when the theme changes", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.last("sources_cache.start")[1], { "/system layouts", "/user layouts" })
			local themed = w.last("start_theme_watcher")[1]
			w.clear()
			themed()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)
end)
