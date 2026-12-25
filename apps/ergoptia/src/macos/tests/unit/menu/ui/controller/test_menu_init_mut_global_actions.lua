--- tests/unit/menu/ui/controller/test_menu_init_mut_global_actions.lua

--- ==============================================================================
--- MODULE: Menu Controller Global Actions Tests
--- DESCRIPTION:
--- The global actions owner, its ports and its refusals at the boot of the menu
--- controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- ========================
-- ========================
-- ======= 1/ Owner =======
-- ========================
-- ========================

helpers.describe("menu controller global actions owner", function()
	helpers.it("receives the live owners, the reset files and the sorted gesture slots", function()
		World.run(function(w)
			w.start()
			local deps = w.options("GlobalActions.create")
			helpers.assert_true(deps.state == w.state)
			helpers.assert_true(deps.restore_state
				== w.mods["settings.ui.menu.preferences_transaction"].restore_table)
			local storage = w.mods["core.fs.adapters.storage"]
			helpers.assert_true(deps.settings.get == storage.get and deps.settings.set == storage.set
				and deps.settings.get_keys == storage.keys, "the settings ports")
			helpers.assert_true(deps.file_mover == w.file_mover)
			helpers.assert_true(deps.reset_journal == w.journal)
			helpers.assert_eq(w.last("Journal.create")[1], "/cfg/ConfigTomlPath.journal")
			helpers.assert_eq(deps.reset_paths, { "/cfg/ConfigTomlPath", "/cfg/TapHoldConfigPath" })
			helpers.assert_true(deps.gestures == w.gestures)
			helpers.assert_eq(deps.gesture_slots, { "pinch_in", "swipe_left", "tap_4" })
			helpers.assert_true(deps.gesture_defaults == w.mods["gestures.engine"].DEFAULT_GESTURES)
			helpers.assert_true(deps.shortcuts == w.mods["shortcuts.engine"])
			helpers.assert_eq(deps.script_defaults, { escape = "script_quit" })
			helpers.assert_true(deps.karabiner == w.karabiner)
			helpers.assert_true(w.logged("debug", 'Module "gestures core" loaded successfully (gestures.engine).'))
		end)
	end)

	helpers.it("refuses every global action without an owner", function()
		World.run(function(w)
			w.on["GlobalActions.create"] = function() return nil end
			helpers.assert_true(w.start() == w.menubar)
			local actions = w.actions()
			w.clear()
			helpers.assert_eq(actions.factory_reset(), false)
			helpers.assert_eq(actions.uninstall(), false)
			helpers.assert_eq(w.lines("error"), {
				"Factory reset transaction owner is unavailable.",
				"Uninstall refused because the global action owner is unavailable.",
			})
			helpers.assert_eq(w.count("uninstall"), 0)
			actions.quit()
			helpers.assert_eq(w.options("quit_confirmation.run").quit(), false)
			helpers.assert_eq(w.count("request_user_exit"), 0)
			helpers.assert_eq(w.count("notify"), 1)
		end)
	end)

	helpers.it("still boots without the gestures and shortcuts engines", function()
		World.run(function(w)
			w.break_module("gestures.engine")
			w.break_module("shortcuts.engine")
			helpers.assert_true(w.start() == w.menubar)
			local deps = w.options("GlobalActions.create")
			helpers.assert_eq(deps.gesture_slots, {})
			helpers.assert_eq(deps.gesture_defaults, {})
			helpers.assert_nil(deps.script_defaults)
			helpers.assert_nil(deps.shortcuts)
			helpers.assert_eq(w.lines("error"), {
				'Failed to load "shortcuts engine" (shortcuts.engine): broken.',
				'Failed to load "gestures core" (gestures.engine): broken.',
			})
		end)
	end)

	helpers.it("has no gesture slot or script default an engine does not declare", function()
		World.run(function(w)
			w.mods["gestures.engine"] = {}
			w.mods["shortcuts.engine"].DEFAULT_STATE = nil
			w.start()
			local deps = w.options("GlobalActions.create")
			helpers.assert_eq(deps.gesture_slots, {})
			helpers.assert_eq(deps.gesture_defaults, {})
			helpers.assert_nil(deps.script_defaults)
		end)
	end)
end)

helpers.describe("menu controller global actions ports", function()
	helpers.it("captures the preferences and synchronises the runtime through the menu", function()
		World.run(function(w)
			w.start()
			local deps = w.options("GlobalActions.create")
			local core = w.last("Preferences.build_initial_state")[3]
			w.clear()
			helpers.assert_eq(deps.capture_preferences(), { snapshot = 2 })
			local call = w.last("Preferences.snapshot")
			helpers.assert_true(call[1] == w.state and call[2] == w.args.hotfiles and call[3] == core)

			local candidate = { gestures = true }
			helpers.assert_eq(deps.sync_runtime(candidate, true), true)
			local sync = w.last("sync")
			helpers.assert_true(sync[1] == w.state and sync[2] == candidate)
			helpers.assert_eq(sync[3], false)
			helpers.assert_eq(sync[4].restoring, true)
			helpers.assert_eq(deps.sync_runtime(candidate, "yes"), true)
			helpers.assert_eq(w.last("sync")[4].restoring, false)
			w.on["sync"] = function() return "odd", World.report() end
			helpers.assert_eq(deps.sync_runtime(candidate, false), false)
		end)
	end)

	helpers.it("reloads for the factory reset and reads the pending termination", function()
		World.run(function(w)
			w.start()
			local deps = w.options("GlobalActions.create")
			local on_aborted = function() end
			w.on["request_reload_owned"] = "accepted"
			helpers.assert_eq(deps.request_reload(on_aborted), "accepted")
			local call = w.last("request_reload_owned")
			helpers.assert_eq(call[1], "factory_reset")
			helpers.assert_true(call[2] == on_aborted)
			w.on["Termination.is_pending"] = "pending"
			helpers.assert_eq(deps.terminal_pending(), "pending")
		end)
	end)

	helpers.it("aborts the boot without a reset journal", function()
		World.run(function(w)
			w.on["Journal.create"] = function() return nil, "disk refused" end
			helpers.assert_nil(w.start())
			helpers.assert_eq(w.lines("error"), { "Factory-reset journal owner is unavailable: disk refused." })
			helpers.assert_eq(w.count("GlobalActions.create"), 0)
		end)
	end)

	helpers.it("admits a private program only while no global action is pending", function()
		World.run(function(w)
			w.start()
			local admission = w.last("configure_program_admission")[1]
			helpers.assert_eq(admission(), true)
			w.on["owner.is_pending"] = true
			helpers.assert_eq(admission(), false)
		end)
	end)

	helpers.it("admits no private program without an owner, and refuses an unregistered admission", function()
		World.run(function(w)
			local admission
			w.on["GlobalActions.create"] = function() return nil end
			w.on["configure_program_admission"] = function(received)
				admission = received
				return "odd"
			end
			local refusal = "Private program admission could not be registered"
			helpers.assert_eq(helpers.assert_throws(w.start):sub(-#refusal), refusal)
			helpers.assert_eq(admission(), false)
		end)
	end)
end)
