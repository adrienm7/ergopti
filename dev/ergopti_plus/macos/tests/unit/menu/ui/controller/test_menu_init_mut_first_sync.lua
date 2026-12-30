--- tests/unit/menu/ui/controller/test_menu_init_mut_first_sync.lua

--- ==============================================================================
--- MODULE: Menu Controller First Sync Tests
--- DESCRIPTION:
--- The preference load, the first boot and the first synchronisation with its
--- rollback of the menu controller, over recording doubles of every module it
--- wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- =======================
-- =======================
-- ======= 1/ Load =======
-- =======================
-- =======================

helpers.describe("menu controller preference load", function()
	helpers.it("merges the saved data into the live state, then synchronises it", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.last("Preferences.load")[1], "/cfg/ConfigTomlPath")
			local merge = w.last("Preferences.merge_saved_data")
			helpers.assert_true(merge[1] == w.state and merge[2] == w.saved)
			helpers.assert_eq(w.order("Preferences.load", "Preferences.merge_saved_data", "sync"),
				{ "Preferences.load", "Preferences.merge_saved_data", "sync" })
			local sync = w.last("sync")
			helpers.assert_true(sync[1] == w.state and sync[2] == w.saved)
			helpers.assert_eq(sync[3], false)
			local deps = sync[4]
			helpers.assert_true(deps.keymap == w.keymap)
			helpers.assert_true(deps.gestures == w.gestures)
			helpers.assert_true(deps.hotstring_editor == w.mods["hotstrings.ui.hotstring_editor"])
			helpers.assert_true(deps.core_mods == w.last("Preferences.build_initial_state")[3])
			helpers.assert_eq(deps.restoring, false)
			helpers.assert_true(deps.on_runtime_demotion == w.options("llm.create").demotions.record)
			helpers.assert_eq(w.count("save"), 0)
			helpers.assert_eq(w.count("set_backend"), 0)
		end)
	end)

	helpers.it("applies the AI master switch through the AI menu once it exists", function()
		World.run(function(w)
			local boot_answer
			w.on["sync"] = function(_, _, _, deps)
				boot_answer = deps.apply_llm_enabled(true)
				return true, World.report()
			end
			w.start()
			helpers.assert_eq(boot_answer, true)
			helpers.assert_eq(w.last("keymap.set_llm_enabled")[1], true)
			helpers.assert_eq(w.count("llm.set_runtime"), 0)

			local apply = w.last("sync")[4].apply_llm_enabled
			w.clear()
			helpers.assert_eq(apply(false), true)
			helpers.assert_eq(w.last("llm.set_runtime")[1], false)
			helpers.assert_eq(w.count("keymap.set_llm_enabled"), 0)
			w.on["llm.set_runtime"] = "maybe"
			helpers.assert_eq(apply(true), false)

			w.llm_handler.set_llm_preference_runtime = nil
			helpers.assert_eq(apply(true), true)
			w.on["keymap.set_llm_enabled"] = "maybe"
			helpers.assert_eq(apply(true), false)
			w.keymap.set_llm_enabled = nil
			helpers.assert_eq(apply(true), false)
		end)
	end)

	helpers.it("has no AI master switch without a keymap and an AI menu", function()
		World.run(function(w)
			w.keymap = nil
			w.break_module("ai.ui.menu")
			w.start()
			helpers.assert_eq(w.last("sync")[4].apply_llm_enabled(true), false)
		end)
	end)

	helpers.it("sets the saved AI backend before the first sync", function()
		World.run(function(w)
			w.state.llm_backend = "mlx"
			w.start()
			helpers.assert_eq(w.last("set_backend")[1], "mlx")
			helpers.assert_eq(w.order("Preferences.merge_saved_data", "set_backend", "sync"),
				{ "Preferences.merge_saved_data", "set_backend", "sync" })
		end)
	end)
end)

