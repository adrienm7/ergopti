--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_quiet_success.lua

--- ==============================================================================
--- MODULE: Boot Success Is Not Reported As A Failure
--- DESCRIPTION:
--- What worked must not leave a failure line: such a line opens the error window
--- and sends a reader of the log after a fault that never happened.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local ADMISSION = "core.lifecycle.engine.reload.instance_admission"
local FATAL = "diagnostics.adapters.boot_fatal"
local I18N = "core.i18n.engine.i18n"
local JOURNAL = "settings.engine.factory_reset_journal"
local LOGGER = "core.logger.engine.logger"
local PATHS = "settings.engine.paths"

local function refuses_paths(extra)
	local options = { modules = { [PATHS] = { init = function() return false end } } }
	for key, value in pairs(extra or {}) do options[key] = value end
	return options
end

helpers.describe("a step that worked", function()
	helpers.it("says nothing after a refused instance stopped its timers and showed its dialog", function()
		local world = World.booted({ modules = { [ADMISSION] = {
			decide = function() return "stray" end,
			may_exit_process = function() return false end,
			shows_dialog = function() return true end,
		} } })
		helpers.assert_eq(#world.dialogs, 1)
		helpers.assert_nil(world:logged("error", ""))
	end)

	helpers.it("says nothing after the reload was announced", function()
		local world = World.booted()
		world.logs = {}
		world.env.hs.reload()
		helpers.assert_eq(#world.notifications, 1)
		helpers.assert_nil(world:logged("warn", ""))
	end)

	helpers.it("says nothing after its own fatal dialog, nor for an owner it never had", function()
		local world = World.booted(refuses_paths({ launcher_listens = false }))
		helpers.assert_eq(#world.dialogs, 1)
		helpers.assert_nil(world:logged("error", ""))
	end)

	helpers.it("says nothing after an early owner was released before the exit", function()
		local world = World.booted({ modules = { [LOGGER] = {
			start_async_sink = function() return false, "refused" end,
		} } })
		helpers.assert_eq(world.exits[1], 1)
		helpers.assert_nil(world:logged("error", "cleanup did not settle"))
	end)

	helpers.it("says nothing after the crash report was offered", function()
		local world = World.booted()
		world.env.ergopti_report_crash("boom")
		helpers.assert_nil(world:logged("error", ""))
	end)

	helpers.it("says nothing after the Accessibility steps were shown", function()
		local world = World.booted({ modules = { ["onboarding.adapters.accessibility_permission"] = {
			is_trusted = function() return false end } } })
		helpers.assert_true(world:called("onboarding.engine.accessibility_wait.start"))
		helpers.assert_nil(world:logged("error", "Accessibility steps could not be shown"))
	end)

	helpers.it("says nothing after the missing AI runtime was announced", function()
		local world = World.booted({ modules = { ["ai.engine"] = { DEFAULT_STATE = { llm_enabled = true } },
			["ai.engine.bootstrap.boot_cleanup"] = { run_selective_cleanup = function(done)
				done(true)
				return true
			end } } })
		helpers.assert_true(world:called("ai.ui.menu.runtime_install_offer.notify_if_missing"))
		helpers.assert_nil(world:logged("error", "Missing AI runtime notice failed"))
	end)
end)

helpers.describe("a step that failed", function()
	helpers.it("prints why the bootstrap stops when the log may not say it", function()
		local world = World.booted({ modules = { [LOGGER] = {
			initialize_privacy = function() error("bad policy") end,
		} } })
		helpers.assert_eq(world:calls("print")[1][1],
			"[logger] Privacy initialization refused; bootstrap not continued.")
	end)

	helpers.it("says an early owner that raised did not settle", function()
		local world = World.booted({ modules = { [LOGGER] = {
			start_async_sink = function() return false, "refused" end,
			stop_async_sink = function() error("socket gone") end,
		} } })
		helpers.assert_contains(world:logged("error", "cleanup did not settle"), "socket gone")
	end)

	helpers.it("names the factory reset whose journal has no owner and gives no reason", function()
		local world = World.booted({ modules = { [JOURNAL] = {
			path_for = function(path) return path .. ".reset" end,
			create = function(path)
				helpers.assert_eq(path, "/cfg/ConfigTomlPath/.reset")
				return nil
			end,
		} } })
		local detail = world:calls(FATAL .. ".report")[1][2]
		helpers.assert_contains(detail, "Factory-reset recovery did not settle before configuration load: ")
		helpers.assert_contains(detail, "factory-reset journal owner unavailable")
	end)

	helpers.it("says the lease controller did not load, and boots on", function()
		local world = World.booted({ refuse = { ["keyboard.adapters.karabiner.lease_controller"] = true } })
		helpers.assert_true(world:logged("error",
			"Exact Karabiner lease controller failed to load — remapping remains fail-closed.") ~= nil)
		helpers.assert_true(world:called("menu.ui.start"))
		helpers.assert_nil(World.booted():logged("error", "lease controller failed to load"))
	end)

	helpers.it("says the launcher guard raised, and why", function()
		local world = World.booted({ env = { ERGOPTI_LAUNCHER_PID = false }, modules = {
			["core.lifecycle.engine.launcher_guard"] = { init = function() error("no pid") end } } })
		helpers.assert_contains(world:logged("error", "liveness guard initialization threw"), "no pid")
	end)

	helpers.it("says the file watchers did not start, and ends the driver", function()
		local world = World.booted({ modules = { ["core.fs.engine.file_watchers"] = {
			start = function() return false end } } })
		helpers.assert_true(world:logged("error", "Auto-reload file-watcher startup did not commit.") ~= nil)
		helpers.assert_eq(world:calls("core.lifecycle.engine.shutdown.termination_coordinator.request_exit")[1][2], 70)
	end)
end)

helpers.describe("a module that loads as something else", function()
	helpers.it("is no launcher guard, which the log says before anything uses it", function()
		local world = World.boot({ preload_raw = { ["core.lifecycle.engine.launcher_guard"] = true },
			env = { ERGOPTI_LAUNCHER_PID = false } })
		helpers.assert_true(world:logged("error", "Swift launcher liveness guard failed to load") ~= nil)
	end)

	helpers.it("is no launcher guard without its start, and costs only the guard", function()
		local world = World.booted({ env = { ERGOPTI_LAUNCHER_PID = false },
			modules = { ["core.lifecycle.engine.launcher_guard"] = { init = World.ABSENT } } })
		helpers.assert_true(world:logged("error", "Swift launcher liveness guard failed to load") ~= nil)
		helpers.assert_nil(world:logged("error", "initialization threw"))
		helpers.assert_true(world:called("menu.ui.start"))
	end)

	helpers.it("is no first-run guard, so nothing is armed without consent", function()
		local world = World.booted({ preload_raw = { ["onboarding.ui"] = true } })
		helpers.assert_true(world:logged("error", "aborting boot to avoid arming input modules") ~= nil)
		helpers.assert_eq(world:called("shortcuts.engine.start"), false)
	end)
end)

helpers.describe("the locale of an early refusal", function()
	helpers.it("follows the language the texts are read in", function()
		local injected
		local world = World.booted({ modules = {
			[ADMISSION] = {
				decide = function() return "stray" end,
				may_exit_process = function() return false end,
				shows_dialog = function() return true end,
			},
			[I18N] = { set_locale_injector = function(fn) injected = fn end },
		} })
		injected("fr")
		helpers.assert_eq(world:calls("core.i18n.engine.locale.set_locale")[1][1], "fr")
	end)
end)
