--- tests/unit/menu/ui/controller/test_menu_init_mut_tree.lua

--- ==============================================================================
--- MODULE: Menu Controller Tree Tests
--- DESCRIPTION:
--- The dynamic menu before the prime, and the prime, of the menu controller,
--- over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- ===============================
-- ===============================
-- ======= 1/ Dynamic Menu =======
-- ===============================
-- ===============================

helpers.describe("menu controller before its prime", function()
	helpers.it("builds on the first open, then serves the cache", function()
		World.run(function(w)
			w.start()
			w.clear()
			helpers.assert_true(w.provider() == w.tree)
			helpers.assert_eq(w.count("Builder.generate"), 1)
			helpers.assert_eq(w.last("PhaseStats.count")[1], "menu.open_cold_rebuild")
			helpers.assert_eq(w.last("Builder.generate")[1].paused, false)
			helpers.assert_true(w.last("gate.wrap")[1] == w.tree)
			helpers.assert_eq(w.count("Badge.opened"), 1)
			helpers.assert_eq(w.count("Tray.setMenu"), 0, "the native menu keeps its callback until the prime")
			helpers.assert_eq(w.lines("debug"),
				{ "Menu open → cold rebuild (dirty=true, cache=false, pause_flip=false)." })
			w.clear()
			helpers.assert_true(w.provider() == w.tree)
			helpers.assert_eq(w.count("Builder.generate"), 0)
			helpers.assert_eq(w.last("PhaseStats.count")[1], "menu.open_from_cache")
			helpers.assert_eq(w.lines("debug"), { "Menu open → served from cache (cold path)." })
			helpers.assert_eq(w.count("Badge.opened"), 1)
		end)
	end)

	helpers.it("builds again when the pause flips", function()
		World.run(function(w)
			w.start()
			w.context()
			w.clear()
			w.on["is_paused"] = true
			w.provider()
			helpers.assert_eq(w.last("Builder.generate")[1].paused, true)
			helpers.assert_eq(w.lines("debug"),
				{ "Menu open → cold rebuild (dirty=false, cache=true, pause_flip=true)." })
			w.provider()
			helpers.assert_eq(w.count("Builder.generate"), 1)
		end)
	end)

	helpers.it("builds again after a change, even with a cached tree", function()
		World.run(function(w)
			w.start()
			w.context().updateMenu()
			w.clear()
			w.provider()
			helpers.assert_eq(w.count("Builder.generate"), 1)
			helpers.assert_eq(w.lines("debug"),
				{ "Menu open → cold rebuild (dirty=true, cache=true, pause_flip=false)." })
		end)
	end)
end)

