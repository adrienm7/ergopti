--- tests/unit/core/lifecycle/daemon/test_daemon_tray.lua

--- ==============================================================================
--- MODULE: The Tray Menu The Daemon Builds
--- DESCRIPTION:
--- The context the daemon hands the menu builder and what each of its callbacks
--- does, the degraded tray, and when the menu is redrawn.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local TRAY = { "--device", "/d", "--config", "/c", "--tray" }

local function i18n() return require("core.i18n.engine.i18n") end

--- Boots with a tray, its menu builder and the named capabilities.
local function tray(names, facts, body)
	local all = { "tray_icon", "menu_builder", "notifier" }
	for _, name in ipairs(names) do all[#all + 1] = name end
	facts.args = facts.args or TRAY
	facts.prepare = Optional.with(all, function(world)
		package.loaded["updater.engine.restarter"] = { restart = function() return world.restart_how end }
		package.loaded["platform.system.notifier"] = package.loaded["platform.focus.application_notifier"]
	end)
	World.ready(facts, body)
end

--- Whether a callback asked for a redraw, and the loop's next turn gave it.
local function redraws(world, callback)
	world.idle()
	local before = world.count("menu.build")
	callback()
	world.idle()
	return world.count("menu.build") > before
end

-- Any module can stand for the owner of a reading choice; its setter is replaced.
local OWNER = "shortcuts.engine.workflows"

helpers.describe("the tray menu", function()
	helpers.it("is drawn by the loop's first turn and redrawn on a change", function()
		tray({}, {}, function(world)
			helpers.assert_eq(world.count("tray.start"), 1)
			helpers.assert_eq(world.count("menu.build"), 0, "nothing is built before the loop")
			world.idle()
			helpers.assert_eq(world.count("menu.build"), 1)
			helpers.assert_eq(world.count("tray.setMenu"), 1)
			world.idle()
			world.idle()
			helpers.assert_eq(world.count("tray.pump"), 3)
			for _, ask in ipairs({ world.menu.on_menu_changed, world.on_catalogue, world.auto_click,
				world.login_watch, world.menu.on_toggle_pause }) do
				helpers.assert_true(redraws(world, ask))
			end
			helpers.assert_eq(world.menu.paused, true)
			local shown = world.called("tray.setPaused")
			helpers.assert_eq(shown[#shown], { true })
		end)
	end)

	helpers.it("carries the running daemon's facts", function()
		tray({ "dynamic", "preview" }, {}, function(world)
			world.idle()
			local menu = world.menu
			helpers.assert_eq({ menu.paused, menu.layout, menu.log_level, menu.dry_run, menu.verbose },
				{ false, "qwerty", "ERROR", false, false })
			helpers.assert_true(menu.engine == world.engine)
			helpers.assert_true(menu.dyn_hotstrings ~= nil and menu.tooltip_preview ~= nil)
			helpers.assert_eq(menu.is_paused(), false)
			helpers.assert_eq(menu.reload_in_flight(), false)
		end)
	end)

	helpers.it("pumps the tray and drops one that fails", function()
		tray({}, {}, function(world)
			package.loaded["tray.adapters.menu"].pump = function() error("panel gone") end
			world.idle()
			world.idle()
			helpers.assert_eq(world.count("tray.destroy"), 1)
		end)
	end)

	helpers.it("sleeps on the tray's descriptors too", function()
		tray({}, { tray_companion = "glib-fd" }, function(world)
			world.loop.idleWait(20, "loop-fd")
			helpers.assert_eq(world.called("hook.idle_wait")[1], { 20, { "loop-fd", "glib-fd" } })
		end)
	end)

	helpers.it("stops the daemon when the toolkit refuses it, and tells a failed icon", function()
		local facts = { args = TRAY, gui_refusal = 3 }
		facts.prepare = Optional.with({ "tray_icon", "menu_builder" })
		World.run(facts, function(world)
			helpers.assert_eq(world.exit, 3)
			helpers.assert_eq(world.count("tray.start"), 0)
		end)
		tray({}, { tray_starts = false }, function(world)
			helpers.assert_true(world.logged("error", "The tray icon could not be created."))
			helpers.assert_eq(world.host_check, nil)
		end)
		tray({}, {}, function(world)
			helpers.assert_eq(world.host_check.tray, package.loaded["tray.adapters.menu"])
			helpers.assert_eq(world.host_check.after(1, function() end), true)
		end)
	end)
end)

helpers.describe("the tray menu (2)", function()
	helpers.it("says why there is no icon", function()
		World.ready({}, function(world)
			helpers.assert_true(world.logged("info", "Tray icon disabled (no --tray)"))
		end)
		World.ready({ args = TRAY }, function(world)
			helpers.assert_true(world.logged("warn", "the tray adapter could not load"))
		end)
		local facts = { args = { "--device", "/d", "--config", "/c" }, prepare = Optional.with({ "tray_icon" }) }
		World.ready(facts, function(world)
			helpers.assert_eq(world.count("tray.start"), 0)
		end)
	end)

	helpers.it("falls back to a title and a Quit row without the menu builder", function()
		local facts = { args = TRAY, prepare = Optional.with({ "tray_icon" }, function()
			package.loaded["core.ui.engine.gui_stack"] = { check_at_start = function() end, record_windows_missing = function() end }
			package.loaded["tray.host_check"] = { schedule = function() end }
			package.loaded["tray.adapters.status_notifier_host"] = {}
		end) }
		World.ready(facts, function(world)
			local row = world.called("tray.setFallbackMenu")[1]
			helpers.assert_eq(row[1]:match("%S+$"), "qwerty", "the title names the physical family")
			helpers.assert_eq(row[2], (i18n().get("menu.global.quit"):gsub("^%S+%s+", "")))
			row[3]()
			helpers.assert_eq(world.count("loop.stop"), 1)
		end)
	end)
end)

--- The answers `current` gives once each retained owner is replaced.
local function replaced_owners(world, hook, current)
	local answers = {}
	local output = "layouts.adapters.keyboard_layout"
	local layout = package.loaded[output]
	for _, swap in ipairs({ { hook, "set_layout" }, { layout, "refresh" }, { package.loaded, output } }) do
		local kept = swap[1][swap[2]]
		swap[1][swap[2]] = function() end
		answers[#answers + 1] = current()
		swap[1][swap[2]] = kept
	end
	return answers
end

helpers.describe("what the menu's rows do", function()
	helpers.it("quit through the shared quit owner", function()
		tray({}, {}, function(world)
			world.idle()
			world.menu.on_quit("tray")
			helpers.assert_eq(world.count("loop.stop"), 1)
		end)
	end)

	helpers.it("change the physical family, capture included", function()
		tray({ "webview" }, {}, function(world)
			world.idle()
			local hook = package.loaded["platform.input.keyboard_hook"]
			local applied, current_answer, after
			world.daemon_state.marker = "kept"
			hook.refresh_capture = function(layout, apply, current)
				applied, current_answer = apply(), current()
				after = replaced_owners(world, hook, current)
				return true
			end
			world.forget()
			helpers.assert_true(redraws(world, function() world.menu.on_layout_change("azerty") end))
			helpers.assert_eq({ applied, current_answer, after }, { true, true, { false, false, false } })
			helpers.assert_eq(world.called("layout.refresh")[1], {})
			helpers.assert_eq(world.daemon_state.layout, "azerty")
			helpers.assert_eq(world.daemon_state.marker, "kept")
			helpers.assert_true(world.logged("success", "Layout 'azerty' applied in "))
			hook.refresh_capture = function() return false end
			world.menu.on_layout_change("qwerty")
			helpers.assert_eq(world.daemon_state.layout, "azerty", "a refused capture changes nothing")
			helpers.assert_true(world.logged("error", "Layout 'qwerty' refused"))
		end)
	end)

	helpers.it("tell the result of an update check", function()
		tray({ "updater" }, {}, function(world)
			world.idle()
			local told = {}
			package.loaded["updater.engine.check_notice"] = { body = function(result, _, label)
				told = { result.state, label("stable"), label("nightly") }
				return "body"
			end }
			helpers.assert_true(redraws(world, function() world.menu.on_update_checked({ state = "error" }) end))
			helpers.assert_eq(told, { "error", i18n().get("button.ok"), "nightly" })
			local sent = world.called("notifier.send")
			helpers.assert_eq(sent[1], { "body", { title = i18n().get("updater.window_title"), level = "warning" } })
			world.menu.on_update_checked({ state = "current" })
			helpers.assert_eq(world.called("notifier.send")[2][2].level, "info")
		end)
	end)
end)

helpers.describe("what the menu's rows do (2)", function()
	helpers.it("restart on a finished update, or say which step failed", function()
		for stage, key in pairs({ download = "updater.install_error_download",
			signature = "updater.install_error_signature", unpack = "updater.install_error" }) do
			tray({ "updater" }, {}, function(world)
				world.idle()
				helpers.assert_true(redraws(world, function()
					helpers.assert_eq(world.menu.on_update_finished(false, "v2", stage), false)
				end))
				helpers.assert_eq(world.called("notifier.send")[1], { i18n().get(key),
					{ title = i18n().get("updater.window_title"), level = "error" } })
			end)
		end
		for how, case in pairs({ systemd = { true, "updater.installed_restarting", "info" },
			refused = { false, "updater.installed_restart_refused", "warning" } }) do
			tray({ "updater" }, { restart_how = how == "systemd" and how or nil }, function(world)
				world.idle()
				helpers.assert_eq(world.menu.on_update_finished(true, "v%2"), case[1])
				local notice = world.called("notifier.send")
				helpers.assert_eq(notice[#notice], { (i18n().get(case[2]):gsub("{1}", "v%%2")),
					{ title = i18n().get("updater.window_title"), level = case[3] } })
			end)
		end
	end)

	helpers.it("open the delimiter window, or warn without one", function()
		tray({ "webview" }, {}, function(world)
			world.idle()
			world.menu.on_add_delimiter()
			helpers.assert_eq(world.called("webview.show")[1], { "hotstrings_config_window" })
		end)
		tray({}, {}, function(world)
			world.idle()
			world.menu.on_add_delimiter()
			helpers.assert_true(world.logged("warn", "a custom delimiter cannot be added"))
			world.menu.on_show_setup_wizard()
			helpers.assert_true(world.logged("info", "webview manager not available"))
		end)
		tray({ "webview" }, {}, function(world)
			world.idle()
			world.forget()
			world.menu.on_show_setup_wizard()
			helpers.assert_eq(world.called("webview.show")[1], { "onboarding" })
		end)
	end)

	helpers.it("open a pack with its path quoted, and nothing without one", function()
		tray({}, {}, function(world)
			world.idle()
			world.menu.on_open_file("/home/me/l'autre.toml")
			local command = world.called("execute")[1][1]
			helpers.assert_eq(command, "/controlled/xdg-open "
				.. require("core.text.engine.utils_core").shell_quote("/home/me/l'autre.toml") .. " 2>/dev/null &")
			world.menu.on_open_file("")
			world.menu.on_open_file(nil)
			helpers.assert_eq(world.count("execute"), 1)
		end)
	end)

	helpers.it("open the logs through their one owner", function()
		tray({}, {}, function(world)
			local opened = {}
			package.loaded["diagnostics.ui.log_openers"] = {
				open_logs_folder = function(open) opened[#opened + 1] = open("/logs"); return "folder" end,
				open_today_log = function(open) opened[#opened + 1] = open("/today"); return "today" end,
				open_today_errors = function(open) opened[#opened + 1] = open("/errors"); return "errors" end }
			world.idle()
			package.loaded["diagnostics.ui.log_openers"] = nil
			helpers.assert_eq(world.menu.on_open_logs(), "folder")
			helpers.assert_eq(world.menu.on_open_today_log(), "today")
			helpers.assert_eq(world.menu.on_open_error_log(), "errors")
			helpers.assert_eq(opened, { true, true, true })
		end)
	end)
end)

helpers.describe("what the menu's rows do (3)", function()
	helpers.it("save the log level and the reading choices, redrawing only when saved", function()
		tray({}, {}, function(world)
			world.idle()
			local menu = world.menu
			helpers.assert_true(redraws(world, function() helpers.assert_eq(menu.on_set_log_level("INFO"), true) end))
			local settings = package.loaded["settings.engine.scope.script_settings"]
			settings.set = function() return false end
			helpers.assert_eq(redraws(world, function() helpers.assert_eq(menu.on_set_log_level("INFO"), false) end), false)
			local saved = true
			local previous = package.loaded[OWNER]
			package.loaded[OWNER] = { set = function() return saved end }
			helpers.assert_true(redraws(world, function()
				helpers.assert_eq(menu.on_set_reading_preference(OWNER, "on"), true)
			end))
			saved = false
			helpers.assert_eq(redraws(world, function()
				helpers.assert_eq(menu.on_set_reading_preference(OWNER, "off"), false)
			end), false)
			helpers.assert_true(world.logged("error", "Reading choice off could not be saved"))
			package.loaded[OWNER] = previous
		end)
	end)
end)
