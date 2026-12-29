--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_runtime_failure.lua

--- ==============================================================================
--- MODULE: Runtime Dependency Failure Tests
--- DESCRIPTION:
--- A dependency the running driver cannot do without ends it: the report the
--- user's launcher receives, the bounded deadline armed before the controlled
--- exit, and the forced exit when the coordinator cannot take the request.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local FATAL = "diagnostics.adapters.boot_fatal"
local COORDINATOR = "core.lifecycle.engine.shutdown.termination_coordinator"
local GUARD = "core.lifecycle.engine.launcher_guard"
local LOGGER = "core.logger.engine.logger"

--- The first controlled exit request of a boot.
local function exit_request(world)
	return world:calls(COORDINATOR .. ".request_exit")[1]
end

--- A launcher guard that keeps the loss callback it was given.
local function capturing_guard(holder)
	return { init = function(on_loss)
		holder.lose = on_loss
		return true
	end, watch_quit_request = function() return true end }
end

helpers.describe("launcher loss", function()
	helpers.it("reports a running driver as a runtime stop, naming today's logs", function()
		local holder = {}
		local world = World.booted({ modules = { [GUARD] = capturing_guard(holder) } })
		world.journal = {}
		holder.lose("pipe closed")
		local report = world:calls(FATAL .. ".report_runtime")[1]
		helpers.assert_eq(report[1], "launcher_liveness")
		helpers.assert_eq(report[2], "pipe closed")
		helpers.assert_eq(report[3], "i18n:startup.runtime_stopped")
		helpers.assert_eq(report[4][1], "/Users/probe/Logs/today.log")
		helpers.assert_eq(report[4][2], "/Users/probe/Logs/today-errors.log")
		helpers.assert_eq(world:called(FATAL .. ".report"), false)
		local request = exit_request(world)
		helpers.assert_eq(request[1], "runtime_failure_launcher_liveness_pipe closed")
		helpers.assert_eq(request[2], 70)
		helpers.assert_true(world:position("hs.timer.doAfter") < world:position(COORDINATOR .. ".request_exit"),
			"the deadline is armed before the request that may never settle")
		helpers.assert_eq(world:calls("hs.timer.doAfter")[1][1], 0.25)
		helpers.assert_eq(#world.exits, 0, "the coordinator owns an accepted exit")
		helpers.assert_true(world:logged("error", "launcher_liveness: pipe closed") ~= nil)
		helpers.assert_eq(world:logged("error", "was not accepted"), nil)
	end)

	helpers.it("forces the exit at the deadline, or at once when the request is refused", function()
		local holder = {}
		local world = World.booted({ modules = { [GUARD] = capturing_guard(holder) } })
		holder.lose("gone")
		world.native_timers[#world.native_timers].fn()
		helpers.assert_eq(world.exits[1], 70)

		holder = {}
		world = World.booted({ modules = { [GUARD] = capturing_guard(holder),
			[COORDINATOR] = { request_exit = function() return false end,
				init = function() return true end } } })
		holder.lose("gone")
		helpers.assert_eq(world.exits[1], 70)
		helpers.assert_true(world:logged("error", "controlled exit was not accepted") ~= nil)
	end)

	helpers.it("answers the first loss only", function()
		local holder = {}
		local world = World.booted({ modules = { [GUARD] = capturing_guard(holder) } })
		world.journal = {}
		holder.lose("first")
		holder.lose("second")
		helpers.assert_eq(#world:calls(FATAL .. ".report_runtime"), 1)
		helpers.assert_eq(#world:calls(COORDINATOR .. ".request_exit"), 1)
	end)

	helpers.it("names what it was not told", function()
		local holder = {}
		local world = World.booted({ modules = { [GUARD] = capturing_guard(holder) } })
		holder.lose(nil)
		helpers.assert_eq(exit_request(world)[1], "runtime_failure_launcher_liveness_unknown_failure")
	end)
end)

helpers.describe("launcher guard that cannot start", function()
	for _, case in ipairs({
		{ name = "does not load", options = { refuse = { [GUARD] = true } },
			reason = "launcher_guard_unavailable" },
		{ name = "has no init", options = { modules = { [GUARD] = { init = World.ABSENT } } },
			reason = "launcher_guard_unavailable" },
		{ name = "raises", options = { modules = { [GUARD] = { init = function() error("no pid") end } } },
			reason = "launcher_guard_init_failed" },
		{ name = "rejects", options = { modules = { [GUARD] = { init = function() return false end } } },
			reason = "launcher_guard_init_rejected" },
	}) do
		helpers.it("ends a launched driver when the guard " .. case.name, function()
			local world = World.booted(case.options)
			local report = world:calls(FATAL .. ".report")[1]
			helpers.assert_eq(report[1], "Config-dependent module requires", "the stage that was running")
			helpers.assert_eq(report[2], case.reason)
			helpers.assert_eq(report[3], "i18n:dialog.fatal_error.cannot_start")
			helpers.assert_eq(world.exits[1], 70, "no coordinator yet: the fallback exits")
		end)

		helpers.it("boots on without a launcher when the guard " .. case.name, function()
			local options = { env = { ERGOPTI_LAUNCHER_PID = false }, modules = {}, refuse = case.options.refuse }
			for key, value in pairs(case.options.modules or {}) do options.modules[key] = value end
			local world = World.booted(options)
			helpers.assert_eq(world:called(FATAL .. ".report"), false)
			helpers.assert_eq(#world.exits, 0)
			helpers.assert_true(world:called("menu.ui.start"))
		end)
	end

	helpers.it("treats an empty launcher pid as no launcher", function()
		local world = World.booted({ env = { ERGOPTI_LAUNCHER_PID = "" },
			refuse = { [GUARD] = true } })
		helpers.assert_eq(#world.exits, 0)
		helpers.assert_true(world:logged("error", "guard failed to load") ~= nil)
	end)
end)

helpers.describe("the other runtime dependencies", function()
	helpers.it("ends the driver when the log transport fails after boot", function()
		local world = World.booted()
		world.journal = {}
		world.sink_failure("queue exhausted")
		helpers.assert_eq(exit_request(world)[1], "runtime_failure_native_logger_queue exhausted")
	end)

	helpers.it("ends the driver when the transport failure handler is refused", function()
		local world = World.booted({ modules = { [LOGGER] = {
			set_async_sink_failure_handler = function() return false, "slot taken" end,
		} } })
		helpers.assert_eq(exit_request(world)[1], "runtime_failure_native_logger_handler_slot taken")
	end)

	helpers.it("ends the driver rather than arm input when the first-run guard cannot load", function()
		local world = World.booted({ refuse = { ["onboarding.ui"] = true } })
		helpers.assert_eq(exit_request(world)[1], "runtime_failure_onboarding_module_load_failed")
		helpers.assert_true(world:logged("error", "aborting boot to avoid arming input modules") ~= nil)
		helpers.assert_eq(world:called("shortcuts.engine.start"), false)
		helpers.assert_eq(world:called("menu.ui.start"), false)
	end)

	helpers.it("ends the driver when macOS will not say whether it is trusted", function()
		local calls = 0
		local world = World.booted({ modules = { ["onboarding.adapters.accessibility_permission"] = {
			is_trusted = function()
				calls = calls + 1
				if calls == 1 then return true end
				return nil, "no API"
			end,
		} } })
		helpers.assert_eq(exit_request(world)[1],
			"runtime_failure_accessibility_Accessibility state query failed: no API")
		helpers.assert_eq(world:calls(FATAL .. ".report")[1][3], "i18n:startup.accessibility_required")
		helpers.assert_eq(world:called("shortcuts.engine.start"), false)
	end)

	for _, case in ipairs({
		{ name = "raises", init = function() error("no ports") end, said = "no ports" },
		{ name = "refuses", init = function() return false end, said = "false" },
	}) do
		helpers.it("disables remapping and never claims success when the coordinator " .. case.name, function()
			local world = World.booted({ modules = { [COORDINATOR] = { init = case.init } } })
			local line = world:logged("error", "Controlled termination coordinator unavailable")
			helpers.assert_contains(line, case.said)
			helpers.assert_eq(world:called("keyboard.engine.init"), false)
			helpers.assert_eq(world:logged("info", "boot SUCCESSFUL"), nil)
			helpers.assert_eq(world.exits[1], 70)
		end)
	end

	helpers.it("names a remap engine that cannot load, and never claims success", function()
		local world = World.booted({ refuse = { ["keyboard.engine"] = true } })
		local line = world:logged("error", "keyboard.engine failed to load")
		helpers.assert_contains(line, "refused to load")
		helpers.assert_eq(world:logged("info", "boot SUCCESSFUL"), nil)
		helpers.assert_eq(world:calls(COORDINATOR .. ".request_exit")[1][2], 70)
	end)
end)