helpers.describe("menu controller first builds", function()
	helpers.it("builds, primes, refreshes and answers its tree without a pause owner", function()
		for _, arrange in ipairs({
			function(w) w.mods["shortcuts.engine"].is_paused = nil end,
			function(w) w.break_module("shortcuts.engine") end,
		}) do
			World.run(function(w)
				arrange(w)
				w.start()
				--- Asserts that one more tree was built, for a running driver.
				local function assert_built(count)
					helpers.assert_eq(w.count("Builder.generate"), count)
					helpers.assert_eq(w.last("Builder.generate")[1].paused, false)
				end
				helpers.assert_true(w.provider() == w.tree)
				assert_built(1)
				w.timer(2)()
				assert_built(2)
				local on_rollback = w.last("Transaction.bind")[2].on_rollback
				on_rollback()
				w.refresh()
				assert_built(3)
				on_rollback()
				helpers.assert_true(w.menu.published_tree() == w.tree)
				assert_built(4)
			end)
		end
	end)

	helpers.it("opens an empty menu when nothing was ever built, and asks again", function()
		World.run(function(w)
			w.on["Builder.generate"] = function() error("no rows", 0) end
			w.on["Badge.opened"] = function() error("no window", 0) end
			w.start()
			helpers.assert_eq(w.provider(), {})
			helpers.assert_eq(w.lines("error"), {
				"Menu tree rebuild failed (250.0 ms): no rows.",
				"The header pill measurement could not be armed: no window.",
			})
			w.on["Builder.generate"] = "text"
			w.clear()
			helpers.assert_eq(w.provider(), {})
			helpers.assert_eq(w.lines("error")[1], "Menu tree rebuild failed (250.0 ms): text.")
		end)
	end)

	helpers.it("asks for no refresh before the prime", function()
		World.run(function(w)
			w.start()
			w.context().updateMenu()
			helpers.assert_eq(w.count("hs.timer.doAfter"), 0)
			helpers.assert_eq(w.options("ClickGate.new").stale(), true)
		end)
	end)

	helpers.it("asks the login item state before the first build", function()
		World.run(function(w)
			w.start()
			local call = w.last("start_at_login")
			helpers.assert_eq(call[1], "status")
			w.clear()
			call[2]()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)
end)

helpers.describe("menu controller refused publication", function()
	helpers.it("gives up when the native menu refuses the first publication", function()
		for _, case in ipairs({ { "odd", "odd." },
			{ function() error("no menu", 0) end, "no menu\nstack traceback:" },
			{ function() error(true) end, "true." } }) do
			World.run(function(w)
				w.on["Tray.setMenu"] = case[1]
				w.on["Tray.destroy"] = function() error("no bar", 0) end
				local results = table.pack(w.start())
				helpers.assert_eq(results.n, 2)
				helpers.assert_nil(results[1])
				helpers.assert_nil(results[2])
				local prefix = "Initial native menu publication failed: " .. case[2]
				helpers.assert_eq(w.lines("error")[1]:sub(1, #prefix), prefix)
				helpers.assert_eq(w.lines("error")[1]:sub(-1), ".")
				helpers.assert_eq(w.count("Tray.destroy"), 1)
				helpers.assert_eq(w.count("start_config_watcher"), 0)
			end)
		end
	end)
end)





-- ========================
-- ========================
-- ======= 2/ Prime =======
-- ========================
-- ========================

helpers.describe("menu controller prime", function()
	helpers.it("warms the slow menus, publishes a static tree, then replays the held clicks", function()
		World.run(function(w)
			w.start()
			local fire = w.timer(2)
			w.clear()
			fire()
			helpers.assert_eq(w.order("layout.prime", "apps.prime", "tap_holds.prime", "Builder.generate",
				"Tray.setMenu", "gate.replay_inherited", "emit_once"), { "layout.prime", "apps.prime",
				"tap_holds.prime", "Builder.generate", "Tray.setMenu", "gate.replay_inherited", "emit_once" })
			helpers.assert_true(w.last("Tray.setMenu")[1] == w.tree)
			local ctx = w.last("Builder.generate")[1]
			for _, name in ipairs({ "layout.prime", "apps.prime", "tap_holds.prime" }) do
				helpers.assert_true(w.last(name)[1] == ctx, name)
			end
			helpers.assert_eq(ctx.paused, false)
			local snapshot = w.options("emit_once")
			helpers.assert_true(snapshot.state == w.state)
			helpers.assert_eq({ snapshot.version, snapshot.boot_ms, snapshot.locale, snapshot.config_dir },
				{ "9.8.7", 321, "fr", "/cfg" })
			helpers.assert_eq(w.lines("warn"), {})
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	helpers.it("bakes the live pause into the primed tree", function()
		World.run(function(w)
			w.start()
			w.on["is_paused"] = true
			w.timer(2)()
			helpers.assert_eq(w.last("Builder.generate")[1].paused, true)
		end)
	end)

	helpers.it("reports a failed prime and a failed snapshot, and goes on", function()
		World.run(function(w)
			w.mods["tap_hold.ui.menu_tap_holds"].prime = nil
			w.break_module("layouts.ui.menu.keyboard_layout")
			w.on["apps.prime"] = function() error("no folder", 0) end
			w.on["emit_once"] = function() error("no probe", 0) end
			w.start()
			local fire = w.timer(2)
			w.clear()
			fire()
			helpers.assert_eq(w.lines("warn"), { "Menu cache prime 'apps' failed: no folder." })
			helpers.assert_eq(w.lines("error"), { "Diagnostic snapshot could not be collected: no probe." })
			helpers.assert_eq(w.count("Tray.setMenu"), 1)
		end)
	end)
end)
