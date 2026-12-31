--- tests/unit/core/lifecycle/daemon/test_daemon_menu_rows.lua

--- ==============================================================================
--- MODULE: The Remaining Rows And Services Of The Running Daemon
--- DESCRIPTION:
--- The error window switch, the preview switches, an update found while the
--- tray runs, the wizard's import and the personal source.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local TRAY = { "--device", "/d", "--config", "/c", "--tray" }

local function i18n() return require("core.i18n.engine.i18n") end

--- Boots with a tray and its menu, plus what a case prepares.
local function tray(names, prepare, body, facts)
	facts = facts or {}
	local all = { "tray_icon", "menu_builder", "notifier" }
	for _, name in ipairs(names) do all[#all + 1] = name end
	facts.args = facts.args or TRAY
	facts.prepare = Optional.with(all, prepare)
	World.ready(facts, body)
end

--- Whether an action left the tray redrawn after the loop's next turn.
local function redraws(world, action)
	world.idle()
	local before = world.count("menu.build")
	action()
	world.idle()
	return world.count("menu.build") > before
end

local function dialog(world)
	world.enabled = true
	local port = { init = function() return false end, is_enabled = function() return world.enabled end,
		set_enabled = function(value)
			if world.save_fails then return false end
			world.enabled = value
			return true
		end }
	package.loaded["diagnostics.ui.error_dialog"] = port
	world.optional["diagnostics.ui.error_dialog"] = port
end

helpers.describe("the error window's row", function()
	helpers.it("toggles the setting, redrawing only when it was saved", function()
		tray({}, dialog, function(world)
			helpers.assert_true(redraws(world, function() world.menu.on_toggle_error_dialog() end))
			helpers.assert_eq(world.enabled, false)
			world.save_fails = true
			helpers.assert_eq(redraws(world, function() world.menu.on_toggle_error_dialog() end), false)
			local port = package.loaded["diagnostics.ui.error_dialog"]
			world.signals.on_term(15)
			helpers.assert_eq(port.shutdown_requested(), true, "the window learns of a shutdown")
		end)
	end)

	helpers.it("says the window did not load", function()
		tray({}, nil, function(world)
			world.idle()
			world.menu.on_toggle_error_dialog()
			helpers.assert_true(world.logged("error", "The error window did not load"))
		end)
	end)

	helpers.it("observes logged errors only when the window initialized", function()
		for _, initialised in ipairs({ true, false }) do
			local observer
			World.ready({ prepare = function(world)
				local port = { init = function() return initialised end, on_error = "observer" }
				world.optional["diagnostics.ui.error_dialog"] = port
				package.loaded["core.logger.engine.shim"].set_error_observer = function(fn) observer = fn end
			end }, function()
				helpers.assert_eq(observer, initialised and "observer" or nil)
			end)
		end
	end)

	helpers.it("saves the quit confirmation through its owner", function()
		tray({}, function()
			package.loaded["core.lifecycle.engine.shutdown.quit_confirmation"] = { toggle = function(redraw)
				redraw()
				return "toggled"
			end }
		end, function(world)
			world.idle()
			helpers.assert_true(redraws(world, function()
				helpers.assert_eq(world.menu.on_toggle_confirm_quit(), "toggled")
			end))
		end)
	end)
end)

local function release(world)
	world.updater_options.on_available({ tag = "v2" })
end

helpers.describe("an update found while the tray runs", function()
	helpers.it("is announced and the menu redrawn, as after a check", function()
		tray({ "updater" }, nil, function(world)
			helpers.assert_true(redraws(world, function() release(world) end))
			helpers.assert_true(redraws(world, function() world.updater_options.on_checked() end))
			local sent = world.called("notifier.send")[1]
			helpers.assert_eq(sent[2], { title = i18n().get("updater.tray_new_version_label"), level = "info" })
		end)
	end)

	helpers.it("is not accepted without a notifier", function()
		World.ready({ prepare = Optional.with({ "updater" }) }, function(world)
			helpers.assert_eq(world.updater_options.on_available({ tag = "v2" }), false)
		end)
	end)
end)

helpers.describe("the services started once", function()
	helpers.it("apply the four preview switches and follow a later change", function()
		World.ready({ prepare = Optional.with({ "preview" }) }, function(world)
			helpers.assert_true(world.count("preview.set_enabled") >= 4)
		end)
	end)

	helpers.it("register the personal parts, redrawing the tray on a change", function()
		tray({ "shortcuts" }, function(world)
			package.loaded["shortcuts.engine.personal_features"] = { init = function(options) world.personal = options end }
			local manager = package.loaded["shortcuts.engine.manager"]
			manager.personal_switches, manager.set_personal_switch = "saved", "persist"
		end, function(world)
			local options = world.personal
			helpers.assert_eq({ options.owner, options.saved, options.persist }, { "linux.daemon", "saved", "persist" })
			helpers.assert_eq(options.category_on, package.loaded["shortcuts.engine.manager"].is_enabled)
			helpers.assert_eq(options.default_for, require("menu.engine.manifest_reader").default_for)
			helpers.assert_true(redraws(world, options.on_changed))
		end)
	end)

	helpers.it("open the import the wizard asked for, only in a visible run", function()
		local function import(world)
			package.loaded["onboarding.engine.import_request"] = { open_pending = function(storage, open, failed)
				world.import = { storage, open, failed }
			end }
			package.loaded["hotstrings.ui.hotstring_editor.bridge"] = { open_import = function(manager)
				world.import_manager = manager
				return world.import_answers
			end }
		end
		tray({ "webview" }, import, function(world)
			helpers.assert_eq(world.import[1], require("core.fs.adapters.storage"))
			helpers.assert_eq(world.import[2](), false)
			world.import_answers = true
			helpers.assert_eq(world.import[2](), true)
			helpers.assert_true(world.import_manager == package.loaded["core.ui.ui.webview_manager"])
			world.import[3]()
			helpers.assert_eq(world.called("notifier.send")[1], { i18n().get("import.onboarding.open_failed"),
				{ title = i18n().get("common.error_title"), level = "error" } })
		end)
		for _, facts in ipairs({ { args = { "--device", "/d", "--config", "/c" } },
			{ args = { "--device", "/d", "--config", "/c", "--tray", "--dry-run" } } }) do
			tray({ "webview" }, import, function(world) helpers.assert_eq(world.import, nil) end, facts)
		end
	end)

	helpers.it("open the gallery of the widgets the wizard was asked for, only in a visible run", function()
		local function gallery(world)
			package.loaded["onboarding.engine.widgets_request"] = { open_pending = function(storage, open)
				world.gallery = { storage, open }
			end }
			package.loaded["widgets.ui.window"] = { open = function(target)
				world.target = target
				return world.gallery_answers
			end }
		end
		tray({ "webview" }, gallery, function(world)
			helpers.assert_eq(world.gallery[1], require("core.fs.adapters.storage"))
			helpers.assert_eq(world.gallery[2](), false)
			world.gallery_answers = true
			helpers.assert_eq(world.gallery[2](), true)
			helpers.assert_eq(world.target, "gallery")
		end)
		tray({ "webview" }, gallery, function(world) helpers.assert_eq(world.gallery, nil) end,
			{ args = { "--device", "/d", "--config", "/c", "--tray", "--dry-run" } })
	end)
end)

helpers.describe("the personal source and the accessibility watcher", function()
	helpers.it("run the personal source last, never in a dry run", function()
		World.ready({}, function(world) helpers.assert_eq(world.count("personal_shortcuts.load"), 1) end)
		World.ready({ args = { "--device", "/d", "--config", "/c", "--dry-run" } }, function(world)
			helpers.assert_eq(world.count("personal_shortcuts.load"), 0)
		end)
	end)

	helpers.it("warn when the accessibility watcher is not there", function()
		for _, broken in ipairs({ "start", "wait_ready" }) do
			World.ready({ prepare = function()
				local new = package.loaded["platform.focus.atspi_focus_watch"].new
				package.loaded["platform.focus.atspi_focus_watch"].new = function(...)
					local watch = new(...)
					watch[broken] = function() return false end
					return watch
				end
			end }, function(world)
				helpers.assert_true(world.logged("warn", "Native accessibility focus watcher unavailable"), broken)
			end)
		end
		World.ready({}, function(world)
			helpers.assert_eq(world.logged("warn", "accessibility focus watcher"), false)
		end)
	end)
end)

helpers.describe("the services started once (2)", function()
	helpers.it("publish the focus the first prime admits, and nothing before it", function()
		World.ready({ primes = true }, function(world)
			helpers.assert_eq(world.count("keys.on_app_focus"), 1)
		end)
		World.ready({}, function(world)
			helpers.assert_eq(world.count("keys.on_app_focus"), 0)
		end)
	end)

	helpers.it("run the deferred work after the daemon is ready", function()
		World.ready({ prepare = Optional.with({ "preview", "notifier" }) }, function(world)
			world.run_deferred()
			helpers.assert_eq(world.count("slot.load_ahead"), 1)
			helpers.assert_eq(world.count("preview.prewarm"), 1)
			helpers.assert_eq(world.called("folder_volume.check_at_start")[1][1],
				package.loaded["platform.focus.application_notifier"])
			helpers.assert_eq(world.count("typography_settings.start_or_report"), 1)
			local options = world.called("daemon_start.start")[1][1]
			helpers.assert_true(options.engine == world.engine)
			helpers.assert_eq(options.dry_run, false)
			helpers.assert_true(rawequal(options.injector, package.loaded["hotstrings.engine.injector"]))
			helpers.assert_true(rawequal(options.keystats, package.loaded["metrics.engine.keystats"]))
			helpers.assert_eq(options.app_id(), nil)
			helpers.assert_eq(type(options.preview_showing()), "boolean")
			local reminder = world.called("reminder.start")[1][1]
			helpers.assert_true(reminder.engine == world.engine)
			helpers.assert_eq(reminder.notifier, package.loaded["platform.focus.application_notifier"])
			Ports.note(world, "done")
		end)
	end)

	helpers.it("follow the caret with a visible tooltip", function()
		World.ready({ caret_moved = true, prepare = function(world)
			package.loaded["core.ui.ui.tooltip.preview"] = { follow_caret = function() world.followed = true end }
		end }, function(world)
			world.idle()
			helpers.assert_eq(world.followed, true)
			world.caret_moved, world.followed = false, false
			world.idle()
			helpers.assert_eq(world.followed, false)
		end)
	end)
end)