helpers.describe("menu controller AI backend", function()
	helpers.it("sets no backend from an empty or a numeric value", function()
		for _, backend in ipairs({ "", 3 }) do
			World.run(function(w)
				w.state.llm_backend = backend
				w.start()
				helpers.assert_eq(w.count("set_backend"), 0)
			end)
		end
	end)

	helpers.it("never takes a load error for the AI engine", function()
		World.run(function(w)
			w.state.llm_backend = "mlx"
			w.break_module("ai.engine", { set_backend = w.port("set_backend") })
			w.start()
			helpers.assert_eq(w.count("set_backend"), 0)
		end)
	end)

	helpers.it("boots whatever the AI engine lacks", function()
		for _, arrange in ipairs({
			function(w) w.break_module("ai.engine") end,
			function(w) w.mods["ai.engine"] = {} end,
			function(w) w.mods["ai.engine"] = 5 end,
			function(w) w.on["set_backend"] = function() error("refused", 0) end end,
		}) do
			World.run(function(w)
				w.state.llm_backend = "mlx"
				arrange(w)
				helpers.assert_true(w.start() == w.menubar)
			end)
		end
	end)
end)





-- =============================
-- =============================
-- ======= 2/ First Boot =======
-- =============================
-- =============================

--- Arranges an absent config.toml.
local function absent(w)
	w.saved, w.load_status = {}, "absent"
end

