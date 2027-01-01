--- tests/unit/menu/ui/controller/test_menu_init_mut_session.lua

--- ==============================================================================
--- MODULE: Menu Controller Session Owner Tests
--- DESCRIPTION:
--- The update, AI, editor and pause owners the boot starts of the menu
--- controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- ==========================
-- ==========================
-- ======= 1/ Updates =======
-- ==========================
-- ==========================

helpers.describe("menu controller update owners", function()
	helpers.it("starts the channel over the live state and follows its changes", function()
		World.run(function(w)
			w.start()
			local deps = w.options("Channel.new")
			helpers.assert_true(deps.state == w.state)
			local first, second = w.find("channel.subscribe")[1], w.find("channel.subscribe")[2]
			helpers.assert_eq(first[1], "menu")
			helpers.assert_eq(second[1], "automatic_checks")
			helpers.assert_true(second[2] == w.checks.on_channel_changed)
			w.clear()
			first[2]()
			helpers.assert_eq(w.count("set_extras"), 1)
			helpers.assert_eq(deps.save(), true)
			helpers.assert_eq(w.last("exclusive")[1], "Preference save")
		end)
	end)

	helpers.it("ignores a channel change that comes before the menu exists", function()
		World.run(function(w)
			w.on["channel.subscribe"] = function(name, changed) if name == "menu" then changed() end end
			helpers.assert_true(w.start() == w.menubar)
		end)
	end)

	helpers.it("runs without checks when the channel cannot start", function()
		World.run(function(w)
			w.on["Channel.new"] = function() error("no channel", 0) end
			w.start()
			helpers.assert_eq(w.lines("error"), { "The update channel owner could not start: no channel." })
			helpers.assert_eq(w.count("start_session"), 0)
			helpers.assert_nil(w.context().channel_owner)
			helpers.assert_nil(w.menu._update_checks)
		end)
	end)

	helpers.it("starts the automatic checks with their ports", function()
		World.run(function(w)
			w.start()
			local deps = w.options("start_session")
			helpers.assert_true(deps.state == w.state)
			helpers.assert_true(deps.channel == w.channel.get)
			helpers.assert_eq(deps.save(), true)
			helpers.assert_true(w.menu._update_checks == w.checks)
			local ctx = w.context()
			helpers.assert_true(ctx.update_checks == w.checks and ctx.channel_owner == w.channel)

			w.on["is_paused"] = "paused"
			helpers.assert_eq(deps.is_paused(), "paused")
			w.mods["shortcuts.engine"].is_paused = nil
			helpers.assert_nil(deps.is_paused())
			w.engines().shortcuts_mod = nil
			helpers.assert_nil(deps.is_paused())
		end)
	end)
end)

