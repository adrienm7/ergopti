--- tests/unit/menu/ui/controller/test_menu_init_mut_boot.lua

--- ==============================================================================
--- MODULE: Menu Controller Boot Tests
--- DESCRIPTION:
--- The menubar item, the paths editor and the click gate ports of the menu
--- controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- ===============================
-- ===============================
-- ======= 1/ Menubar Item =======
-- ===============================
-- ===============================

helpers.describe("menu controller menubar item", function()
	helpers.it("adopts the item it created and returns it with the watcher", function()
		World.run(function(w)
			local menubar, watcher = w.start()
			helpers.assert_true(menubar == w.menubar)
			helpers.assert_true(watcher == w.config_watcher)
			helpers.assert_true(w.last("Tray.adopt")[1] == w.menubar)
			helpers.assert_true(w.menu._menu == w.menubar)
			helpers.assert_eq(w.lines("info"), { "Menubar created successfully.", "LLM handler created successfully." })
			helpers.assert_eq(w.lines("error"), {})
			helpers.assert_eq(w.lines("warn"), {})
		end)
	end)

	for name, answer in pairs({ ["raises"] = function() error("no bar", 0) end, ["answers nothing"] = false }) do
		helpers.it("gives up when hs.menubar.new " .. name, function()
			World.run(function(w)
				w.on["hs.menubar.new"] = answer
				local results = table.pack(w.start())
				helpers.assert_eq(results.n, 2)
				helpers.assert_nil(results[1])
				helpers.assert_nil(results[2])
				helpers.assert_eq(w.lines("error"), { "Failed to create hs.menubar object." })
				helpers.assert_eq(w.count("Tray.adopt"), 0)
			end)
		end)
	end

	helpers.it("starts the badge measure with its ports, whose settlement redraws the menu", function()
		World.run(function(w)
			w.start()
			local deps = w.options("Badge.start")
			helpers.assert_true(deps.storage == w.mods["core.fs.adapters.storage"])
			helpers.assert_true(deps.window == w.mods["tray.adapters.menu_window"])
			helpers.assert_true(deps.menubar == w.menubar)
			helpers.assert_true(deps.schedule == w.mods["core.events.timer_scheduler"])
			w.clear()
			deps.on_settled()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)

	helpers.it("ignores a badge settlement that comes before the menu exists", function()
		World.run(function(w)
			w.on["Badge.start"] = function(deps) deps.on_settled() end
			helpers.assert_true(w.start() == w.menubar)
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	helpers.it("defaults its base directory to the Hammerspoon one", function()
		for _, base_dir in ipairs({ false, 5 }) do
			World.run(function(w)
				w.args.base_dir = base_dir or nil
				w.start()
				helpers.assert_eq(w.last("start_config_watcher")[1], "/hs/")
			end)
		end
	end)

	helpers.it("draws its icon before the preferences are read", function()
		World.run(function(w)
			local drawn
			w.on["Preferences.load"] = function()
				drawn = w.count("menubar.setIcon")
				return w.saved, w.load_status
			end
			w.start()
			helpers.assert_eq(drawn, 1)
		end)
	end)
end)

helpers.describe("menu controller first actions", function()
	helpers.it("hands the actions over before the menu is published, and again with it", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.order("set_extras", "Tray.setMenu"),
				{ "set_extras", "set_extras", "Tray.setMenu", "set_extras" })
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Menu Paths =======
-- =============================
-- =============================

helpers.describe("menu controller paths editor", function()
	helpers.it("leaves initialized paths alone", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.count("MenuPaths.init"), 0)
		end)
	end)

	helpers.it("initializes the paths with a reload deferred after a saved path", function()
		World.run(function(w)
			w.on["MenuPaths.is_initialized"] = false
			w.start()
			local call = w.last("MenuPaths.init")
			helpers.assert_eq(call[1], "/base/")
			w.clear()
			helpers.assert_eq(call[2](), true)
			local deferred = w.last("defer")
			helpers.assert_eq(deferred[1], "sec ui.config_editor_reload_delay_ms")
			helpers.assert_eq(deferred[3], "menu.reload_after_paths")
			helpers.assert_eq(w.count("hs.reload"), 0)
			deferred[2]()
			helpers.assert_eq(w.count("hs.reload"), 1)
			w.on["hs.reload"] = function() error("reload refused", 0) end
			deferred[2]()
			helpers.assert_eq(w.count("hs.reload"), 2)
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 3/ Click Gate =======
-- =============================
-- =============================

helpers.describe("menu controller click gate ports", function()
	helpers.it("publishes the gate and takes over the inherited clicks", function()
		World.run(function(w)
			w.start()
			helpers.assert_true(w.menu._click_gate == w.gate)
			helpers.assert_eq(w.count("gate.inherit"), 1)
			local deps = w.options("ClickGate.new")
			helpers.assert_true(deps.store == w.mods["core.fs.adapters.storage"])
			helpers.assert_true(deps.now == os.time)
		end)
	end)

	helpers.it("reads a pending termination from an initialized coordinator only", function()
		World.run(function(w)
			w.start()
			local pending = w.options("ClickGate.new").terminal_pending
			helpers.assert_eq(pending(), false)
			w.on["Termination.is_pending"] = "yes"
			helpers.assert_eq(pending(), false)
			w.on["Termination.is_pending"] = true
			helpers.assert_eq(pending(), true)
			w.on["Termination.is_initialized"] = false
			helpers.assert_eq(pending(), false)
			w.mods["core.lifecycle.engine.shutdown.termination_coordinator"].is_initialized = nil
			helpers.assert_eq(pending(), true)
		end)
	end)

	helpers.it("reads the reload guard", function()
		World.run(function(w)
			w.start()
			local reloading = w.options("ClickGate.new").is_reloading
			helpers.assert_eq(reloading(), false)
			w.on["is_reloading"] = true
			helpers.assert_eq(reloading(), true)
			w.on["is_reloading"] = 1
			helpers.assert_eq(reloading(), false)
		end)
	end)

	helpers.it("is stale until the tree is built, and hands that tree over", function()
		World.run(function(w)
			w.start()
			local deps = w.options("ClickGate.new")
			helpers.assert_eq(deps.stale(), true)
			helpers.assert_nil(deps.current_items())
			w.context()
			helpers.assert_eq(deps.stale(), false)
			helpers.assert_true(deps.current_items() == w.tree)
			w.tree = { { label = "newer" } }
			helpers.assert_true(deps.refresh() == w.tree)
			helpers.assert_true(deps.current_items() == w.tree)
		end)
	end)

	helpers.it("is stale for a click inherited before anything was built", function()
		World.run(function(w)
			local stale
			w.on["gate.inherit"] = function() stale = w.options("ClickGate.new").stale() end
			w.start()
			helpers.assert_eq(stale, true)
		end)
	end)
end)

helpers.describe("menu controller click gate effects", function()
	helpers.it("schedules through the owned timers and answers whether they committed", function()
		World.run(function(w)
			w.start()
			local schedule = w.options("ClickGate.new").schedule
			w.clear()
			local callback = function() end
			helpers.assert_eq(schedule(0.5, callback), true)
			helpers.assert_eq(w.last("after")[1], 0.5)
			helpers.assert_true(w.last("after")[2] == callback)
			w.on["after"] = function() return {}, false end
			helpers.assert_eq(schedule(0.5, callback), false)
		end)
	end)

	helpers.it("tells the user about a lost click", function()
		World.run(function(w)
			w.start()
			w.on["notify"] = "shown"
			helpers.assert_eq(w.options("ClickGate.new").notify_lost(), "shown")
			local call = w.last("notify")
			helpers.assert_eq({ call[1], call[2], call[3] },
				{ "t:menu.reload_replay.lost_title", "t:menu.reload_replay.lost", "warning" })
		end)
	end)

	helpers.it("scopes the refresh a click asks for to the branch of its top-level row", function()
		World.run(function(w)
			w.prime()
			local around = w.options("ClickGate.new").around_click
			local update = w.options("llm.create").update_menu
			-- The boot's own redraw request is a whole one; settle it first.
			update()
			w.refresh()
			w.clear()
			local results = table.pack(around({ "Gestures", "Tap" }, function() update(); return "a", nil, "c", nil end))
			helpers.assert_eq({ results.n, results[1], results[3] }, { 4, "a", "c" })
			helpers.assert_eq(w.last("branch.branch_of")[1], "Gestures")
			w.refresh()
			helpers.assert_eq(w.last("branch.request")[1], "gestures")

			-- The scope of the click has ended: the next refresh is a whole one.
			w.clear()
			update()
			w.refresh()
			helpers.assert_eq(w.count("branch.request"), 0)
		end)
	end)

	helpers.it("ends the click's scope when its action raises, and raises the same error", function()
		World.run(function(w)
			w.prime()
			local around = w.options("ClickGate.new").around_click
			local update = w.options("llm.create").update_menu
			helpers.assert_eq(helpers.assert_throws(function()
				around({ "Gestures" }, function() error("row failed", 0) end)
			end), "row failed")
			w.clear()
			update()
			w.refresh()
			helpers.assert_eq(w.count("branch.request"), 0)
		end)
	end)
end)
