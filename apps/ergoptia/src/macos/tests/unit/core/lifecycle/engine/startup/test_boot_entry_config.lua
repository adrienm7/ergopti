--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_config.lua

--- ==============================================================================
--- MODULE: Boot Configuration Migration Tests
--- DESCRIPTION:
--- config.toml is versioned before anything reads or writes it: what the boot
--- hands the migration, and what the user is told when it cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local MIGRATE = "settings.engine.migration.migrate"
local WRITER = "core.text.engine.toml_codec.writer"
local TAP_HOLD = "tap_hold.engine.file"
local REGISTRY = "settings.engine.registry_cache"
local NOTIFY = "core.ui.engine.notifications"
local CONFIG = "/cfg/ConfigTomlPath/"
local TAP_HOLD_PATH = "/cfg/TapHoldConfigPath/"

--- Boots with the migration answering as given, keeping what it was handed.
local function boot(migrate, options)
	options = options or {}
	local seen = {}
	local fields = {
		REGISTRY_PATH = "settings/data/migrations.toml",
		load_context = function(...)
			seen.load = table.pack(...)
			return "context", nil
		end,
		boot = function(ports)
			seen.ports = ports
			return "outcome"
		end,
		read_only_notice_key = function(outcome)
			seen.outcome = outcome
			return nil
		end,
	}
	for key, value in pairs(migrate or {}) do fields[key] = value end
	local modules = options.modules or {}
	modules[MIGRATE] = fields
	return World.booted({ modules = modules, refuse = options.refuse, env = options.env }), seen
end