helpers.describe("menu controller automatic checks", function()
	helpers.it("announces an available release and redraws after a check", function()
		World.run(function(w)
			w.on["start_session"] = function(deps)
				-- A check can answer before the boot has finished.
				deps.on_available({ tag = "early" })
				deps.on_checked()
				return w.checks
			end
			w.start()
			helpers.assert_eq(w.lines("error"), {})
			local deps = w.options("start_session")
			w.clear()
			local release = { tag = "v2" }
			helpers.assert_eq(deps.on_available(release), "announced")
			helpers.assert_true(w.last("announce")[1] == release)
			helpers.assert_eq(w.count("set_extras"), 1)
			deps.on_checked()
			helpers.assert_eq(w.count("set_extras"), 2)
		end)
	end)

	helpers.it("has no automatic check in a source run", function()
		World.run(function(w)
			w.on["is_local_source"] = true
			w.start()
			helpers.assert_eq(w.count("start_session"), 0)
			helpers.assert_nil(w.menu._update_checks)
			helpers.assert_nil(w.context().update_checks)
			helpers.assert_eq(w.count("channel.subscribe"), 1)
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	helpers.it("reports checks that could not start", function()
		World.run(function(w)
			w.on["start_session"] = function() error("no timer", 0) end
			w.start()
			helpers.assert_eq(w.lines("error"), { "The automatic update checks could not start: no timer." })
			helpers.assert_nil(w.menu._update_checks)
			helpers.assert_eq(w.count("channel.subscribe"), 1)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ AI and Editor =======
-- ================================
-- ================================

helpers.describe("menu controller AI menu", function()
	helpers.it("is created over the live owners, then checked", function()
		World.run(function(w)
			w.start()
			local deps = w.options("llm.create")
			helpers.assert_true(deps.state == w.state)
			helpers.assert_true(deps.active_tasks == w.menu._active_tasks)
			helpers.assert_true(deps.keymap == w.keymap)
			helpers.assert_true(deps.script_control == w.mods["shortcuts.engine"])
			helpers.assert_type(deps.demotions.persisted_view, "function")
			helpers.assert_eq(w.count("llm.check_startup"), 1)
			helpers.assert_true(w.logged("info", "LLM handler created successfully."))
			helpers.assert_true(w.context().llm_handler == w.llm_handler)
			w.clear()
			helpers.assert_eq(deps.update_menu(), true)
			helpers.assert_eq(w.count("set_extras"), 1)
			helpers.assert_eq(deps.save_prefs(), true)
		end)
	end)

	helpers.it("may ask for a redraw and a scope before the menu exists", function()
		World.run(function(w)
			local early = {}
			w.on["llm.create"] = function(deps)
				early = { deps.update_menu(), deps.apply_preference_scope("llm", "clear") }
				return w.llm_handler
			end
			w.start()
			helpers.assert_eq(early, { true, false })
		end)
	end)

	helpers.it("applies a scope through the menu, and answers only its exact commit", function()
		World.run(function(w)
			w.start()
			local apply = w.options("llm.create").apply_preference_scope
			helpers.assert_eq(apply("llm", "clear"), true)
			helpers.assert_eq(w.last("llm_scope.apply")[1], "clear")
			w.on["llm_scope.apply"] = "odd"
			helpers.assert_eq(apply("llm", "recommended"), false)
		end)
	end)

	helpers.it("boots without an AI menu it cannot create", function()
		World.run(function(w)
			w.on["llm.create"] = function() error("no model", 0) end
			w.start()
			helpers.assert_eq(w.lines("error"), { "create() failed for ai.ui.menu: no model." })
			helpers.assert_eq(w.lines("info"), { "Menubar created successfully." })
			helpers.assert_nil(w.context().llm_handler)
		end)
		World.run(function(w)
			w.mods["ai.ui.menu"] = {}
			helpers.assert_true(w.start() == w.menubar)
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	helpers.it("survives a startup check that is absent or raises", function()
		for _, arrange in ipairs({
			function(w) w.on["llm.check_startup"] = function() error("no server", 0) end end,
			function(w) w.llm_handler.check_startup = nil end,
			function(w) w.llm_handler = 5 end,
		}) do
			World.run(function(w)
				arrange(w)
				helpers.assert_true(w.start() == w.menubar)
			end)
		end
	end)
end)

helpers.describe("menu controller hotstring editor", function()
	helpers.it("redraws the menu from the editor once it exists", function()
		World.run(function(w)
			local early
			w.on["editor.set_update_menu"] = function(update) early = pcall(update) end
			w.start()
			helpers.assert_eq(early, true)
			local update = w.last("editor.set_update_menu")[1]
			w.clear()
			update()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)

	helpers.it("boots over an editor that takes no redraw", function()
		World.run(function(w)
			w.on["editor.set_update_menu"] = function() error("refused", 0) end
			helpers.assert_true(w.start() == w.menubar)
		end)
		World.run(function(w)
			w.mods["hotstrings.ui.hotstring_editor"].set_update_menu = nil
			helpers.assert_true(w.start() == w.menubar)
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 3/ Pause =======
-- ========================
-- ========================

helpers.describe("menu controller startup layout", function()
	helpers.it("applies the layout of the live pause state after four seconds", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.count("schedule_pause_layout_switch"), 0)
			for _, case in ipairs({ { false, false }, { true, true }, { "odd", false } }) do
				w.on["is_paused"] = case[1]
				w.timer(4)()
				local call = w.last("schedule_pause_layout_switch")
				helpers.assert_eq(call[1], case[2])
				helpers.assert_true(call[2] == w.state)
			end
			w.mods["shortcuts.engine"].is_paused = nil
			w.timer(4)()
			helpers.assert_eq(w.count("schedule_pause_layout_switch"), 4)
			helpers.assert_eq(w.last("schedule_pause_layout_switch")[1], false)
			w.engines().shortcuts_mod = nil
			w.timer(4)()
			helpers.assert_eq(w.count("schedule_pause_layout_switch"), 5)
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	helpers.it("switches nothing when the pause state is unreadable", function()
		World.run(function(w)
			w.start()
			w.on["is_paused"] = function() error("no engine", 0) end
			w.timer(4)()
			helpers.assert_eq(w.count("schedule_pause_layout_switch"), 0)
			helpers.assert_eq(w.lines("error"), { "Startup layout callback could not read live pause state: no engine." })
		end)
	end)

	helpers.it("reports a switch that raises, and timers that did not commit", function()
		World.run(function(w)
			w.start()
			w.on["schedule_pause_layout_switch"] = function() error("no layout", 0) end
			w.timer(4)()
			helpers.assert_eq(w.lines("error"), { "Startup layout callback raised: no layout." })
		end)
		World.run(function(w)
			w.on["after"] = function() return {}, "odd" end
			w.start()
			helpers.assert_eq(w.lines("error"),
				{ "Startup layout switch timer did not commit.", "Menu cache-prime timer did not commit." })
		end)
	end)

	helpers.it("does nothing without a layout menu that switches", function()
		for _, arrange in ipairs({
			function(w) w.mods["layouts.ui.menu.keyboard_layout"].schedule_pause_layout_switch = nil end,
			function(w) w.break_module("layouts.ui.menu.keyboard_layout") end,
		}) do
			World.run(function(w)
				arrange(w)
				w.start()
				local fire, listener = w.timer(4), w.last("set_on_pause_change")[1]
				w.clear()
				fire()
				helpers.assert_eq(w.lines("error"), {})
				listener(true)
				helpers.assert_eq(w.count("set_extras"), 1, "the pause still redraws the menu")
			end)
		end
	end)
end)

helpers.describe("menu controller quit layout", function()
	helpers.it("applies the quit layout through the layout menu, or says it cannot", function()
		World.run(function(w)
			w.start()
			local done = function() end
			helpers.assert_eq(w.menu.apply_quit_layout(done), "switching")
			local call = w.last("apply_quit_layout")
			helpers.assert_true(call[1] == w.state and call[2] == done)
			w.mods["layouts.ui.menu.keyboard_layout"].apply_quit_layout = nil
			helpers.assert_eq(w.menu.apply_quit_layout(done), "none")
			helpers.assert_eq(w.lines("error"),
				{ "Quit layout unavailable: the keyboard-layout menu module is not loaded." })
		end)
		World.run(function(w)
			w.break_module("layouts.ui.menu.keyboard_layout")
			w.start()
			helpers.assert_eq(w.menu.apply_quit_layout(), "none")
		end)
	end)
end)

helpers.describe("menu controller pause listener", function()
	helpers.it("follows a pause and a resume in its owners, the layout and the menu", function()
		World.run(function(w)
			w.start()
			local changed = w.last("set_on_pause_change")[1]
			for _, case in ipairs({ { true, true }, { false, false }, { "odd", false } }) do
				w.clear()
				changed(case[1])
				helpers.assert_eq(w.last("timed_pause.changed")[1], case[2])
				helpers.assert_eq(w.last("game_chat.set_paused")[1], case[2])
				local switch = w.last("schedule_pause_layout_switch")
				helpers.assert_eq(switch[1], case[1])
				helpers.assert_true(switch[2] == w.state)
				helpers.assert_eq(w.count("set_extras"), 1, "one redraw")
				helpers.assert_eq(w.lines("error"), {})
			end
		end)
	end)

	helpers.it("reports each owner that raises and still redraws", function()
		World.run(function(w)
			w.start()
			local changed = w.last("set_on_pause_change")[1]
			w.on["timed_pause.changed"] = function() error("no clock", 0) end
			w.on["game_chat.set_paused"] = function() error("no game", 0) end
			w.on["schedule_pause_layout_switch"] = function() error("no layout", 0) end
			w.clear()
			changed(true)
			helpers.assert_eq(w.lines("error"), {
				"The timed pause did not follow the pause: no clock.",
				"Game chat mode did not follow the pause: no game.",
			})
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)
end)

helpers.describe("menu controller daily exchange rates", function()
	helpers.it("starts them with the keymap and the driver's modules", function()
		World.run(function(w)
			w.start()
			local call = w.last("rates.start")
			helpers.assert_true(call[1] == w.engines().keymap, "the keymap holds the setting")
			helpers.assert_true(call[2].shortcuts_mod == w.engines().shortcuts_mod, "the shortcuts tell the pause")
			helpers.assert_true(w.menu._daily_rates == w.rates)
		end)
	end)
end)
