--- tests/unit/menu/ui/controller/test_menu_init_mut_save.lua

--- ==============================================================================
--- MODULE: Menu Controller Save Transaction Tests
--- DESCRIPTION:
--- The save transaction and the runtime rollback across the pending owners of
--- the menu controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- =============================
-- =============================
-- ======= 1/ Save Owner =======
-- =============================
-- =============================

helpers.describe("menu controller save transaction", function()
	helpers.it("is bound to the live owners and the boot snapshot", function()
		World.run(function(w)
			w.start()
			local call = w.last("Transaction.bind")
			helpers.assert_true(call[1] == w.mods["settings.engine.preferences.preferences"])
			local deps = call[2]
			helpers.assert_eq(deps.path, "/cfg/ConfigTomlPath")
			helpers.assert_true(deps.state == w.state and deps.initial_state == w.state)
			helpers.assert_true(deps.hotfiles == w.args.hotfiles)
			helpers.assert_true(deps.core_modules == w.engines())
			helpers.assert_true(deps.builder == w.mods["menu.ui.builder.builder"])
			helpers.assert_true(deps.hot_counter == w.mods["hotstrings.ui.menu.counter"])
			helpers.assert_eq(deps.initial_preferences, { snapshot = 1 })
			helpers.assert_true(deps.snapshot_view == w.options("llm.create").demotions.persisted_view)
			helpers.assert_nil(deps.read_only_reason())
			local snapshot = w.find("Preferences.snapshot")[1]
			helpers.assert_true(snapshot[1] == w.state and snapshot[2] == w.args.hotfiles
				and snapshot[3] == w.engines())
		end)
	end)

	helpers.it("falls back to a copy of the state when the boot snapshot fails", function()
		for _, answer in ipairs({ function() error("unreadable", 0) end, function() error({ odd = 1 }) end, "text" }) do
			World.run(function(w)
				w.on["Preferences.snapshot"] = answer
				w.start()
				local initial = w.last("Transaction.bind")[2].initial_preferences
				helpers.assert_eq(initial, w.state)
				helpers.assert_true(initial ~= w.state, "the copy is not the live table")
				local prefix = "Could not capture the initial runtime preference snapshot: "
				helpers.assert_eq(#w.lines("error"), 1)
				helpers.assert_eq(w.lines("error")[1]:sub(1, #prefix), prefix)
				helpers.assert_eq(w.lines("error")[1]:sub(-1), ".")
			end)
		end
	end)

	helpers.it("ends a demotion and marks the menu stale on a commit", function()
		World.run(function(w)
			w.on["sync"] = function() return false, World.report({ demotions = { World.DEMOTION }, failures = { "a" } }) end
			w.start()
			w.context()
			local stale = w.options("ClickGate.new").stale
			helpers.assert_eq(stale(), false)
			w.last("Transaction.bind")[2].on_commit({}, { gestures = true })
			helpers.assert_eq(stale(), true)
			helpers.assert_eq(w.options("llm.create").demotions.list(), {})
			helpers.assert_eq(w.count("hs.timer.doAfter"), 0)
		end)
	end)

	helpers.it("marks the menu stale and refreshes it on a rollback, even during the boot", function()
		World.run(function(w)
			w.on["Transaction.bind"] = function(_, deps)
				deps.on_rollback()
				return w.save, w.checkpoint
			end
			w.start()
			w.context()
			helpers.assert_eq(w.count("hs.timer.doAfter"), 0)
			w.last("Transaction.bind")[2].on_rollback()
			helpers.assert_eq(w.options("ClickGate.new").stale(), true)
			helpers.assert_eq(w.count("hs.timer.doAfter"), 1)
		end)
	end)
end)

helpers.describe("menu controller refused saves", function()
	helpers.it("tells a refused save the user asked for, not the app's own", function()
		World.run(function(w)
			w.on["sync"] = function() return true, World.report({ repairs = { "words" } }) end
			w.on["save"] = false
			w.start()
			helpers.assert_eq({ w.count("save"), w.count("hs.timer.doAfter"), w.count("notify") }, { 1, 0, 0 },
				"a repair at the start is only logged")
			helpers.assert_eq(w.options("llm.create").save_prefs(), false)
			w.last("hs.timer.doAfter")[2]()
			helpers.assert_eq(w.last("notify")[3], "error")
			w.on["save"] = true
			helpers.assert_eq(w.options("llm.create").save_prefs(), true)
			helpers.assert_eq(w.count("notify"), 1)
		end)
	end)
end)

helpers.describe("menu controller first saves", function()
	helpers.it("saves the repairs the first sync made, once", function()
		for _, saved in ipairs({ true, "odd" }) do
			World.run(function(w)
				w.on["sync"] = function() return true, World.report({ repairs = { "terminators", "words" } }) end
				w.on["save"] = saved
				w.start()
				helpers.assert_eq(w.count("save"), 1)
				helpers.assert_eq(w.lines("error"), saved == true and {}
					or { "Repaired preferences (terminators, words) could not be saved." })
			end)
		end
	end)

	helpers.it("saves a single repair too", function()
		World.run(function(w)
			w.on["sync"] = function() return true, World.report({ repairs = { "words" } }) end
			w.start()
			helpers.assert_eq(w.count("save"), 1)
		end)
	end)

	helpers.it("saves no repair without a list, after a first boot or after a rollback", function()
		for _, answer in ipairs({ 5, {} }) do
			World.run(function(w)
				w.on["sync"] = function() return true, answer end
				helpers.assert_true(w.start() == w.menubar)
				helpers.assert_eq(w.count("save"), 0)
			end)
		end
		World.run(function(w)
			w.saved, w.load_status = {}, "absent"
			w.on["sync"] = function() return true, World.report({ repairs = { "terminators" } }) end
			w.start()
			helpers.assert_eq(w.count("save"), 1, "the seed holds the repair already")
		end)
		World.run(function(w)
			local calls = 0
			w.on["sync"] = function()
				calls = calls + 1
				return calls > 1, World.report({ unsettled = calls == 1 and { { feature = "AI" } } or {}, repairs = { "x" } })
			end
			w.start()
			helpers.assert_eq(w.count("save"), 0)
		end)
	end)

	helpers.it("refuses a save asked before the transaction exists", function()
		World.run(function(w)
			w.on["Transaction.bind"] = function() return nil, w.checkpoint end
			w.saved, w.load_status = {}, "absent"
			w.start()
			helpers.assert_eq(w.lines("error"), {
				"Preference transaction used before its boot snapshot was seeded.",
				"Could not seed the initial preference file.",
			})
			helpers.assert_eq(w.count("exclusive"), 0)
			helpers.assert_eq(w.options("llm.create").save_prefs(), false)
		end)
	end)

	helpers.it("refuses every writer without an exclusive owner", function()
		World.run(function(w)
			w.start()
			w.owner.run_exclusive = nil
			helpers.assert_eq(w.options("llm.create").save_prefs(), false)
			helpers.assert_eq(w.lines("error"),
				{ "Preference save refused because the global action owner is unavailable." })
			helpers.assert_eq(w.count("save"), 0)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Rollback =======
-- ===========================
-- ===========================

local PENDING = { "chatgpt_url", "base_delay", "script_chords", "script_action" }

helpers.describe("menu controller runtime rollback", function()
	helpers.it("synchronises the snapshot over the engines when no owner is pending", function()
		World.run(function(w)
			w.start()
			local restore = w.last("Transaction.bind")[2].restore_runtime
			local core = w.engines()
			w.clear()
			local snapshot = { gestures = false }
			helpers.assert_eq(restore(snapshot), true)
			local sync = w.last("sync")
			helpers.assert_true(sync[2] == snapshot)
			helpers.assert_eq(sync[3], false)
			helpers.assert_eq(sync[4].restoring, true)
			helpers.assert_true(sync[4].core_mods == core)
			helpers.assert_true(w.last("llm.restore_runtime")[1] == snapshot)
			for _, name in ipairs(PENDING) do helpers.assert_eq(w.count(name .. ".restore_runtime"), 0) end
		end)
	end)

	helpers.it("restores before the menu's transactions exist", function()
		World.run(function(w)
			local early
			w.on["Transaction.bind"] = function(_, deps)
				early = deps.restore_runtime({})
				return w.save, w.checkpoint
			end
			w.start()
			helpers.assert_eq(early, true)
		end)
	end)

	helpers.it("lets every pending owner restore around the sync, each over the previous engines", function()
		World.run(function(w)
			w.start()
			local restore = w.last("Transaction.bind")[2].restore_runtime
			local core = w.engines()
			for _, name in ipairs(PENDING) do w.on[name .. ".pending"] = true end
			w.clear()
			helpers.assert_eq(restore({}), true)
			helpers.assert_eq(w.order("sync", "chatgpt_url.restore_runtime", "base_delay.restore_runtime",
				"script_chords.restore_runtime", "script_chords.rollback_modules", "script_action.restore_runtime",
				"script_action.rollback_modules", "chatgpt_url.rollback_modules", "llm.restore_runtime"), {
				"chatgpt_url.restore_runtime", "base_delay.restore_runtime",
				"script_chords.restore_runtime", "script_chords.rollback_modules",
				"script_action.restore_runtime", "script_action.rollback_modules",
				"chatgpt_url.rollback_modules", "sync",
				"chatgpt_url.restore_runtime", "script_chords.restore_runtime", "script_action.restore_runtime",
				"llm.restore_runtime",
			})
			local modules = w.last("sync")[4].core_mods
			helpers.assert_eq({ modules.from, modules.over.from, modules.over.over.from },
				{ "chatgpt_url", "script_action", "script_chords" })
			helpers.assert_true(modules.over.over.over == core)
		end)
	end)

	for _, name in ipairs({ "chatgpt_url", "script_chords", "script_action" }) do
		helpers.it("hands the live engines to " .. name .. " when it alone is pending", function()
			World.run(function(w)
				w.start()
				local core = w.engines()
				w.on[name .. ".pending"] = true
				helpers.assert_eq(w.last("Transaction.bind")[2].restore_runtime({}), true)
				local modules = w.last("sync")[4].core_mods
				helpers.assert_eq(modules.from, name)
				helpers.assert_true(modules.over == core)
			end)
		end)
	end
end)

helpers.describe("menu controller refused rollback", function()
	for _, name in ipairs(PENDING) do
		helpers.it("refuses when " .. name .. " cannot restore its runtime", function()
			World.run(function(w)
				w.start()
				local restore = w.last("Transaction.bind")[2].restore_runtime
				w.on[name .. ".pending"] = true
				w.on[name .. ".restore_runtime"] = "odd"
				w.clear()
				helpers.assert_eq(restore({}), false)
				helpers.assert_eq(w.count("sync"), 0)
				if name == "base_delay" then return end

				local calls = 0
				w.on[name .. ".restore_runtime"] = function()
					calls = calls + 1
					return calls == 1 or "odd"
				end
				w.clear()
				helpers.assert_eq(restore({}), false)
				helpers.assert_eq(w.count("sync"), 1)
				helpers.assert_eq(w.count("llm.restore_runtime"), 0)

				w.on[name .. ".restore_runtime"] = nil
				w.on[name .. ".rollback_modules"] = "text"
				w.clear()
				helpers.assert_eq(restore({}), false)
				helpers.assert_eq(w.count("sync"), 0)
			end)
		end)
	end

	helpers.it("refuses when the sync or the AI menu refuses", function()
		World.run(function(w)
			w.start()
			local restore = w.last("Transaction.bind")[2].restore_runtime
			w.on["llm.restore_runtime"] = "odd"
			helpers.assert_eq(restore({}), false)
			w.llm_handler.restore_preference_runtime = nil
			helpers.assert_eq(restore({}), true)
			w.on["sync"] = function() return "odd", World.report() end
			helpers.assert_eq(restore({}), false)
		end)
		World.run(function(w)
			w.break_module("ai.ui.menu")
			w.start()
			helpers.assert_eq(w.last("Transaction.bind")[2].restore_runtime({}), true)
		end)
	end)
end)
