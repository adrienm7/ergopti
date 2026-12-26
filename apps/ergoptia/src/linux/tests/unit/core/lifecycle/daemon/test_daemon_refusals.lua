--- tests/unit/core/lifecycle/daemon/test_daemon_refusals.lua

--- ==============================================================================
--- MODULE: Catalogue Folder, Reloads, Quits And Facts Of The Daemon
--- DESCRIPTION:
--- Where the catalogue is read from, a reload in place, what the shared Quit
--- owner is given, and the diagnostic facts a ready daemon records.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local function i18n() return require("core.i18n.engine.i18n") end

--- Boots without --config, the default folder answering one metadata question.
local function folder(stat, code, body)
	World.run({ args = { "--device", "/d" }, prepare = function(world)
		local real = require("luv")
		package.loaded.luv = setmetatable({ fs_stat = function(path)
			world.inspected = path
			if stat then return { type = stat } end
			return nil, "refused", code
		end }, { __index = real })
	end }, body)
end

helpers.describe("the catalogue folder", function()
	helpers.it("is the personal one, present or not yet created", function()
		for _, case in ipairs({ { "directory" }, { nil, "ENOENT" } }) do
			folder(case[1], case[2], function(world)
				helpers.assert_eq(world.config_path, world.root .. "/hotstrings")
				helpers.assert_eq(world.inspected, world.root .. "/hotstrings")
			end)
		end
	end)

	helpers.it("refuses anything that is not a folder, or cannot be inspected", function()
		folder("file", nil, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.crash:find("Hotstring catalogue path is not a directory", 1, true) ~= nil)
		end)
		folder(nil, "EACCES", function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.crash:find("Hotstring catalogue directory inspection failed: EACCES", 1, true) ~= nil)
		end)
	end)
end)

--- Boots with the magic key's scope recorded, its reload left to the case.
local function magic(names, body)
	World.ready({ prepare = Optional.with(names, function()
		package.loaded["hotstrings.engine.catalogue.scope"] = { apply_magic = function(char, ports)
			local reloaded, why = ports.reload()
			ports.after_restore()
			return reloaded, { char, why }
		end }
	end) }, body)
end

helpers.describe("a reload in place", function()
	helpers.it("serves a new magic key without restarting", function()
		magic({}, function(world)
			world.forget()
			helpers.assert_eq(world.apply_magic("#"), true)
			helpers.assert_eq(world.count("config.reload"), 1)
			helpers.assert_true(world.logged("info", "requested by the magic key"))
		end)
	end)

	for debt, words in pairs({ stop_window_switches = "a window operation", stop_programs = "a user program" }) do
		helpers.it("is postponed while " .. words .. " owns native work", function()
			magic({ "gestures" }, function(world)
				local gestures = package.loaded["gestures.engine.manager"]
				local settled = gestures[debt]
				gestures[debt] = function() return false end
				world.forget()
				helpers.assert_eq(world.apply_magic("#"), false)
				helpers.assert_true(world.logged("warn", "Reload postponed while " .. words))
				helpers.assert_eq(world.count("config.reload"), 0)
				helpers.assert_eq(world.count("gestures.set_program_paused"), 0)
				gestures[debt] = settled
			end)
		end)
	end

	helpers.it("lets an older Reload click join it", function()
		local facts = { args = { "--device", "/d", "--config", "/c", "--tray" }, prepare =
			Optional.with({ "tray_icon", "menu_builder", "webview", "watchers" }, function(world)
				package.loaded["menu.ui.builder.builder"].build = function()
					return { { title = "Reload", joins_reload = true, fn = function() world.reloads = (world.reloads or 0) + 1 end } }
				end
				world.optional["menu.ui.builder.builder"] = package.loaded["menu.ui.builder.builder"]
			end) }
		for _, reload in ipairs({ function(world) world.daemon_state.reload_layout_extensions() end,
			function(world) world.watch_options.on_reload() end }) do
			World.ready(facts, function(world)
				world.idle()
				local row = world.called("tray.setMenu")[1][1][1]
				reload(world)
				world.forget()
				row.fn()
				package.loaded["core.ui.ui.webview_manager"].get_daemon_state().on_config_changed()
				world.idle()
				helpers.assert_eq(row.fn(), false)
				helpers.assert_true(world.logged("info", "joined the reload that already ran"))
			end)
		end
	end)

	helpers.it("says when the reload notice itself fails", function()
		World.ready({ restart_how = "systemd", prepare = Optional.with({ "webview", "updater" }, function(world)
			package.loaded["updater.engine.restarter"] = { restart = function() return "systemd" end }
			package.loaded["platform.system.notifier"] = { send = function() error("bus gone") end }
		end) }, function(world)
			helpers.assert_eq(world.daemon_state.restart_after_update(), true)
			helpers.assert_true(world.logged("warn", "Reload notification failed: "))
		end)
	end)
end)

