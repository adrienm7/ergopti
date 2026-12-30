--- tests/unit/menu/ui/controller/test_menu_init_mut_rebuild.lua

--- ==============================================================================
--- MODULE: Menu Controller Rebuild Tests
--- DESCRIPTION:
--- The timed rebuild, the published tree and the coalesced refresh of the menu
--- controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

--- Boots a primed menu with an empty journal.
local function primed(body)
	World.run(function(w)
		w.prime()
		w.clear()
		body(w)
	end)
end





-- ==========================
-- ==========================
-- ======= 1/ Rebuild =======
-- ==========================
-- ==========================

helpers.describe("menu controller rebuild", function()
	helpers.it("records, logs and judges the time of each rebuild", function()
		primed(function(w)
			w.tree = { {}, {}, {} }
			helpers.assert_eq(w.menu.timed_rebuild().ok, true)
			helpers.assert_eq({ w.last("PhaseStats.add")[1], w.last("PhaseStats.add")[2] },
				{ "menu.rebuild", 250000000 })
			helpers.assert_eq(w.lines("info"), { "Menu tree rebuilt in 250.0 ms (3 top-level item(s))." })
			local judged = w.last("judge")
			helpers.assert_true(judged[1] == w.logger)
			helpers.assert_eq({ judged[2], judged[3], judged[4], judged[5]() },
				{ "menu", "menu.rebuild", 250, "ms budgets.menu_rebuild_ms" })
			helpers.assert_eq(w.last("Logger.is_enabled")[1], w.logger.LEVELS.INFO)
			helpers.assert_eq(w.count("Builder.get_last_item_timings"), 1, "a silent level reads no timing")
		end)
	end)

	helpers.it("names the five slowest rows when the level prints them", function()
		primed(function(w)
			w.on["Logger.is_enabled"] = true
			w.timings = { { id = "a", ms = 1 }, { id = "b", ms = 6.25 }, { id = "c", ms = 3 }, { id = "d", ms = 2 },
				{ id = "e", ms = 5 }, { id = "f", ms = 4 } }
			local rebuild = w.menu.timed_rebuild()
			helpers.assert_eq(w.lines("info"), { "Menu tree rebuilt in 250.0 ms (1 top-level item(s))."
				.. " Slowest: b=6.2 ms, e=5.0 ms, f=4.0 ms, c=3.0 ms, d=2.0 ms." })
			helpers.assert_eq(w.timings[1].id, "a", "the builder's own list keeps its order")
			local order = {}
			for index, entry in ipairs(rebuild.slowest) do order[index] = entry.id end
			helpers.assert_eq(order, { "b", "e", "f", "c", "d", "a" })
			helpers.assert_eq({ rebuild.ms, rebuild.items }, { 750, 1 })

			w.timings = { { id = "only", ms = 1 } }
			w.logs = {}
			w.menu.timed_rebuild()
			helpers.assert_eq(w.lines("info"),
				{ "Menu tree rebuilt in 250.0 ms (1 top-level item(s)). Slowest: only=1.0 ms." })
			for _, timings in ipairs({ {}, false }) do
				w.on["Builder.get_last_item_timings"] = function() return timings or nil end
				w.logs = {}
				helpers.assert_eq(w.menu.timed_rebuild().slowest, {})
				helpers.assert_eq(w.lines("info"), { "Menu tree rebuilt in 250.0 ms (1 top-level item(s))." })
			end
		end)
	end)

	helpers.it("ranks rows that took the same time", function()
		primed(function(w)
			w.on["Logger.is_enabled"] = true
			w.timings = {}
			for index = 1, 12 do w.timings[index] = { id = "same", ms = 1 } end
			helpers.assert_eq(#w.menu.timed_rebuild().slowest, 12)
			helpers.assert_eq(w.lines("info"), { "Menu tree rebuilt in 250.0 ms (1 top-level item(s))."
				.. " Slowest: same=1.0 ms, same=1.0 ms, same=1.0 ms, same=1.0 ms, same=1.0 ms." })
		end)
	end)

	helpers.it("times a rebuild that failed before any tree existed", function()
		World.run(function(w)
			w.on["Builder.generate"] = "text"
			w.start()
			local rebuild = w.menu.timed_rebuild()
			helpers.assert_eq({ rebuild.ok, rebuild.items }, { false, 0 })
		end)
	end)
end)

helpers.describe("menu controller rebuild publication", function()
	helpers.it("keeps the published tree and its debt when the native menu refuses the new one", function()
		primed(function(w)
			local published = w.tree
			w.tree = { { label = "refused" } }
			w.on["Tray.setMenu"] = "odd"
			helpers.assert_eq(w.menu.timed_rebuild().ok, false)
			helpers.assert_eq(w.lines("error"),
				{ "Menu tree native push failed (250.0 ms); cache remains dirty." })
			helpers.assert_eq(w.count("PhaseStats.add"), 0)
			helpers.assert_nil(w.menu.published_tree(), "the stale tree is built again, and refused again")
			w.on["Tray.setMenu"] = nil
			local accepted = w.menu.published_tree()
			helpers.assert_true(accepted == w.tree and accepted ~= published)
		end)
	end)

	helpers.it("asks the login item state at each build, and redraws once it answers", function()
		primed(function(w)
			w.menu.timed_rebuild()
			local call = w.last("start_at_login")
			helpers.assert_eq(call[1], "status")
			w.clear()
			call[2]()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)

	helpers.it("rebuilds from a row through the same path", function()
		World.run(function(w)
			w.start()
			local ctx = w.context()
			w.clear()
			helpers.assert_eq(ctx.rebuild_menu_cache(), true)
			helpers.assert_eq(w.count("Builder.generate"), 1)
			-- A raised table is an error, never the tree.
			w.on["Builder.generate"] = function() error({ {} }) end
			helpers.assert_eq(ctx.rebuild_menu_cache(), false)
			helpers.assert_eq(#w.lines("error"), 1)
		end)
	end)

	helpers.it("publishes a callback until the header pill was measured", function()
		primed(function(w)
			w.on["Badge.wants_open"] = true
			helpers.assert_eq(w.menu.timed_rebuild().ok, true)
			local callback = w.last("Tray.setMenu")[1]
			helpers.assert_type(callback, "function")
			w.clear()
			helpers.assert_true(callback() == w.tree)
			helpers.assert_eq(w.count("Badge.opened"), 1)
			helpers.assert_eq(w.lines("error"), {})
			w.on["Badge.opened"] = function() error("no window", 0) end
			helpers.assert_true(callback() == w.tree)
			helpers.assert_eq(w.lines("error"),
				{ "The header pill measurement could not be armed: no window." })
			w.on["Tray.setMenu"] = "odd"
			helpers.assert_eq(w.menu.timed_rebuild().ok, false)
		end)
	end)
end)

helpers.describe("menu controller published tree", function()
	helpers.it("answers the published tree, rebuilt over the live pause only when stale", function()
		World.run(function(w)
			w.start()
			w.on["is_paused"] = true
			w.clear()
			helpers.assert_true(w.menu.published_tree() == w.tree)
			helpers.assert_eq(w.last("Builder.generate")[1].paused, true)
			helpers.assert_true(w.menu.published_tree() == w.tree)
			helpers.assert_eq(w.count("Builder.generate"), 1)
			w.on["is_paused"] = nil
			w.last("Builder.generate")[1].updateMenu()
			w.menu.published_tree()
			helpers.assert_eq(w.last("Builder.generate")[1].paused, false)
			w.last("Builder.generate")[1].updateMenu()
			w.on["Builder.generate"] = "text"
			helpers.assert_nil(w.menu.published_tree())
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Refresh =======
-- ==========================
-- ==========================

helpers.describe("menu controller coalesced refresh", function()
	helpers.it("turns a burst of changes into one refresh 50 ms later, naming who asked", function()
		World.run(function(w)
			w.prime()
			local ctx = w.last("Builder.generate")[1]
			w.clear()
			ctx.updateMenu()
			ctx.updateMenu()
			helpers.assert_eq(w.count("hs.timer.doAfter"), 1)
			helpers.assert_eq(w.last("hs.timer.doAfter")[1], 0.05)
			helpers.assert_eq(#w.find("PhaseStats.count"), 2)
			helpers.assert_eq(w.last("PhaseStats.count")[1], "menu.refresh_requested")
			helpers.assert_eq(w.count("Builder.generate"), 0)
			w.on["is_paused"] = true
			w.refresh()
			helpers.assert_eq(w.count("Builder.generate"), 1)
			helpers.assert_eq(ctx.paused, true)
			helpers.assert_eq(w.count("branch.settle"), 1)
			helpers.assert_eq(w.count("branch.request"), 0, "a whole refresh reuses no branch")
			helpers.assert_true(w.lines("debug")[1]:match(
				"^Menu refresh requested by controller/test_menu_init_mut_rebuild%.lua:%d+%.$") ~= nil, w.lines("debug")[1])
			w.on["is_paused"] = nil
			ctx.updateMenu()
			helpers.assert_eq(w.count("hs.timer.doAfter"), 2, "the next change asks for a new refresh")
			w.refresh()
			helpers.assert_eq(ctx.paused, false)
		end)
	end)

	helpers.it("names a caller without a folder, and one the stack does not hold", function()
		World.run(function(w)
			w.prime()
			local ctx = w.last("Builder.generate")[1]
			w.clear()
			assert(load("local update = ...\nupdate()\nreturn 1", "=plain"))(ctx.updateMenu)
			w.refresh()
			helpers.assert_eq(w.lines("debug")[1], "Menu refresh requested by plain:2.")
			w.clear()
		end)
		World.run(function(w)
			w.prime()
			local on_rollback = w.last("Transaction.bind")[2].on_rollback
			w.clear()
			coroutine.wrap(on_rollback)()
			w.refresh()
			helpers.assert_eq(w.lines("debug")[1], "Menu refresh requested by ?.")
			-- The first refresh settled the boot's own request: none is left.
			coroutine.wrap(on_rollback)()
			w.refresh()
			helpers.assert_eq(w.count("branch.request"), 0, "a refresh no redraw asked for has no branch")
		end)
	end)

	helpers.it("redraws the icon with the menu", function()
		World.run(function(w)
			w.prime()
			local ctx = w.last("Builder.generate")[1]
			w.on["is_paused"] = true
			w.clear()
			ctx.updateMenu()
			helpers.assert_eq(w.count("menubar.setIcon"), 1)
			w.on["is_paused"] = nil
			w.on["menubar.setTooltip"] = nil
			w.mods["core.fs.engine.paths"].shared = nil
			ctx.updateMenu()
			helpers.assert_eq(w.count("set_extras"), 2, "an icon that raises stops no redraw")
		end)
	end)
end)

helpers.describe("menu controller refresh failures", function()
	helpers.it("ends the branch request and stays usable when a rebuild raises", function()
		World.run(function(w)
			w.prime()
			local ctx = w.last("Builder.generate")[1]
			ctx.updateMenu()
			local fire = w.last("hs.timer.doAfter")[2]
			w.on["gate.wrap"] = function() error("no gate", 0) end
			w.clear()
			fire()
			helpers.assert_eq(w.count("branch.settle"), 1)
			w.on["gate.wrap"] = nil
			ctx.updateMenu()
			helpers.assert_eq(w.count("hs.timer.doAfter"), 1)
		end)
	end)

	helpers.it("redraws without a script control engine that takes the actions", function()
		World.run(function(w)
			w.break_module("shortcuts.engine")
			w.prime()
			local ctx = w.last("Builder.generate")[1]
			w.clear()
			ctx.updateMenu()
			helpers.assert_eq(w.count("hs.timer.doAfter"), 1)
		end)
		World.run(function(w)
			w.prime()
			local ctx = w.last("Builder.generate")[1]
			w.on["set_extras"] = function() error("refused", 0) end
			w.clear()
			ctx.updateMenu()
			helpers.assert_eq(w.count("hs.timer.doAfter"), 1)
		end)
	end)
end)