helpers.describe("configuration migration", function()
	helpers.it("migrates config.toml before the first-run guard reads it", function()
		local world = boot()
		helpers.assert_true(world:position(MIGRATE .. ".boot") < world:position("onboarding.ui.should_run"))
		helpers.assert_true(world:position(WRITER .. ".set_sparse_defaults") < world:position(MIGRATE .. ".boot"))
	end)

	helpers.it("hands the migration the files, the registry and the parsed cache", function()
		local world, seen = boot()
		helpers.assert_eq(seen.load[1], "/shared/shortcuts/data/actions/modifier_chords.json")
		helpers.assert_true(seen.load[2] == world.loaded["_generated.action_catalogue"])
		helpers.assert_true(seen.load[3] == world.loaded["core.fs.adapters.file_system"])
		local ports = seen.ports
		helpers.assert_eq(ports.context, "context")
		helpers.assert_eq(ports.context_error, nil)
		helpers.assert_eq(ports.path, CONFIG)
		helpers.assert_eq(ports.driver, "hs")
		helpers.assert_eq(ports.registry_path, "/shared/settings/data/migrations.toml")
		helpers.assert_true(ports.registry_loader == world.loaded[REGISTRY].load_registry)
		helpers.assert_eq(ports.companions["tap_hold.toml"], TAP_HOLD_PATH)
		helpers.assert_eq(seen.outcome, "outcome")
		helpers.assert_eq(world:calls(REGISTRY .. ".init")[1][1].cache_path,
			"/Users/probe/Library/Caches/Probe/config_registry/migrations.cache")
		local sparse = world:calls(WRITER .. ".set_sparse_defaults")[1]
		helpers.assert_eq(sparse[1], CONFIG)
		helpers.assert_true(sparse[2] == world.loaded["menu.engine.manifest_reader"])
		helpers.assert_eq(world:calls(TAP_HOLD .. ".import_legacy")[1][1], TAP_HOLD_PATH)
		helpers.assert_eq(#world.notifications, 0)
		helpers.assert_eq(world:logged("error", ""), nil)
	end)

	helpers.it("parses the registry without its cache when there is no home", function()
		local world, seen = boot(nil, { env = { HOME = "" } })
		helpers.assert_eq(seen.ports.registry_loader, nil)
		helpers.assert_true(world:logged("warn", "parsed without its cache") ~= nil)
	end)

	helpers.it("hands over why the action catalogue could not be loaded", function()
		local world, seen = boot(nil, { refuse = { ["_generated.action_catalogue"] = true } })
		helpers.assert_eq(seen.load, nil)
		helpers.assert_eq(seen.ports.context, nil)
		helpers.assert_contains(seen.ports.context_error, "action catalogue could not be loaded")
		helpers.assert_contains(seen.ports.context_error, "refused to load")
		helpers.assert_true(world.ok)
	end)
end)

helpers.describe("what the migration cannot do", function()
	helpers.it("logs a tap_hold.toml that is not beside config.toml", function()
		local world = boot(nil, { modules = { [TAP_HOLD] = {
			config_toml_path_for = function() return "/elsewhere/config.toml" end,
		} } })
		helpers.assert_true(world:logged("error",
			"'" .. TAP_HOLD_PATH .. "' is not beside config.toml '" .. CONFIG .. "'") ~= nil)
	end)

	helpers.it("logs old remap settings it could not carry over", function()
		local world = boot(nil, { modules = { [TAP_HOLD] = {
			config_toml_path_for = function() return CONFIG end,
			import_legacy = function() return false, "unreadable" end,
		} } })
		helpers.assert_true(world:logged("error", "before the config migration (unreadable)") ~= nil)
	end)

	helpers.it("tells the user a newer configuration stays read only", function()
		local world = boot({ read_only_notice_key = function() return "config.newer" end })
		helpers.assert_eq(world.notifications[1].title, "i18n:config.newer")
		helpers.assert_eq(world.notifications[1].kind, "warning")
		helpers.assert_eq(world:logged("error", "newer-configuration notice"), nil)
		local mute = boot({ read_only_notice_key = function() return "config.newer" end },
			{ modules = { [NOTIFY] = { notify = function() return false, "no center" end } } })
		helpers.assert_true(mute:logged("error", "notice was not shown: no center") ~= nil)
	end)

	helpers.it("tells the user about two settings that differ only by case", function()
		local world = boot()
		local report = world:calls(WRITER .. ".set_case_twin_reporter")[1][1]
		world.notifications = {}
		report("twins")
		helpers.assert_eq(world.notifications[1].title, "i18n:paths_editor.save_failed_title")
		helpers.assert_eq(world.notifications[1].body, "twins")
		helpers.assert_eq(world.notifications[1].kind, "error")
		local forget = function() end
		world:calls(WRITER .. ".set_case_twin_reporter")[1][2](forget)
		local armed = world:calls("core.events.timer_scheduler.after")
		helpers.assert_eq(armed[#armed][1], 0)
		helpers.assert_true(armed[#armed][2] == forget, "the notice ends with the callback that was refused")
		local mute = boot(nil, { modules = { [NOTIFY] = { notify = function() return false, "no center" end } } })
		local ok, err = pcall(mute:calls(WRITER .. ".set_case_twin_reporter")[1][1], "twins")
		helpers.assert_eq(ok, false, "a notice the user cannot see must not count as told")
		helpers.assert_contains(tostring(err), "no center")
	end)
end)

helpers.describe("publication admission", function()
	helpers.it("asks the hotstring owner before the coordinator ends the session", function()
		local world = World.booted({ modules = { ["hotstrings.engine.catalogue.config"] = {
			capture_terminal_admission = function() return "admission" end,
		} } })
		helpers.assert_eq(world.coordinator.capture_publication_admission(), "admission")
	end)

	helpers.it("gives the coordinator the exit, the reload and the deadlines", function()
		local world = World.booted({ modules = { ["core.timing.engine.timings"] = {
			sec = function(group, key) return group .. "." .. key end,
			ms = function() return 100 end,
		} } })
		local ports = world.coordinator
		helpers.assert_eq(ports.user_exit_deadline_seconds, "ui.user_quit_deadline_ms")
		helpers.assert_eq(ports.reload_deadline_seconds, "ui.reload_deadline_ms")
		helpers.assert_eq(ports.fatal_exit_code, 70)
		ports.exit(3)
		ports.fatal_exit(4)
		helpers.assert_eq(world.exits[1], 3)
		helpers.assert_eq(world.exits[2], 4)
		world.journal = {}
		ports.reload("x")
		helpers.assert_eq(world:calls("hs.reload")[1][1], "x", "the native reload, not the wrapper")
		ports.schedule(9, function() end)
		helpers.assert_eq(world:calls("hs.timer.doAfter")[1][1], 9)
		ports.drain_input("cb")
		helpers.assert_eq(world:calls("platform.input.synthetic_input.when_idle")[1][1], "cb")
		ports.report_update_quit("why")
		helpers.assert_eq(world:calls("updater.engine.boot_ready.report_quit")[1][1], "why")
		helpers.assert_true(ports.begin_drain == world.loaded["core.logger.engine.logger"].begin_async_sink_shutdown)
		helpers.assert_true(ports.record_stage
			== world.loaded["diagnostics.adapters.reload_breadcrumb"].record)
	end)

	helpers.it("marks and clears the reload sentinel only when it holds", function()
		local reloading = false
		local world = World.booted({ modules = { ["core.lifecycle.engine.reload.guard"] = {
			take_started = function() return nil end,
			is_reloading = function() return reloading end,
		} } })
		world.journal = {}
		helpers.assert_eq(world.coordinator.mark_reload(true), false)
		helpers.assert_eq(world:calls("core.lifecycle.engine.reload.pause_handoff.publish")[1][1], true)
		helpers.assert_eq(world:calls("core.lifecycle.engine.reload.guard.mark_started")[1][1], 500000)
		reloading = true
		helpers.assert_eq(world.coordinator.mark_reload(), true)
		helpers.assert_eq(world.coordinator.clear_reload(), false)
		helpers.assert_true(world:called("core.lifecycle.engine.reload.pause_handoff.retract"))
		reloading = false
		helpers.assert_eq(world.coordinator.clear_reload(), true)
		helpers.assert_true(world:called("core.lifecycle.engine.reload.guard.clear_silent"))
	end)
end)
