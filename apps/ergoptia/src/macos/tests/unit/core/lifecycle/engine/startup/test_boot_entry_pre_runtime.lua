--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_pre_runtime.lua

--- ==============================================================================
--- MODULE: Pre-runtime Boot Refusal Tests
--- DESCRIPTION:
--- A dependency that refuses before the input owners exist ends the process:
--- what is reported to the launcher, what is shown without one, what is stopped
--- first, and that nothing is armed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local FATAL = "diagnostics.adapters.boot_fatal"
local LOGGER = "core.logger.engine.logger"
local PATHS = "settings.engine.paths"
local SCHEDULER = "core.events.timer_scheduler"

--- One refusal per stage the entry point names, with the text the user reads.
local REFUSALS = {
	{ name = "the config paths refuse", stage = "config_paths", message = "dialog.fatal_error.cannot_start",
		detail = "Config-path initialization did not commit",
		modules = { [PATHS] = { init = function() return false end } } },
	{ name = "the launcher authority is absent", stage = "native_logger_environment",
		message = "startup.native_logger_unavailable", detail = "launch the full driver through",
		modules = { [LOGGER] = { classify_async_sink_boot_environment = function() return "standalone" end } },
		stops_logger = true },
	{ name = "the launcher authority is partial", stage = "native_logger_environment",
		message = "startup.native_logger_unavailable", detail = "partial authority",
		modules = { [LOGGER] = { classify_async_sink_boot_environment = function()
			return "invalid", "partial authority"
		end } }, stops_logger = true },
	{ name = "the log transport refuses", stage = "native_logger_transport",
		message = "startup.native_logger_unavailable", detail = "socket refused",
		modules = { [LOGGER] = { start_async_sink = function() return false, "socket refused" end } },
		stops_logger = true },
	{ name = "no factory-reset journal owner exists", stage = "factory_reset_recovery",
		message = "dialog.fatal_error.cannot_start", detail = "journal unreadable", stops_logger = true,
		modules = { ["settings.engine.factory_reset_journal"] = {
			create = function() return nil, "journal unreadable" end,
		} } },
	{ name = "the factory-reset journal does not reconcile", stage = "factory_reset_recovery",
		message = "dialog.fatal_error.cannot_start", detail = "reconciliation refused", stops_logger = true,
		modules = { ["settings.engine.factory_reset_journal"] = {
			create = function() return { reconcile = function() return false end } end,
		} } },
}

helpers.describe("boot entry: pre-runtime refusals", function()
	for _, case in ipairs(REFUSALS) do
		helpers.it("ends the process and tells the launcher when " .. case.name, function()
			local world = World.booted({ modules = case.modules })
			helpers.assert_eq(#world.exits, 1)
			helpers.assert_eq(world.exits[1], 1)
			local report = world:calls(FATAL .. ".report")[1]
			helpers.assert_eq(report[1], case.stage)
			helpers.assert_contains(report[2], case.detail)
			helpers.assert_eq(report[3], "i18n:" .. case.message)
			helpers.assert_eq(#world.dialogs, 0, "the launcher owns the alert")
			helpers.assert_eq(world:called("shortcuts.engine.start"), false)
			helpers.assert_eq(world:called("menu.ui.start"), false)
			helpers.assert_eq(world:called("keyboard.engine.init"), false)
			helpers.assert_eq(world:called(LOGGER .. ".stop_async_sink"), case.stops_logger == true)
			helpers.assert_true(world:position(SCHEDULER .. ".cancelAll") < world:position("os.exit"),
				"timers stop before the process ends")
		end)
	end

	helpers.it("shows its own blocking dialog only when no launcher received the report", function()
		local world = World.booted({ launcher_listens = false,
			modules = { [PATHS] = { init = function() return false end } } })
		helpers.assert_eq(#world.dialogs, 1)
		helpers.assert_eq(world.dialogs[1].title, "i18n:launcher.fatal.title")
		helpers.assert_eq(world.dialogs[1].text, "i18n:dialog.fatal_error.cannot_start\n\nconfig_paths")
		helpers.assert_eq(world.dialogs[1].button, "i18n:launcher.fatal.quit")
		helpers.assert_true(world:position("hs.dialog.blockAlert") < world:position("os.exit"))
		helpers.assert_true(world:position(SCHEDULER .. ".cancelAll") < world:position("hs.dialog.blockAlert"),
			"producers stop before a modal keeps the run loop turning")
	end)

	helpers.it("logs a fallback dialog that cannot be shown and still exits", function()
		local world = World.booted({ launcher_listens = false,
			modules = { [PATHS] = { init = function() return false end } },
			hs = { dialog = { blockAlert = function() error("no window server") end } } })
		helpers.assert_true(world:logged("error", "Standalone fatal dialog could not be shown") ~= nil)
		helpers.assert_eq(world.exits[1], 1)
	end)

	helpers.it("stops the ledger bridge an earlier module already loaded", function()
		local world = World.booted({ modules = { [PATHS] = { init = function() return false end } },
			preload = { ["metrics.adapters.kc_bridge"] = { stop = function() return true end } } })
		helpers.assert_eq(world.preload_calls["metrics.adapters.kc_bridge.stop"], 1)
		helpers.assert_eq(world:logged("error", "could not stop every producer"), nil)
	end)

	helpers.it("reports a producer that will not stop, and exits all the same", function()
		local cases = {
			{ modules = { [SCHEDULER] = { cancelAll = function() return false end } },
				expected = "a native timer refused to stop" },
			{ preload = { ["metrics.adapters.kc_bridge"] = { stop = function() return false end } },
				expected = "the KC ledger bridge did not stop" },
		}
		for _, case in ipairs(cases) do
			local modules = case.modules or {}
			modules[PATHS] = { init = function() return false end }
			local world = World.booted({ modules = modules, preload = case.preload })
			helpers.assert_true(world:logged("error", case.expected) ~= nil, case.expected)
			helpers.assert_eq(world.exits[1], 1)
		end
	end)

	helpers.it("reports an early owner that does not settle before the exit", function()
		local world = World.booted({ modules = {
			[LOGGER] = { start_async_sink = function() return false, "refused" end,
				stop_async_sink = function() return false end },
		} })
		helpers.assert_true(world:logged("error", "cleanup did not settle before fatal exit") ~= nil)
		helpers.assert_eq(world.exits[1], 1)
	end)
end)