helpers.describe("menu controller first boot", function()
	helpers.it("clears the old section switches, re-enables every group and seeds the file", function()
		World.run(function(w)
			absent(w)
			w.on["keymap.get_sections"] = function(name)
				if name ~= "group one.toml" then return nil end
				return { { name = "first" }, { name = "-" }, 7, { name = "module", is_module_placeholder = true },
					{ name = "last" } }
			end
			w.start()
			local cleared = {}
			for _, call in ipairs(w.find("section_keys.clear")) do
				helpers.assert_true(call[1] == w.mods["core.fs.adapters.storage"])
				cleared[#cleared + 1] = { call[2], call[3] }
			end
			helpers.assert_eq(cleared, { { "group one.toml", "first" }, { "group one.toml", "last" } })
			helpers.assert_eq(w.order("keymap.disable_group", "keymap.enable_group"),
				{ "keymap.disable_group", "keymap.enable_group", "keymap.disable_group", "keymap.enable_group" })
			helpers.assert_eq({ w.find("keymap.disable_group")[1][1], w.find("keymap.enable_group")[2][1] },
				{ "group one.toml", "group two.toml" })
			local save = w.last("exclusive")
			helpers.assert_eq(save[1], "Preference save")
			helpers.assert_true(save[2] == w.save)
			helpers.assert_eq(w.count("save"), 1)
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	helpers.it("reports a file it could not seed", function()
		World.run(function(w)
			absent(w)
			w.on["save"] = "odd"
			w.start()
			helpers.assert_eq(w.lines("error"), { "Could not seed the initial preference file." })
		end)
	end)

	helpers.it("seeds without a keymap, a group switch or a hotfile list", function()
		for _, arrange in ipairs({
			function(w) w.keymap = nil end,
			function(w) w.keymap = {} end,
			function(w) w.args.hotfiles = 5 end,
			function(w) w.on["keymap.disable_group"] = function() error("refused", 0) end end,
			function(w) w.on["keymap.enable_group"] = function() error("refused", 0) end end,
		}) do
			World.run(function(w)
				absent(w)
				arrange(w)
				helpers.assert_true(w.start() == w.menubar)
				helpers.assert_eq(w.count("save"), 1)
				helpers.assert_eq(w.count("section_keys.clear"), 0)
			end)
		end
	end)

	helpers.it("treats neither an empty file nor an absent one with data as a first boot", function()
		for _, case in ipairs({ { {}, "ok" }, { { key = 1 }, "absent" } }) do
			World.run(function(w)
				w.saved, w.load_status = case[1], case[2]
				w.start()
				helpers.assert_eq(w.count("save"), 0)
				helpers.assert_eq(w.count("keymap.enable_group"), 0)
			end)
		end
	end)
end)

helpers.describe("menu controller corrupt file", function()
	helpers.it("never saves over a corrupt file", function()
		World.run(function(w)
			w.saved, w.load_status = {}, "corrupt"
			w.start()
			helpers.assert_eq(w.count("save"), 0)
			helpers.assert_eq(w.lines("error"), { "Preference saves are read-only for this session: "
				.. "config.toml could not be read or decoded at startup." })
			helpers.assert_eq(w.last("Transaction.bind")[2].read_only_reason(),
				"config.toml could not be read or decoded at startup")
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Refusals =======
-- ===========================
-- ===========================

--- Runs a boot whose first sync answers `first` and whose rollback succeeds.
--- @param first function First synchronisation.
--- @param detail string Start of the reason the boot logs.
--- @param absent boolean|nil Whether the machine has no config.toml.
local function rolled_back(first, detail, absent)
	World.run(function(w)
		local calls = 0
		w.on["sync"] = function(...)
			calls = calls + 1
			if calls == 1 then return first(...) end
			return true, World.report({ demotions = { World.DEMOTION } })
		end
		w.on["Preferences.merge_saved_data"] = function(state) state.merged = true end
		if absent then w.saved, w.load_status = {}, "absent" end
		helpers.assert_true(w.start() == w.menubar)
		local restore = w.last("Transaction.restore_table")
		helpers.assert_true(restore[1] == w.state)
		helpers.assert_nil(w.state.merged, "the state is the one before the load")
		helpers.assert_eq(w.state.trigger_char, "*")
		local sync = w.last("sync")
		helpers.assert_true(sync[2] == restore[2], "the pre-load state is synchronised")
		helpers.assert_eq(sync[3], false)
		helpers.assert_eq(sync[4].restoring, true)
		helpers.assert_eq(w.options("llm.create").demotions.list(), { World.DEMOTION },
			"a feature refused on the way back keeps its saved value")
		local errors = w.lines("error")
		local prefix = "Initial preference synchronization did not complete (" .. detail
		helpers.assert_eq(errors[1]:sub(1, #prefix), prefix)
		local suffix = "); restoring pre-load runtime state."
		helpers.assert_eq(errors[1]:sub(-#suffix), suffix)
		helpers.assert_eq(w.lines("warn"),
			{ "Persisted preferences were rejected; the pre-load runtime state was restored." })
		helpers.assert_eq(w.count("Tray.destroy"), 0)
		local reason = w.last("Transaction.bind")[2].read_only_reason()
		if absent then
			helpers.assert_eq(#errors, 1)
			helpers.assert_nil(reason)
			helpers.assert_eq(w.count("save"), 1)
		else
			helpers.assert_eq(#errors, 2)
			helpers.assert_eq(errors[2], "Preference saves are read-only for this session: "
				.. "the saved preferences could not be applied at startup.")
			helpers.assert_eq(reason, "the saved preferences could not be applied at startup")
			helpers.assert_eq(w.count("save"), 0)
		end
	end)
end

--- Asserts one boot that aborts because its rollback did not settle.
--- @param rollback function Second synchronisation.
--- @param syncs number Expected synchronisations.
--- @param detail string Start of the logged reason.
--- @param arrange function|nil Extra world setup.
local function aborted(rollback, syncs, detail, arrange)
	World.run(function(w)
		local calls = 0
		w.on["sync"] = function()
			calls = calls + 1
			if calls == 1 then return false, nil end
			return rollback()
		end
		if arrange then arrange(w) end
		local results = table.pack(w.start())
		helpers.assert_eq(results.n, 2)
		helpers.assert_nil(results[1])
		helpers.assert_nil(results[2])
		local prefix = "Initial preference rollback did not settle; menubar startup aborted: " .. detail
		helpers.assert_eq(w.lines("error")[2]:sub(1, #prefix), prefix)
		helpers.assert_eq(w.lines("error")[2]:sub(-1), ".")
		helpers.assert_eq(w.count("Tray.destroy"), 1)
		helpers.assert_eq(w.count("Transaction.bind"), 0)
		helpers.assert_eq(calls, syncs)
	end)
end

helpers.describe("menu controller first sync refusals", function()
	helpers.it("trusts a committed sync whatever its report lists", function()
		World.run(function(w)
			w.on["sync"] = function() return true, World.report({ unsettled = { { feature = "AI" } } }) end
			helpers.assert_true(w.start() == w.menubar)
			helpers.assert_eq(w.count("sync"), 1)
			helpers.assert_eq(w.lines("error"), {})
			helpers.assert_eq(w.lines("warn"), {})
		end)
	end)

	helpers.it("isolates refused features to the session and keeps the rest", function()
		World.run(function(w)
			w.on["sync"] = function() return false, World.report({ demotions = { World.DEMOTION }, failures = { "a", "b" } }) end
			helpers.assert_true(w.start() == w.menubar)
			helpers.assert_eq(w.lines("warn"),
				{ "Saved preferences applied except 2 refused step(s), isolated to their feature." })
			helpers.assert_eq(w.lines("error"), {})
			helpers.assert_eq(w.options("llm.create").demotions.list(), { World.DEMOTION })
			helpers.assert_eq(w.count("Transaction.restore_table"), 0)
			helpers.assert_nil(w.last("Transaction.bind")[2].read_only_reason())
		end)
	end)

	helpers.it("rolls back a sync that raised, naming its traceback", function()
		rolled_back(function() error("engine crashed", 0) end,
			"the synchronization raised: engine crashed\nstack traceback:")
		rolled_back(function() error(true) end, "the synchronization raised: true)")
	end)

	helpers.it("rolls back a refusal with no usable report", function()
		for _, broken in ipairs({ "text", { demotions = {}, failures = {} }, { unsettled = {}, failures = {} },
			{ unsettled = {}, demotions = {} } }) do
			rolled_back(function() return false, broken end, "the synchronization returned no feature report)")
		end
	end)

	helpers.it("rolls back an unknown posture and names every feature", function()
		rolled_back(function()
			return false, World.report({ unsettled = { { feature = "Gestures" }, { feature = "AI" } } })
		end, "unknown runtime posture for Gestures, AI)")
		rolled_back(function() return false, World.report({ unsettled = { { feature = "AI" } } }) end,
			"unknown runtime posture for AI)")
		rolled_back(function() return false, World.report({ unsettled = { { feature = true } } }) end,
			"unknown runtime posture for true)")
	end)

	helpers.it("still seeds the file after a rollback on a machine without one", function()
		rolled_back(function() return false end, "the synchronization returned no feature report)", true)
	end)

	helpers.it("records the demotions of a rollback alone, and only from a list", function()
		World.run(function(w)
			w.start()
			local sync_runtime = w.options("GlobalActions.create").sync_runtime
			local demotions = w.options("llm.create").demotions
			for _, answer in ipairs({ 5, {} }) do
				w.on["sync"] = function() return true, answer end
				helpers.assert_eq(sync_runtime({}, true), true)
			end
			w.on["sync"] = function() return true, World.report({ demotions = { World.DEMOTION } }) end
			helpers.assert_eq(sync_runtime({}, false), true)
			helpers.assert_eq(demotions.list(), {}, "a candidate sync never records")
			helpers.assert_eq(sync_runtime({}, true), true)
			helpers.assert_eq(demotions.list(), { World.DEMOTION })
		end)
	end)

	helpers.it("aborts and removes the item when the rollback does not settle", function()
		aborted(function() return false end, 2, "false.")
		aborted(function() return "odd" end, 2, "odd.")
		-- A raised `true` is not an acknowledgement.
		aborted(function() error(true) end, 2, "true.")
		aborted(function() error("still broken", 0) end, 2, "still broken\nstack traceback:")
	end)
end)

helpers.describe("menu controller aborted boot", function()
	helpers.it("aborts without a second sync when the state itself cannot be restored", function()
		aborted(function() return true end, 1, "nil.",
			function(w) w.on["Transaction.restore_table"] = "odd" end)
	end)

	helpers.it("still aborts when the item cannot be removed", function()
		aborted(function() return false end, 2, "false.",
			function(w) w.on["Tray.destroy"] = function() error("no bar", 0) end end)
	end)
end)
