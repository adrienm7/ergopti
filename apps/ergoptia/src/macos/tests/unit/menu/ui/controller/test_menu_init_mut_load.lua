--- tests/unit/menu/ui/controller/test_menu_init_mut_load.lua

--- ==============================================================================
--- MODULE: Menu Controller Load and Stop Tests
--- DESCRIPTION:
--- The sub-module loading, the answers before a boot and the stop of the
--- watchers of the menu controller, over recording doubles of every module it
--- wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- ==========================
-- ==========================
-- ======= 1/ Loading =======
-- ==========================
-- ==========================

helpers.describe("menu controller loading", function()
	helpers.it("loads every sub-menu and engine under its key and says so", function()
		World.run(function(w)
			local menu = w.load()
			helpers.assert_eq(w.lines("debug"), {
				'Module "gestures menu" loaded successfully (gestures.ui.menu.gestures).',
				'Module "shortcuts menu" loaded successfully (shortcuts.ui.menu.shortcuts).',
				'Module "keyboard layout menu" loaded successfully (layouts.ui.menu.keyboard_layout).',
				'Module "hotstrings menu" loaded successfully (hotstrings.ui.menu.hotstrings).',
				'Module "AI menu" loaded successfully (ai.ui.menu).',
				'Module "metrics menu" loaded successfully (metrics.ui.menu.metrics).',
				'Module "tap-holds menu" loaded successfully (tap_hold.ui.menu_tap_holds).',
				'Module "apps menu" loaded successfully (apps.ui.menu.apps).',
				'Module "keep-awake menu" loaded successfully (menu.ui.builder.keep_awake).',
				'Module "about/update menu" loaded successfully (updater.ui.menu_about).',
				'Module "AI engine" loaded successfully (ai.engine).',
				'Module "metrics engine" loaded successfully (metrics.engine).',
				'Module "shortcuts engine" loaded successfully (shortcuts.engine).',
				'Module "dynamic hotstrings engine" loaded successfully (hotstrings.engine.dynamic).',
				'Module "CapsWord auto-off settings" loaded successfully (keyboard.engine.capsword_auto_off).',
				'Module "clipboard history" loaded successfully (clipboard.engine.history_owner).',
			})
			helpers.assert_eq(w.lines("error"), {})
			local expected = {
				gestures = "gestures.ui.menu.gestures", shortcuts = "shortcuts.ui.menu.shortcuts",
				keyboard_layout = "layouts.ui.menu.keyboard_layout", hotstrings = "hotstrings.ui.menu.hotstrings",
				llm = "ai.ui.menu", keystats = "metrics.ui.menu.metrics", tap_holds = "tap_hold.ui.menu_tap_holds",
				apps = "apps.ui.menu.apps", keep_awake = "menu.ui.builder.keep_awake", about = "updater.ui.menu_about",
			}
			for key, name in pairs(expected) do
				helpers.assert_true(w.menu_mods[key] == w.mods[name], key .. " must hold its own module")
			end
			helpers.assert_eq(menu._active_tasks, {})
		end)
	end)

	helpers.it("reports a sub-menu that fails to load and goes on without it", function()
		World.run(function(w)
			w.break_module("apps.ui.menu.apps", "syntax error near x")
			w.load()
			helpers.assert_nil(w.menu_mods.apps)
			helpers.assert_eq(w.lines("error"),
				{ 'Failed to load "apps menu" (apps.ui.menu.apps): syntax error near x.' })
			helpers.assert_true(w.menu_mods.about == w.mods["updater.ui.menu_about"], "the next module still loads")
		end)
	end)

	helpers.it("hands each engine it loaded to the initial state", function()
		World.run(function(w)
			w.start()
			local call = w.last("Preferences.build_initial_state")
			helpers.assert_true(call[1] == w.args.hotfiles, "the hotfiles")
			helpers.assert_true(call[2] == w.menu_mods, "the menu modules")
			local core = call[3]
			helpers.assert_true(core.llm == w.mods["ai.engine"], "the AI engine")
			helpers.assert_true(core.keystats == w.mods["metrics.engine"], "the metrics engine")
			helpers.assert_true(core.shortcuts_mod == w.mods["shortcuts.engine"], "the shortcuts engine")
			helpers.assert_true(core.capsword_auto_off == w.mods["keyboard.engine.capsword_auto_off"], "CapsWord")
			helpers.assert_true(core.keymap == w.keymap, "the keymap argument")
			helpers.assert_true(core.gestures == w.gestures, "the gestures argument")
			helpers.assert_true(core.dyn_hot_mod == w.dynamic, "the dynamic engine argument wins")
		end)
	end)

	helpers.it("keeps its own dynamic engine when the boot hands none", function()
		World.run(function(w)
			w.dynamic = nil
			w.start()
			helpers.assert_true(w.last("Preferences.build_initial_state")[3].dyn_hot_mod
				== w.mods["hotstrings.engine.dynamic"])
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Before a Boot =======
-- ================================
-- ================================

helpers.describe("menu controller before the menu exists", function()
	helpers.it("refuses a reading choice and says why", function()
		World.run(function(w)
			local menu = w.load()
			helpers.assert_eq(menu.set_reading_preference("reading.choice", "large"), false)
			helpers.assert_eq(w.lines("error"),
				{ "A reading choice came before the menu bar exists; it is not saved." })
			helpers.assert_eq(w.count("reading.set"), 0)
		end)
	end)

	helpers.it("has no timed rebuild", function()
		World.run(function(w) helpers.assert_nil(w.load().timed_rebuild()) end)
	end)

	helpers.it("stops nothing but the badge measure", function()
		World.run(function(w)
			local menu = w.load()
			w.clear()
			helpers.assert_eq(menu.stop_watchers(), true)
			helpers.assert_eq(#w.calls, 1)
			helpers.assert_eq(w.calls[1].name, "Badge.stop")
			helpers.assert_eq(w.lines("debug"), { "Menubar watchers stopped." })
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Stopping =======
-- ===========================
-- ===========================

local OWNERS = {
	{ "config_watcher.stop", "_watcher", "config_watcher", "Menubar config watcher" },
	{ "theme_watcher.stop", "_theme_watcher", "theme_watcher", "Menubar theme watcher" },
	{ "checks.stop", "_update_checks", "checks", "Automatic update checks" },
	{ "rates.stop", "_daily_rates", "rates", "Exchange rates" },
	{ "sources_cache.stop", "_layout_sources_cache", "sources_cache", "Keyboard layout sources cache" },
}

helpers.describe("menu controller stop_watchers", function()
	helpers.it("hands the held clicks over, then stops and releases each owner once", function()
		World.run(function(w)
			w.start()
			local menu = w.menu
			helpers.assert_true(menu._watcher == w.config_watcher)
			helpers.assert_true(menu._theme_watcher == w.theme_watcher)
			helpers.assert_true(menu._update_checks == w.checks)
			helpers.assert_true(menu._daily_rates == w.rates)
			helpers.assert_true(menu._layout_sources_cache == w.sources_cache)
			w.clear()
			helpers.assert_eq(menu.stop_watchers(), true)
			local names = {}
			for _, call in ipairs(w.calls) do names[#names + 1] = call.name end
			helpers.assert_eq(names, { "gate.handoff", "config_watcher.stop", "theme_watcher.stop", "checks.stop",
				"rates.stop", "sources_cache.stop", "Badge.stop" })
			helpers.assert_true(w.last("checks.stop")[1] == w.checks, "stop is called as a method")
			for _, field in ipairs({ "_watcher", "_theme_watcher", "_update_checks", "_daily_rates", "_layout_sources_cache" }) do
				helpers.assert_nil(menu[field], field .. " is released")
			end
			helpers.assert_eq(w.lines("debug"), { "Menubar watchers stopped." })
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	for _, owner in ipairs(OWNERS) do
		helpers.it("keeps " .. owner[4] .. " for a retry when its stop is refused or raises", function()
			World.run(function(w)
				w.start()
				w.clear()
				w.on[owner[1]] = false
				helpers.assert_eq(w.menu.stop_watchers(), false)
				helpers.assert_true(w.menu[owner[2]] == w[owner[3]], "the refused owner is retained")
				helpers.assert_eq(w.lines("error"),
					{ owner[4] .. " stop failed; exact capability retained for retry: false" })
				helpers.assert_eq(w.lines("debug"), {})

				w.clear()
				w.on[owner[1]] = function() error("native refusal", 0) end
				helpers.assert_eq(w.menu.stop_watchers(), false)
				helpers.assert_true(w.menu[owner[2]] == w[owner[3]], "the raising owner is retained")
				helpers.assert_eq(w.lines("error"),
					{ owner[4] .. " stop failed; exact capability retained for retry: native refusal" })

				w.clear()
				w.on[owner[1]] = nil
				helpers.assert_eq(w.menu.stop_watchers(), true)
				helpers.assert_nil(w.menu[owner[2]])
			end)
		end)
	end

	helpers.it("reports a refused badge stop as a refused stop", function()
		World.run(function(w)
			w.start()
			w.on["Badge.stop"] = false
			w.clear()
			helpers.assert_eq(w.menu.stop_watchers(), false)
			helpers.assert_eq(w.lines("debug"), {})
		end)
	end)
end)
