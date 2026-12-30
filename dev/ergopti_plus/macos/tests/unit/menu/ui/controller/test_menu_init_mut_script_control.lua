--- tests/unit/menu/ui/controller/test_menu_init_mut_script_control.lua

--- ==============================================================================
--- MODULE: Menu Controller Script Control Tests
--- DESCRIPTION:
--- The chords, the wrap pairs, the extras and the dashboards of the menu
--- controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- =================================
-- =================================
-- ======= 1/ Script Control =======
-- =================================
-- =================================

--- Returns the first extras the boot installs, before the menu's actions.
local function extras(w)
	w.start()
	local first = w.find("set_extras")[1][1]
	w.clear()
	return first
end

helpers.describe("menu controller script control", function()
	helpers.it("replays the saved chords, their switch and the ChatGPT address", function()
		World.run(function(w)
			w.state.script_control_shortcuts = { escape = "script_quit" }
			w.state.script_control_enabled = true
			w.state.chatgpt_url = "https://chat.example"
			w.start()
			local slot = w.last("set_shortcut_action")
			helpers.assert_eq({ slot[1], slot[2] }, { "escape", "script_quit" })
			helpers.assert_eq(w.last("set_script_chords_enabled")[1], true)
			helpers.assert_eq(w.last("set_chatgpt_url")[1], "https://chat.example")
		end)
		World.run(function(w)
			w.state.script_control_enabled = "odd"
			w.start()
			helpers.assert_eq(w.last("set_script_chords_enabled")[1], false)
		end)
	end)

	helpers.it("boots over an engine that refuses or lacks each port", function()
		local ports = { "set_on_pause_change", "set_shortcut_action", "set_script_chords_enabled", "set_extras",
			"set_wrap_pairs_getter", "set_chatgpt_url" }
		World.run(function(w)
			w.state.script_control_shortcuts = { escape = "script_quit" }
			for _, name in ipairs(ports) do w.on[name] = function() error("refused", 0) end end
			helpers.assert_true(w.start() == w.menubar)
			helpers.assert_eq(w.lines("error"), {})
		end)
		World.run(function(w)
			for _, name in ipairs(ports) do w.mods["shortcuts.engine"][name] = nil end
			helpers.assert_true(w.start() == w.menubar)
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	helpers.it("reads the wrap pairs from the live state at each keystroke", function()
		World.run(function(w)
			w.start()
			local getter = w.last("set_wrap_pairs_getter")[1]
			helpers.assert_eq(getter("("), "pairs")
			helpers.assert_true(w.last("WrapMutation.view")[1] == w.state)
			local call = w.last("active_wrap_pairs_for")
			helpers.assert_eq({ call[1], call[2], call[3] }, { "(", {}, {} })
			w.state.wrap_symbol_states = { ["("] = false }
			w.state.custom_wrap_symbols = { "|" }
			getter("[")
			call = w.last("active_wrap_pairs_for")
			helpers.assert_eq(call[1], "[")
			helpers.assert_true(call[2] == w.state.wrap_symbol_states and call[3] == w.state.custom_wrap_symbols)
		end)
	end)

	helpers.it("installs no wrap getter without the text actions", function()
		World.run(function(w)
			w.break_module("shortcuts.engine.actions.text", { active_wrap_pairs_for = function() end })
			w.start()
			helpers.assert_eq(w.count("set_wrap_pairs_getter"), 0)
		end)
		World.run(function(w)
			w.mods["shortcuts.engine.actions.text"] = {}
			w.start()
			helpers.assert_eq(w.count("set_wrap_pairs_getter"), 0)
		end)
	end)
end)

helpers.describe("menu controller script control extras", function()
	helpers.it("opens the source and the settings later, silencing the watcher for eight seconds", function()
		for _, case in ipairs({ { "open_init", "menu.open_init", "/base/init.lua" },
			{ "open_config", "menu.open_config", "/cfg/ConfigTomlPath" } }) do
			World.run(function(w)
				w.start()
				local suppressed_until = w.last("start_config_watcher")[3]
				local open = w.find("set_extras")[1][1][case[1]]
				w.clear()
				helpers.assert_eq(suppressed_until(), 105)
				helpers.assert_eq(open(), true)
				local deferred = w.last("defer")
				helpers.assert_eq({ deferred[1], deferred[3] }, { 0, case[2] })
				helpers.assert_eq(w.count("open"), 0)
				w.on["awake_time"] = 200
				deferred[2]()
				helpers.assert_eq(suppressed_until(), 208)
				helpers.assert_eq(w.last("open")[1], case[3])
			end)
		end
	end)

	helpers.it("opens the personal hotstrings later, without silencing the watcher", function()
		World.run(function(w)
			local open = extras(w).open_personal_toml
			helpers.assert_eq(open(), true)
			local deferred = w.last("defer")
			helpers.assert_eq({ deferred[1], deferred[3] }, { 0, "menu.open_personal_toml" })
			deferred[2]()
			helpers.assert_eq(w.last("open")[1], "/cfg/PersonalTomlPath")
			helpers.assert_eq(w.count("awake_time"), 0)
		end)
	end)

	helpers.it("closes the hotstring editor only when it is open and in front", function()
		World.run(function(w)
			local add = extras(w).add_hotstring
			add()
			helpers.assert_eq(w.order("editor.close", "editor.open"), { "editor.close" })
			w.clear()
			w.on["editor.is_editor_focused"] = false
			add()
			helpers.assert_eq(w.order("editor.close", "editor.open"), { "editor.open" })
			helpers.assert_eq(w.last("editor.open")[1], "shortcut")
			w.clear()
			w.on["editor.is_editor_focused"] = nil
			w.on["editor.is_open"] = false
			add()
			helpers.assert_eq(w.order("editor.close", "editor.open"), { "editor.open" })
		end)
	end)

	helpers.it("survives an editor that lacks or refuses each port", function()
		World.run(function(w)
			local add = extras(w).add_hotstring
			local editor = w.mods["hotstrings.ui.hotstring_editor"]
			w.on["editor.close"] = function() error("refused", 0) end
			w.on["editor.open"] = function() error("refused", 0) end
			add()
			editor.close = nil
			add()
			helpers.assert_eq(w.count("editor.open"), 0, "an editor in front is never opened again")
			editor.is_editor_focused = nil
			add()
			editor.is_editor_focused = function() return true end
			editor.is_open = nil
			add()
			helpers.assert_eq(w.count("editor.open"), 2)
			editor.open = nil
			add()
			helpers.assert_eq(w.count("editor.open"), 2)
		end)
	end)
end)

helpers.describe("menu controller logs extra", function()
	helpers.it("opens the logs folder through the asynchronous opener", function()
		World.run(function(w)
			local open = extras(w).open_logs
			w.on["open_logs_folder"] = function(opener)
				local answers = table.pack(opener("/logs"))
				return answers.n, answers[1]
			end
			w.on["open"] = function() return "opened", "handle" end
			local count, answer = open()
			helpers.assert_eq({ count, answer }, { 1, "opened" })
			helpers.assert_eq(w.last("open")[1], "/logs")
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Dashboards =======
-- =============================
-- =============================

local DASHBOARDS = {
	{ "show_metrics", "metrics.ui.metrics_typing", "show_metrics", "Typing dashboard" },
	{ "show_apps_time", "metrics.ui.metrics_apps", "apps_time.show", "Apps dashboard" },
}

helpers.describe("menu controller dashboards", function()
	for _, case in ipairs(DASHBOARDS) do
		local extra, module_name, shown, label = case[1], case[2], case[3], case[4]
		--- Runs one press of the extra over a dashboard window double.
		local function pressing(body)
			World.run(function(w)
				w.start()
				local press = w.find("set_extras")[1][1][extra]
				local dashboard = w.mods[module_name]
				dashboard._wv = { name = "window" }
				dashboard.close = w.port("dashboard.close", true)
				w.clear()
				body(w, press, dashboard)
			end)
		end

		helpers.it("closes a focused " .. label .. " and opens nothing", function()
			pressing(function(w, press, dashboard)
				helpers.assert_eq(press(), true)
				helpers.assert_true(w.last("is_window_focused")[1] == dashboard._wv)
				helpers.assert_eq(w.count("dashboard.close"), 1)
				helpers.assert_eq(w.count(shown), 0)
				helpers.assert_eq(w.lines("error"), {})
			end)
		end)

		helpers.it("keeps a " .. label .. " whose close is refused, raises or is absent", function()
			pressing(function(w, press, dashboard)
				w.on["dashboard.close"] = function() error(true) end
				helpers.assert_eq(press(), false, "a raised true is no acknowledgement")
				w.logs = {}
				w.on["dashboard.close"] = "odd"
				helpers.assert_eq(press(), false)
				w.on["dashboard.close"] = function() error("stuck", 0) end
				helpers.assert_eq(press(), false)
				dashboard.close = nil
				helpers.assert_eq(press(), false)
				local errors = w.lines("error")
				helpers.assert_eq(#errors, 3)
				helpers.assert_eq(errors[1], label .. " close did not commit; module-owned state retained: odd.")
				local prefix = label .. " close did not commit; module-owned state retained: stuck\nstack traceback:"
				helpers.assert_eq(errors[2]:sub(1, #prefix), prefix)
				helpers.assert_eq(errors[3], label .. " close transaction is unavailable; exact owner retained.")
				helpers.assert_eq(w.count(shown), 0)
			end)
		end)

		helpers.it("shows a " .. label .. " that is covered, closed or not loaded", function()
			pressing(function(w, press, dashboard)
				w.on["is_window_focused"] = false
				helpers.assert_nil(press())
				helpers.assert_eq(w.count(shown), 1)
				dashboard._wv = nil
				press()
				helpers.assert_eq(w.count(shown), 2)
				helpers.assert_eq(w.count("dashboard.close"), 0)
				if extra == "show_apps_time" then helpers.assert_eq(w.last(shown)[1], "/base/logs") end
				w.on[shown] = function() error("no page", 0) end
				press()
				helpers.assert_eq(w.count(shown), 3)
				-- A load error that looks like the page is still an error.
				w.break_module(module_name, { show = w.port("error.show") })
				press()
				helpers.assert_eq(w.count("error.show"), 0)
				helpers.assert_eq(w.lines("error"), {})
			end)
		end)
	end
end)

helpers.describe("menu controller empty dashboards", function()
	helpers.it("ignores a dashboard that has nothing to show", function()
		World.run(function(w)
			w.start()
			local extras, core = w.find("set_extras")[1][1], w.engines()
			w.mods["metrics.engine"].show_metrics = nil
			w.mods["metrics.ui.metrics_apps"].show = nil
			w.clear()
			extras.show_metrics()
			extras.show_apps_time()
			core.keystats = nil
			extras.show_metrics()
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)
end)