helpers.describe("a reload in place (2)", function()
	helpers.it("ends this daemon with its reason when the relay takes over", function()
		World.ready({ prepare = Optional.with({ "webview", "updater" }, function()
			package.loaded["updater.engine.restarter"] = { restart = function() return "relay" end }
			package.loaded["platform.system.notifier"] = { send = function() return true end }
		end) }, function(world)
			world.daemon_state.restart_after_update()
			helpers.assert_eq(world.logged("warn", "Reload notification failed"), false)
			helpers.assert_true(world.logged("start", "(update installed)"))
		end)
	end)
end)

local function quitting(body)
	World.ready({ prepare = function(world)
		package.loaded["core.lifecycle.engine.shutdown.quit_request"] = {
			new = function(options) world.quit = options; return function() return true end end,
			notifying = function(owner, refused) world.refused = refused; return owner end }
		package.loaded["settings.engine.scope.registry"] = { pending = function() return "writing" end }
		package.loaded["menu.ui.builder.feature_notice"] = { quit_refused = function(get)
			world.told = (world.told or 0) + 1
			world.told_get = get
		end }
	end }, body)
end

helpers.describe("what the Quit and the signals carry", function()
	helpers.it("give the shared owner the daemon's writers, layout and timings", function()
		quitting(function(world)
			local quit = world.quit
			helpers.assert_eq(quit.writer_active(), "writing")
			helpers.assert_eq(quit.publication_pending(), false)
			quit.apply_pause_layout()
			helpers.assert_eq(world.count("pause_layout_switch.quit_safely"), 1)
			quit.report_update_quit("why")
			helpers.assert_eq(world.called("boot_ready.report_quit")[1], { "why" })
			local ran
			helpers.assert_eq(quit.schedule(2, function() ran = true end), true)
			world.timers.test.advance(2)
			helpers.assert_eq(ran, true)
			local seconds = require("luv").hrtime() / 1e9
			helpers.assert_true(math.abs(quit.now() - seconds) < 5)
			helpers.assert_eq(quit.timeout, require("core.timing.engine.timings").ms("ui", "user_quit_deadline_ms") / 1000)
			helpers.assert_eq(quit.poll, 0.25)
			quit.notify_refused()
			world.refused()
			helpers.assert_eq(world.told, 2)
			helpers.assert_eq(world.told_get, i18n().get)
			helpers.assert_true(world.script.handlers["script_quit"] ~= nil)
		end)
	end)

	helpers.it("name the signal, and say when the watcher could not be told", function()
		World.ready({}, function(world)
			world.signals.on_term(15)
			helpers.assert_true(world.logged("info", "Signal 15 received"))
			helpers.assert_true(world.logged("start", "(signal 15)"))
			helpers.assert_eq(world.logged("error", "update watcher"), false)
		end)
		World.ready({ prepare = function()
			package.loaded["updater.engine.boot_ready"].report_quit = function() error("no watcher") end
		end }, function(world)
			world.signals.on_term(15)
			helpers.assert_true(world.logged("error", "The update watcher could not be told of the signal: "))
		end)
		World.ready({ restart_how = "systemd" }, function(world)
			world.signals.on_hup()
			helpers.assert_true(world.logged("info", "Reload requested by SIGHUP"))
		end)
	end)
end)

helpers.describe("the facts of a ready daemon", function()
	helpers.it("are its locale, layout, level and enabled categories", function()
		World.ready({}, function(world)
			local facts = world.snapshot
			helpers.assert_eq({ facts.boot_ms, facts.locale, facts.keyboard_layout, facts.log_level,
				facts.features_enabled, facts.features_total },
				{ 12, i18n().get_locale(), "Controlled (US)", "ERROR", 1, 2 })
		end)
	end)

	helpers.it("are refused aloud when one cannot be read", function()
		World.ready({ prepare = function()
			package.loaded["hotstrings.engine.catalogue.config"].get_categories = function() error("no catalogue") end
		end }, function(world)
			helpers.assert_true(world.logged("error", "Diagnostic snapshot could not be collected: "))
			helpers.assert_eq(world.snapshot, nil)
		end)
		World.ready({ prepare = function()
			package.loaded["hotstrings.engine.catalogue.config"].get_categories = function() return nil end
		end }, function(world)
			helpers.assert_eq({ world.snapshot.features_enabled, world.snapshot.features_total }, { 0, 0 })
		end)
		World.ready({ prepare = function(world)
			package.loaded["diagnostics.engine.reports.snapshot"].prepare = function() error("probe refused") end
		end }, function(world)
			helpers.assert_true(world.logged("error", "Diagnostic snapshot could not be prepared: "))
			helpers.assert_eq(world.logged("error", "could not be collected"), false)
		end)
	end)
end)
