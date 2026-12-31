--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_post_boot.lua

--- ==============================================================================
--- MODULE: Post-boot Tests
--- DESCRIPTION:
--- What runs once the driver is ready: the deferred checks and their refusals,
--- the file watchers, the reload timing and the field run.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local SCHEDULER = "core.events.timer_scheduler"
local PROBE = "layouts.engine.probe_leftovers"
local PENDING = "layouts.engine.pending_layout_activation"
local INSTALL = "layouts.engine.registry.install"
local KEYMAP = "hotstrings.engine.expander"
local IMPORT = "onboarding.engine.import_request"
local GALLERY = "onboarding.engine.widgets_request"
local FIELD = "diagnostics.engine.field_run.field_run"
local WATCHERS = "core.fs.engine.file_watchers"
local BUDGET = "core.logger.engine.perf_budget"

local function booted(options)
	local world = World.booted(options)
	world.logs = {}
	return world
end

--- The pending-layout owner and the leftover probe, with the given resume.
local function layouts(extra)
	local modules = extra or {}
	modules[PENDING] = modules[PENDING] or { production_deps = function() return {} end }
	modules[PROBE] = modules[PROBE] or { production_deps = function() return {} end,
		run = function(resume) resume() end }
	return modules
end

helpers.describe("deferred post-boot work", function()
	helpers.it("runs nothing of it before the boot is ready", function()
		local world = booted()
		for _, what in ipairs({ "settings.engine.folder_locality.check", "core.ui.ui.builder.warmup_webkit",
			IMPORT .. ".open_pending", "settings.ui.menu.unused_keys_cleanup.warn_unused",
			KEYMAP .. ".collision_report", INSTALL .. ".report_duplicate_bundles" }) do
			helpers.assert_eq(world:called(what), false, what)
		end
		world.journal = {}
		world:run_timers()
		for _, what in ipairs({ "settings.engine.folder_locality.check", "core.ui.ui.builder.warmup_webkit",
			IMPORT .. ".open_pending", "settings.ui.menu.unused_keys_cleanup.warn_unused",
			KEYMAP .. ".collision_report", INSTALL .. ".report_duplicate_bundles", PENDING .. ".resume" }) do
			helpers.assert_true(world:called(what), what)
		end
		helpers.assert_eq(world:calls("settings.engine.folder_locality.check")[1][1], "/cfg/")
		helpers.assert_eq(world:calls("settings.ui.menu.unused_keys_cleanup.warn_unused")[1][1],
			"/cfg/ConfigTomlPath/")
		helpers.assert_eq(world:logged("error", ""), nil)
	end)

	helpers.it("waits the delays the timing registry gives", function()
		local delays = {}
		World.booted({ modules = {
			["core.timing.engine.timings"] = { sec = function(_, key) return key end, ms = function() return 0 end },
			[SCHEDULER] = { after = function(delay, fn)
				delays[#delays + 1] = delay
				return { fn = fn }, true
			end },
		} })
		helpers.assert_eq(table.concat(delays, " "), "0 webkit_warmup_delay_ms 0 0 unused_keys_warning_delay_ms "
			.. "collision_report_delay_ms pending_layout_activation_delay_ms")
	end)

	helpers.it("names each check that could not be scheduled", function()
		local world = World.booted({ modules = { [SCHEDULER] = {
			after = function() return nil, false end,
		} } })
		for _, label in ipairs({ "WebKit warm-up", "setup wizard import", "widget gallery", "unused configuration check",
			"hotstring collision report", "keyboard layout checks" }) do
			helpers.assert_true(world:logged("error", "post-boot " .. label .. " could not be scheduled") ~= nil, label)
		end
		helpers.assert_true(world:logged("error", "volume check could not be scheduled") ~= nil)
	end)

	helpers.it("opens the import the setup wizard asked for, or says it could not", function()
		local ports = {}
		local opens = true
		local world = booted({ modules = {
			[IMPORT] = { open_pending = function(storage, open, failed)
				ports = { storage = storage, open = open, failed = failed }
			end },
			["hotstrings.ui.hotstring_editor"] = { open = function() return opens end },
		} })
		world:run_timers()
		helpers.assert_true(ports.storage == world.loaded["core.fs.adapters.storage"])
		helpers.assert_eq(ports.open(), true)
		helpers.assert_eq(world:calls("hotstrings.ui.hotstring_editor.open")[1][1], "import")
		opens = nil
		helpers.assert_eq(ports.open(), false)
		world.notifications = {}
		ports.failed()
		helpers.assert_eq(world.notifications[1].title, "i18n:common.error_title")
		helpers.assert_eq(world.notifications[1].body, "i18n:import.onboarding.open_failed")
		helpers.assert_eq(world.notifications[1].kind, "error")
	end)
end)

helpers.describe("the gallery of the widgets the setup wizard asked for", function()
	helpers.it("opens on the gallery, or says it could not", function()
		local ports, opens = {}, true
		local world = booted({ modules = {
			[GALLERY] = { open_pending = function(storage, open, failed)
				ports = { storage = storage, open = open, failed = failed }
			end },
			["widgets.ui.window"] = { open = function() return opens end },
		} })
		world:run_timers()
		helpers.assert_true(ports.storage == world.loaded["core.fs.adapters.storage"])
		helpers.assert_eq(ports.open(), true)
		helpers.assert_eq(world:calls("widgets.ui.window.open")[1][1], "gallery")
		opens = nil
		helpers.assert_eq(ports.open(), false)
		world.notifications = {}
		ports.failed()
		helpers.assert_eq(world.notifications[1].title, "i18n:common.error_title")
		helpers.assert_eq(world:calls("core.i18n.engine.i18n.format")[1][1], "notify.window_failed")
		helpers.assert_eq(world.notifications[1].kind, "error")
	end)
end)

helpers.describe("deferred work that fails", function()
	helpers.it("survives a WebKit warm-up that fails", function()
		local world = booted({ modules = { ["core.ui.ui.builder"] = {
			warmup_webkit = function() error("no web view") end,
		} } })
		world:run_timers()
		helpers.assert_true(world:called(KEYMAP .. ".collision_report"), "the other checks still run")
	end)

	helpers.it("logs the unused entries and the collisions it could not list", function()
		local world = booted({ modules = {
			["settings.ui.menu.unused_keys_cleanup"] = { warn_unused = function() error("parse") end },
			[KEYMAP] = { collision_report = function() error("matcher") end,
				list_toml_groups = function() return {} end, get_sections = function() return nil end },
		} })
		world:run_timers()
		helpers.assert_true(world:logged("error", "entries could not be listed") ~= nil)
		helpers.assert_contains(world:logged("error", "collisions could not be listed"), "matcher")
	end)

	helpers.it("writes the collision line when there is one", function()
		local world = booted({ modules = { [KEYMAP] = { collision_report = function() return "a ~ b" end,
			list_toml_groups = function() return {} end, get_sections = function() return nil end } } })
		world:run_timers()
		helpers.assert_eq(world:logged("info", "a ~ b"), "a ~ b")
		local quiet = booted()
		quiet:run_timers()
		helpers.assert_eq(#quiet.logs, 0)
	end)

	helpers.it("confirms the pending layouts after the probe leftovers are gone", function()
		local world = booted({ modules = layouts() })
		helpers.assert_true(world:position(PENDING .. ".init") < world:position(PROBE .. ".init"))
		world:run_timers()
		helpers.assert_eq(#world:calls(PENDING .. ".resume"), 1)
	end)

	helpers.it("confirms them even when the cleanup fails, and reports each failure", function()
		local world = booted({ modules = layouts({
			[PROBE] = { production_deps = function() return {} end, run = function() error("locked") end },
			[INSTALL] = { report_duplicate_bundles = function() error("no list") end },
		}) })
		world:run_timers()
		helpers.assert_eq(#world:calls(PENDING .. ".resume"), 1)
		helpers.assert_contains(world:logged("error", "duplicate keyboard-layout bundles"), "no list")
		helpers.assert_contains(world:logged("error", "probe leftovers could not be removed"), "locked")
	end)

	helpers.it("logs pending layouts it could not check", function()
		local world = booted({ modules = layouts({ [PENDING] = { production_deps = function() return {} end,
			resume = function() error("no sources") end } }) })
		world:run_timers()
		helpers.assert_contains(world:logged("error", "pending keyboard layouts could not be checked"), "no sources")
	end)
end)

helpers.describe("once ready", function()
	helpers.it("restores the windows, opens the bug report on its shortcut and reports the release", function()
		local world = World.booted({ modules = { ["diagnostics.ui.report_shortcut"] = {} } })
		helpers.assert_true(world:called("menu.engine.ui_restore.restore"))
		helpers.assert_true(world:called("core.ui.engine.dock_icon.start"))
		helpers.assert_true(world:called("metrics.engine.perf.phase_stats.start"))
		helpers.assert_true(world:called("diagnostics.ui.error_dialog.init"))
		helpers.assert_true(world:called("platform.input.keyboard_geometry.initialize"))
		helpers.assert_true(world:called("core.i18n.engine.i18n.adopt_saved_locale"))
		local cut, settings = "updater.engine.config_backup.recover", "settings.engine.scope.script_scope.adopt_configured"
		helpers.assert_eq(world:order({ settings, cut }), { cut, settings }, "a cut restore is undone first (config-cut)")
		local locale, told = "core.i18n.engine.i18n.adopt_saved_locale", "updater.engine.config_backup.tell_undone"
		helpers.assert_eq(world:order({ told, locale }), { locale, told }, "and told in the language of the settings (config-cut)")
		helpers.assert_true(world:called("tap_hold.ui.tap_holds_status.register_capability"))
		helpers.assert_true(world:called("layouts.engine.registry.emulation.set_caps_lock_relay"))
		helpers.assert_true(world:called(KEYMAP .. ".start_layout_emulation"))
		local open = world:calls("diagnostics.ui.report_shortcut.start")[1][1]
		open()
		helpers.assert_true(world:called("diagnostics.ui.healthcheck.report.report_bug"))
		local shortcut = world:calls("core.ui.ui.window_toggle.set_shortcut")[1]
		helpers.assert_eq(shortcut[1], "hotstring_editor")
		helpers.assert_true(shortcut[2]
			== world.loaded["hotstrings.ui.hotstring_editor.opening"].open_from_shortcut)
		local control = world:calls("core.lifecycle.engine.driver_control.start")[1][1]
		helpers.assert_eq(control.pid, 1234)
		control.request_reload("asked", "abort")
		local owned = world:calls("core.lifecycle.engine.shutdown.termination_coordinator.request_reload_owned")[1]
		helpers.assert_eq(owned[1], "asked")
		helpers.assert_eq(owned[2], "abort")
	end)

	helpers.it("starts the clipboard history with the pause, and boots without it when it cannot start", function()
		local HISTORY = "clipboard.engine.history_owner"
		local world = World.booted()
		local options = world:calls(HISTORY .. ".start")[1][1]
		helpers.assert_true(options.paused == world.loaded["shortcuts.engine.script_control"].is_paused)
		world = World.booted({ modules = { [HISTORY] = { start = function() error("no pasteboard", 0) end } } })
		helpers.assert_true(world:called("menu.engine.ui_restore.restore"), "what follows still starts")
	end)

	helpers.it("watches the folders and ignores what it writes itself", function()
		local world = World.booted()
		local watched = world:calls(WATCHERS .. ".start")[1][1]
		helpers.assert_eq(watched.base_dir, helpers.driver_root())
		helpers.assert_eq(watched.hotstrings_dir, "/cfg/HotstringsDirPath/")
		helpers.assert_eq(watched.personal_hotstrings_dir, "/cfg/PersonalHotstringsDir")
		helpers.assert_eq(watched.personal_info_path, "/cfg/PersonalInfoTomlPath/")
		helpers.assert_eq(watched.self_written_files[1], "/cfg/ConfigTomlPath/")
		helpers.assert_eq(watched.self_written_files[2], "/cfg/TapHoldConfigPath/")
		helpers.assert_eq(watched.config_source.path, "/cfg/ConfigTomlPath/")
		helpers.assert_eq(watched.git_roots[1], helpers.driver_root())
		helpers.assert_eq(watched.git_roots[2], "/cfg/HotstringsDirPath")
		world.journal = {}
		watched.config_source.on_change()
		helpers.assert_eq(world:calls("settings.engine.preferences.preferences.note_source_event")[1][1],
			"/cfg/ConfigTomlPath/")
		helpers.assert_true(World.booted({ modules = { [WATCHERS] = { start = function() return true end } } }).ok)
	end)

	helpers.it("times the reload it follows against its budget", function()
		local world = World.booted({ modules = { ["core.lifecycle.engine.reload.guard"] = {
			take_started = function() return 497500 end,
			is_reloading = function() return false end,
		}, ["core.timing.engine.timings"] = { sec = function() return 1 end,
			ms = function(group, key) return group .. "." .. key end } } })
		helpers.assert_true(world:logged("info", "Reload completed in 2500 ms") ~= nil)
		local judged = world:calls(BUDGET .. ".judge")[1]
		helpers.assert_true(judged[1] == world.loaded["core.logger.engine.logger"])
		helpers.assert_eq(judged[3], "reload")
		helpers.assert_eq(judged[4], 2500)
		helpers.assert_eq(judged[5](), "budgets.driver_reload_ms")
		helpers.assert_true(world:position("core.lifecycle.engine.reload.guard.take_started")
			< world:position("core.lifecycle.engine.reload.guard.clear"))
	end)
end)

helpers.describe("reloads, field runs and notices", function()
	helpers.it("never judges a negative reload, and times nothing on a first start", function()
		local world = World.booted({ modules = { ["core.lifecycle.engine.reload.guard"] = {
			take_started = function() return 600000 end,
			is_reloading = function() return false end,
		} } })
		helpers.assert_eq(world:calls(BUDGET .. ".judge")[1][4], 0)
		local first = World.booted()
		helpers.assert_eq(first:called(BUDGET .. ".judge"), false)
		helpers.assert_eq(first:logged("info", "Reload completed"), nil)
	end)

	helpers.it("starts a field run for a developer clone or an admitted folder only", function()
		local function root(options)
			local world = World.booted(options)
			local started = world:calls(FIELD .. ".start")[1]
			return started and started[1].root, started and started[1].pid
		end
		helpers.assert_eq(root({}), nil)
		helpers.assert_eq(root({ env = { ERGOPTI_FIELD_RUN_ROOT = "" } }), nil)
		local admitted, pid = root({ env = { ERGOPTI_FIELD_RUN_ROOT = "/admitted" } })
		helpers.assert_eq(admitted, "/admitted")
		helpers.assert_eq(pid, 1234)
		helpers.assert_eq(root({ env = { ERGOPTI_FIELD_RUN_ROOT = "/admitted" }, modules = {
			["core.lifecycle.engine.dev_source"] = { root = function() return "/clone" end,
				is_active = function() return true end,
				payload_driver_dir = function() return "/p" end,
				payload_searcher = function() return function() end end },
		} }), "/clone")
	end)

	helpers.it("tells the user about a field report that was interrupted", function()
		helpers.assert_true(World.booted():called("diagnostics.ui.field_check.show_interrupted_run"))
		local world = World.booted({ modules = { ["diagnostics.ui.field_check"] = {
			show_interrupted_run = function() error("no view") end,
		} } })
		helpers.assert_contains(world:logged("error", "interrupted field report notice failed"), "no view")
		helpers.assert_true(world:logged("info", "boot SUCCESSFUL") ~= nil)
	end)

	helpers.it("announces the renamed app's leftover copy with the system's own ports", function()
		local ports
		local world = World.booted({ modules = { ["updater.engine.relocation_leftover"] = {
			announce = function(given) ports = given end,
		} } })
		helpers.assert_eq(ports.getenv("HOME"), "/Users/probe")
		helpers.assert_true(ports.i18n == world.loaded["core.i18n.engine.i18n"])
		world.notifications = {}
		ports.notify("title", "body", "kind")
		helpers.assert_eq(world.notifications[1].title, "title")
		helpers.assert_eq(world.notifications[1].body, "body")
		helpers.assert_eq(world.notifications[1].kind, "kind")
	end)
end)

helpers.describe("the boot log", function()
	helpers.it("closes every boot stage it announces under the same name", function()
		local events = {}
		World.booted({ modules = { ["core.logger.engine.boot_profiler"] = {
			stage = function(name) events[#events + 1] = { "stage", name } end,
			mark = function(name) events[#events + 1] = { "mark", name } end,
		} } })
		local open
		local closed = 0
		for _, event in ipairs(events) do
			if event[1] == "stage" then
				helpers.assert_eq(open, nil, "a stage is closed before the next: " .. event[2])
				open = event[2]
			else
				helpers.assert_eq(event[2], open)
				open = nil
				closed = closed + 1
			end
		end
		helpers.assert_eq(open, nil, "the last stage is closed")
		helpers.assert_true(closed >= 15)
	end)
end)
