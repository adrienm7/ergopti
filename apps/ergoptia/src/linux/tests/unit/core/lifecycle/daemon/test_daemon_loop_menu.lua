--- tests/unit/core/lifecycle/daemon/test_daemon_loop_menu.lua

--- ==============================================================================
--- MODULE: The Tray Rows Of The Running Daemon
--- DESCRIPTION:
--- What each menu callback logs, runs and redraws, what it does without a
--- notifier or a tray, when a published row is retired, and the degraded tray.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local TRAY = { "--device", "/d", "--config", "/c", "--tray" }

local function i18n() return require("core.i18n.engine.i18n") end

--- Boots with a tray, its menu builder and the named capabilities.
local function tray(names, prepare, body, facts)
	facts = facts or {}
	local all = { "tray_icon", "menu_builder" }
	for _, name in ipairs(names) do all[#all + 1] = name end
	facts.args = facts.args or TRAY
	facts.prepare = Optional.with(all, function(world)
		package.loaded["menu.ui.command"] = { set_tree_source = function(source) world.tree = source end }
		package.loaded["updater.engine.restarter"] = { restart = function() return "systemd" end }
		package.loaded["core.lifecycle.engine.reload.daemon_restart"] = {
			restart = function(request) world.restart_request = request; return "systemd" end,
			cancel = function() return true end }
		package.loaded["diagnostics.ui.log_openers"] = { open_logs_folder = function(open)
			return open("/var/log/it's here")
		end }
		if prepare then prepare(world) end
	end)
	World.ready(facts, body)
end

helpers.describe("opening logs and pack files", function()
	helpers.it("runs the desktop opener in the background and reports whether it started", function()
		for _, case in ipairs({ { 0, true }, { true, true }, { 1, false } }) do
			tray({}, nil, function(world)
				world.execute_result = case[1]
				world.idle()
				world.forget()
				local quoted = require("core.text.engine.utils_core").shell_quote("/var/log/it's here")
				helpers.assert_eq(world.menu.on_open_logs(), case[2], tostring(case[1]))
				helpers.assert_eq(world.called("execute")[1][1], "/controlled/xdg-open " .. quoted .. " 2>/dev/null &")
				helpers.assert_true(world.logged("info", "Opening /var/log/it's here"))
				world.menu.on_open_file("/packs/words.toml")
				helpers.assert_true(world.logged("info", "Opening hotstring file: /packs/words.toml"))
			end)
		end
	end)
end)

helpers.describe("the choices made in the tray", function()
	helpers.it("say what was set", function()
		tray({}, function()
			package.loaded["settings.engine.scope.script_settings"].set = function() return true end
		end, function(world)
			world.idle()
			helpers.assert_eq(world.menu.on_set_log_level("DEBUG"), true)
			helpers.assert_true(world.logged("info", "Log level set to DEBUG."))
			package.loaded["shortcuts.engine.workflows"].set = function() return true end
			helpers.assert_eq(world.menu.on_set_reading_preference("shortcuts.engine.workflows", "large"), true)
			helpers.assert_true(world.logged("info", "Reading choice set to large."))
		end)
	end)

	helpers.it("restart through the Reload command, named in the log", function()
		tray({}, nil, function(world)
			world.idle()
			helpers.assert_eq(world.menu.on_reload(), true)
			helpers.assert_eq(world.restart_request.reason, "reload")
			helpers.assert_true(world.logged("info", "Reload requested by the tray menu"))
		end)
	end)

	helpers.it("follow a new layout, with no settings window to tell", function()
		tray({}, nil, function(world)
			world.idle()
			world.forget()
			world.menu.on_layout_change("azerty")
			helpers.assert_true(world.logged("start", "Applying layout 'azerty'") == false,
				"nothing was asked of the hook's writer")
			helpers.assert_true(world.logged("success", "Layout 'azerty' applied in "))
			world.idle()
			helpers.assert_eq(world.menu.layout, "azerty")
		end)
	end)

	helpers.it("announce the switch while the hook applies it", function()
		tray({ "webview" }, function(world)
			world.daemon_state = nil
			package.loaded["platform.input.keyboard_hook"].refresh_capture = function(_, apply) return apply() end
		end, function(world)
			world.idle()
			world.menu.on_layout_change("azerty")
			helpers.assert_true(world.logged("start", "Applying layout 'azerty'"))
			helpers.assert_eq(world.daemon_state.layout, "azerty")
		end)
	end)

	helpers.it("close the switch's timing when the hook refuses it", function()
		tray({}, function(world)
			package.loaded["platform.input.keyboard_hook"].refresh_capture = function() return world.accepts end
		end, function(world)
			world.idle()
			package.loaded["core.logger.engine.perf_counters"] = {
				trace = function() return "started" end,
				done = function(...) world.timing = { ... }; return 0 end, flush_now = function() end }
			world.menu.on_layout_change("azerty")
			helpers.assert_eq(world.timing, { "layout.switch", "started", "refused" })
			helpers.assert_true(world.logged("error", "Layout 'azerty' refused"))
		end)
	end)
end)

helpers.describe("the rows without a notifier", function()
	helpers.it("answer a check and an update result without one", function()
		tray({ "updater" }, nil, function(world)
			world.idle()
			world.menu.on_update_checked({ state = "current" })
			helpers.assert_eq(world.menu.on_update_finished(false, "v3", "download"), false)
			helpers.assert_eq(world.menu.on_update_finished(true, "v3"), true)
			helpers.assert_eq(world.logged("error", "attempt to"), false)
		end)
	end)

	helpers.it("tell both when there is one", function()
		tray({ "updater", "notifier" }, nil, function(world)
			world.idle()
			world.menu.on_update_finished(false, "v3", "download")
			helpers.assert_eq(world.called("notifier.send")[1], { i18n().get("updater.install_error_download"),
				{ title = i18n().get("updater.window_title"), level = "error" } })
		end)
	end)
end)

helpers.describe("a published menu", function()
	local facts = {
		{ "a shutdown is under way", function(world) world.signals.on_term(15) end },
		{ "the builder is replaced", function() package.loaded["menu.ui.builder.builder"].build = function() end end },
		{ "the tray's publisher is replaced", function() package.loaded["tray.adapters.menu"].setMenu = function() end end },
		{ "the tray's pause mark is replaced",
			function() package.loaded["tray.adapters.menu"].setPaused = function() end end },
		{ "the tray failed", function(world)
			package.loaded["tray.adapters.menu"].pump = function() error("panel gone") end
			world.idle()
		end },
	}
	for _, case in ipairs(facts) do
		helpers.it("is withdrawn from menu commands once " .. case[1], function()
			tray({}, nil, function(world)
				world.idle()
				helpers.assert_eq(world.tree(), { { title = "row" } })
				case[2](world)
				helpers.assert_nil(world.tree())
			end)
		end)
	end
end)

helpers.describe("the windows without a notifier or a tray", function()
	helpers.it("say nothing and raise nothing", function()
		World.ready({ args = TRAY, prepare = Optional.with({ "webview" }, function()
			package.loaded["onboarding.engine.import_request"] = { open_pending = function(_, _, failed)
				failed()
			end }
		end) }, function(world)
			world.daemon_state.notify_restart_required()
			world.daemon_state.notify_error("common.error_title")
			world.called("startup.run")[1][1].fail("window refused")
			helpers.assert_true(world.logged("error", "window refused."))
		end)
	end)

	helpers.it("register a personal part without a menu to redraw", function()
		World.ready({ prepare = Optional.with({ "shortcuts", "updater" }, function(world)
			package.loaded["shortcuts.engine.personal_features"] = { init = function(options) world.personal = options end }
		end) }, function(world)
			world.personal.on_changed()
			world.updater_options.on_checked()
		end)
	end)

	helpers.it("reload for the paths editor, naming it", function()
		tray({ "webview" }, nil, function(world)
			world.daemon_state.on_reload()
			helpers.assert_true(world.logged("info", "Reload requested by the paths editor"))
		end)
	end)

	helpers.it("say the optional managers were initialized", function()
		World.ready({ prepare = Optional.with({ "gestures", "shortcuts" }) }, function(world)
			helpers.assert_true(world.logged("info", "Gestures manager initialized."))
			helpers.assert_true(world.logged("info", "Shortcuts manager initialized."))
		end)
	end)
end)

--- Boots with a tray whose menu builder is missing: the two-row fallback.
local function degraded(args, prepare, body)
	World.ready({ args = args, prepare = Optional.with({ "tray_icon" }, function(world)
		package.loaded["core.ui.engine.gui_stack"] = { check_at_start = function() end,
			record_windows_missing = function() end }
		package.loaded["tray.host_check"] = { schedule = function() end }
		package.loaded["tray.adapters.status_notifier_host"] = {}
		if prepare then prepare(world) end
	end) }, body)
end

helpers.describe("the degraded tray", function()
	helpers.it("names the driver and its layout, with a translated Quit", function()
		local i18n_port = i18n()
		local get = i18n_port.get
		local function translated()
			i18n_port.get = function(key, ...)
				if key == "menu.global.quit" then return "⏻ Stop now" end
				return get(key, ...)
			end
		end
		degraded(TRAY, translated, function(world)
			local row = world.called("tray.setFallbackMenu")[1]
			i18n_port.get = get
			helpers.assert_eq({ row[1], row[2] }, { "Ergopti qwerty", "Stop now" })
		end)
		degraded({ "--device", "/d", "--config", "/c", "--tray", "--layout", "azerty" }, nil, function(world)
			helpers.assert_eq(world.called("tray.setFallbackMenu")[1][1], "Ergopti azerty")
		end)
	end)

	helpers.it("quits through the user's Quit, naming its source", function()
		degraded(TRAY, function(world)
			local menu = package.loaded["tray.adapters.menu"]
			menu.setFallbackMenu = function(_, _, quit) world.quit = quit end
		end, function(world)
			world.quit()
			helpers.assert_true(world.logged("start", "Shutdown quiescence started (degraded tray quit)."))
			helpers.assert_eq(world.logged("error", "The user Quit owner raised"), false)
		end)
	end)

	helpers.it("quits through the shutdown alone when the user's Quit raises", function()
		degraded(TRAY, function(world)
			local menu = package.loaded["tray.adapters.menu"]
			menu.setFallbackMenu = function(_, _, quit) world.quit = quit end
			package.loaded["settings.engine.scope.registry"] = { pending = function() error("writer unknown") end }
		end, function(world)
			world.quit()
			helpers.assert_true(world.logged("error", "The user Quit owner raised"))
			helpers.assert_true(world.logged("start", "Shutdown quiescence started (degraded tray quit)."))
		end)
	end)
end)
