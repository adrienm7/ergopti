--- tests/unit/core/lifecycle/daemon/test_daemon_services.lua

--- ==============================================================================
--- MODULE: The Services The Daemon Starts
--- DESCRIPTION:
--- The windows, the watchers, the updater, a reload and a restart: what the
--- daemon hands each one and what their callbacks do.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local function i18n() return require("core.i18n.engine.i18n") end

--- Boots with the restart relay and the desktop notifier recorded.
local function with(names, facts, body)
	facts.prepare = Optional.with(names, function(world)
		package.loaded["core.lifecycle.engine.reload.daemon_restart"] = {
			restart = function(request)
				world.restart_request = request
				return world.restart_how
			end,
			cancel = function() return true end }
		package.loaded["updater.engine.restarter"] = { restart = function(request)
			world.installed_restart = request
			return world.restart_how
		end }
		local port = { send = function(text, options)
			world.sent = world.sent or {}
			world.sent[#world.sent + 1] = { text = text, level = options and options.level, title = options and options.title }
			return true
		end }
		-- Both the desktop notifier and the one the daemon loads optionally.
		package.loaded["platform.system.notifier"] = port
		world.optional["platform.focus.application_notifier"] = port
	end)
	World.ready(facts, body)
end

helpers.describe("the reload command", function()
	helpers.it("restarts the daemon with its arguments and the live pause, and says so", function()
		with({}, { restart_how = "relay" }, function(world)
			world.signals.on_hup()
			helpers.assert_eq(world.restart_request.reason, "reload")
			helpers.assert_eq(world.restart_request.args, world.args)
			helpers.assert_eq(world.restart_request.paused, false)
			helpers.assert_eq(world.sent[1], { text = i18n().get("menu.reloading"), level = "info" })
			helpers.assert_eq(world.count("loop.stop"), 1, "the relay ends this daemon")
		end)
		with({}, { restart_how = "systemd", restore_paused = true }, function(world)
			world.signals.on_hup()
			helpers.assert_eq(world.restart_request.paused, true)
			helpers.assert_eq(world.count("loop.stop"), 0, "the service manager ends it")
		end)
		with({}, {}, function(world)
			world.signals.on_hup()
			helpers.assert_eq(world.count("loop.stop"), 0)
			helpers.assert_eq(world.sent, nil, "a refused restart is not announced")
		end)
	end)

	helpers.it("is ignored once a shutdown is under way", function()
		with({}, { restart_how = "systemd" }, function(world)
			world.signals.on_term(15)
			world.signals.on_hup()
			helpers.assert_eq(world.restart_request, nil)
		end)
	end)
end)

helpers.describe("the windows", function()
	helpers.it("are given the daemon's own owners", function()
		with({ "webview", "dynamic" }, {}, function(world)
			local state = world.daemon_state
			helpers.assert_true(state.engine == world.engine)
			helpers.assert_eq(state.layout, "qwerty")
			helpers.assert_eq(state.is_paused(), false)
			helpers.assert_true(state.dyn_hotstrings ~= nil and state.input_capture_gate ~= nil)
			helpers.assert_true(world.logged("info", "WebView manager daemon state wired."))
		end)
	end)

	helpers.it("reload, restart and refresh through the daemon", function()
		with({ "webview" }, { restart_how = "systemd" }, function(world)
			local state = world.daemon_state
			helpers.assert_eq(state.on_reload(), true)
			helpers.assert_eq(world.restart_request.reason, "reload")
			helpers.assert_eq(state.restart("wizard"), true)
			helpers.assert_eq(world.restart_request.reason, "wizard")
			world.forget()
			state.on_config_changed()
			helpers.assert_eq(world.count("dictionary.config"), 1)
			helpers.assert_eq(world.count("typography_settings.refresh"), 1)
		end)
	end)

	helpers.it("say that a restart is needed, and why a value is refused", function()
		with({ "webview" }, {}, function(world)
			local state = world.daemon_state
			state.notify_restart_required()
			state.notify_error("common.error_title")
			state.notify_error("any", "a ready message")
			state.notify_error("any", function(key) return "translated " .. key end)
			helpers.assert_eq(world.sent[1], { text = i18n().get("onboarding.done.restart_required"), level = "warning",
				title = i18n().get("onboarding.done.title") })
			helpers.assert_eq(world.sent[2].text, i18n().get("common.error_title"))
			helpers.assert_eq(world.sent[3], { text = "a ready message", level = "error",
				title = i18n().get("common.error_title") })
			helpers.assert_eq(world.sent[4], { text = "translated any", level = "error",
				title = "translated common.error_title" })
		end)
	end)

	helpers.it("reload the catalogue in place for a layout change", function()
		with({ "webview", "gestures" }, {}, function(world)
			world.forget()
			helpers.assert_eq(world.daemon_state.reload_layout_extensions(), true)
			helpers.assert_eq(world.count("config.reload"), 1)
			helpers.assert_eq(world.called("gestures.set_program_paused")[1], { false })
			helpers.assert_eq(world.called("gestures.set_window_switch_paused")[1], { false })
			helpers.assert_true(world.logged("info", "requested by the layout manager"))
			for _, debt in ipairs({ "stop_window_switches", "stop_programs" }) do
				local gestures = package.loaded["gestures.engine.manager"]
				local settled = gestures[debt]
				gestures[debt] = function() return false end
				world.forget()
				helpers.assert_eq(world.daemon_state.reload_layout_extensions(), false)
				helpers.assert_eq(world.count("config.reload"), 0, debt)
				gestures[debt] = settled
			end
		end)
	end)
end)

helpers.describe("the windows (2)", function()
	helpers.it("open the onboarding wizard only for a visible run", function()
		for _, case in ipairs({ { { args = { "--device", "/d", "--config", "/c", "--tray" } }, true },
			{ { args = { "--device", "/d", "--config", "/c", "--tray", "--dry-run" } }, false }, { {}, false } }) do
			with({ "webview" }, case[1], function(world)
				local run = world.called("startup.run")[1][1]
				helpers.assert_eq(run.graphical, case[2])
				helpers.assert_eq(run.path, world.root .. "/config.toml")
				helpers.assert_eq(run.show("onboarding"), true)
				world.shows = false
				helpers.assert_eq(run.show("onboarding"), false)
				run.fail("window refused")
				helpers.assert_true(world.logged("error", "window refused."))
				helpers.assert_eq(world.sent[1], { text = i18n().get("onboarding.error.open_failed"), level = "error",
					title = i18n().get("common.error_title") })
			end)
		end
	end)
end)

helpers.describe("the file watchers", function()
	helpers.it("watch the catalogue, reload it on a change and pump on each tick", function()
		with({ "watchers" }, {}, function(world)
			helpers.assert_eq(world.watch_options.hotstrings_dir, "/controlled/hotstrings")
			helpers.assert_eq(world.watch_options.personal_dir, "/controlled/hotstrings")
			helpers.assert_true(world.logged("info", "File watchers armed (mtime poll)."))
			world.forget()
			world.watch_options.on_reload()
			helpers.assert_eq(world.count("config.reload"), 1)
			world.tick()
			helpers.assert_eq(world.count("watchers.pump"), 1)
		end)
		with({ "watchers" }, { inotify = true }, function(world)
			helpers.assert_true(world.logged("info", "File watchers armed (inotify)."))
		end)
	end)

	helpers.it("retire a failing watcher, retrying until it settles", function()
		with({ "watchers" }, { watchers_stop = false }, function(world)
			package.loaded["core.fs.engine.file_watchers"].pump = function() error("inotify broke") end
			world.forget()
			world.tick()
			world.tick()
			helpers.assert_eq(world.count("watchers.stop"), 2)
			world.watchers_stop = true
			world.tick()
			world.tick()
			helpers.assert_eq(world.count("watchers.stop"), 3, "nothing is left once it stopped")
		end)
	end)
end)

--- Boots with the clipboard history and the focus watch recorded.
local function with_history(names, facts, body)
	facts.prepare = Optional.with(names, function(world)
		package.loaded["clipboard.engine.history_owner"] = {
			start = function(options) world.history = options end,
			stop = function() return true end,
			session_left = function() world.left = (world.left or 0) + 1 end,
		}
		local watch = package.loaded["platform.focus.atspi_focus_watch"]
		local new = watch.new
		watch.new = function(options)
			world.watch_options = options
			return new(options)
		end
	end)
	World.ready(facts, body)
end

helpers.describe("the clipboard history", function()
	helpers.it("is told the window in front, the pause, and redraws the menu when it changes", function()
		with_history({ "window", "tray_icon", "menu_builder" }, { args = { "--device", "/d", "--config", "/c", "--tray" } },
			function(world)
				helpers.assert_eq({ world.history.foreground() }, { "editor", "notes" })
				helpers.assert_eq(world.history.paused(), false)
				world.idle()
				local built = world.count("menu.build")
				world.history.on_notice()
				world.idle()
				helpers.assert_true(world.count("menu.build") > built)
			end)
	end)

	helpers.it("knows no application without a window reader, and stays off in a dry run", function()
		with_history({}, {}, function(world) helpers.assert_eq({ n = select("#", world.history.foreground()), world.history.foreground() }, { n = 3 }) end)
		with_history({}, { args = { "--device", "/d", "--config", "/c", "--dry-run" } }, function(world)
			helpers.assert_eq(world.history, nil)
		end)
	end)

	helpers.it("closes when the session is left, and the last word typed there is forgotten", function()
		with_history({}, {}, function(world)
			local forgotten = 0
			world.engine.forget_typed_word = function() forgotten = forgotten + 1 end
			world.watch_options.on_session_left()
			helpers.assert_eq({ world.left, forgotten }, { 1, 1 })
		end)
	end)
end)

helpers.describe("the updater", function()
	helpers.it("announces an available release and follows the pause", function()
		with({ "updater" }, {}, function(world)
			local options = world.updater_options
			helpers.assert_eq(options.is_paused(), false)
			helpers.assert_eq(options.on_available({ tag = "v9" }), true)
			helpers.assert_eq(world.sent[1].title, i18n().get("updater.tray_new_version_label"))
			helpers.assert_eq(world.sent[1].level, "info")
			helpers.assert_true(world.logged("info", "Update available: v9"))
		end)
	end)

	helpers.it("restarts on an installed release, returning to the old one if it fails to start", function()
		with({ "updater", "webview" }, { restart_how = "relay", installed_root = "/opt/new" }, function(world)
			helpers.assert_eq(world.daemon_state.restart_after_update(), true)
			local request = world.installed_restart
			helpers.assert_eq({ request.wrapper, request.paused, request.successor.root, request.args },
				{ "launcher", false, "/opt/new", world.args })
			helpers.assert_eq(world.sent[1].text, i18n().get("menu.reloading"))
			helpers.assert_eq(world.count("loop.stop"), 1)
		end)
		with({ "updater", "webview" }, { restart_how = "systemd" }, function(world)
			helpers.assert_eq(world.daemon_state.restart_after_update(), true)
			helpers.assert_eq(world.installed_restart.successor, nil)
			helpers.assert_eq(world.count("loop.stop"), 0)
		end)
		with({ "updater", "webview" }, {}, function(world)
			helpers.assert_eq(world.daemon_state.restart_after_update(), false)
			helpers.assert_eq(world.sent, nil)
		end)
	end)

	helpers.it("is stopped with the daemon", function()
		local booted
		with({ "updater" }, {}, function(world) booted = world end)
		helpers.assert_eq(booted.count("updater.stop_background_checks"), 1)
		helpers.assert_eq(booted.count("updater.cancel_update"), 1)
	end)
end)

helpers.describe("gestures and shortcuts", function()
	helpers.it("are initialized with the daemon's actions and pause", function()
		with({ "gestures", "shortcuts" }, {}, function(world)
			local options = nil
			helpers.assert_eq(world.count("gestures.init"), 1)
			options = world.called("gestures.init")[1][1]
			helpers.assert_eq({ options.persist, options.is_paused() }, { true, false })
			helpers.assert_eq(options.action_handlers, { composed = true })
			local shortcuts = world.called("shortcuts.init")[1][1]
			helpers.assert_eq(shortcuts.persist, true)
			helpers.assert_eq(shortcuts.capture_text_owner().focus, "field")
			world.script.toggle_pause()
			helpers.assert_eq(options.is_paused(), true)
		end)
		with({ "gestures" }, { args = { "--device", "/d", "--config", "/c", "--dry-run" } }, function(world)
			helpers.assert_eq(world.called("gestures.init")[1][1].is_paused(), true)
		end)
	end)
end)
