--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_globals.lua

--- ==============================================================================
--- MODULE: Boot Global Wrapper Tests
--- DESCRIPTION:
--- What the entry point wraps for the rest of the session: Hammerspoon's noisy
--- loggers, its notifications, its reload, the crash reporter and the log
--- handlers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local COORDINATOR = "core.lifecycle.engine.shutdown.termination_coordinator"

local function booted(options)
	local world = World.booted(options)
	world.journal, world.logs, world.notifications = {}, {}, {}
	return world
end

helpers.describe("noisy Hammerspoon loggers", function()
	helpers.it("lowers the hotkey and window filter loggers to warnings only", function()
		local world = booted()
		world.env.hs.logger.new("hotkey", "debug")
		world.env.hs.logger.new("window.filter", "info")
		world.env.hs.logger.new("mine", "debug")
		local made = world:calls("hs.logger.new")
		helpers.assert_eq(made[1][2], "warning")
		helpers.assert_eq(made[2][2], "warning")
		helpers.assert_eq(made[3][2], "debug")
	end)
end)

helpers.describe("notification logging", function()
	helpers.it("logs a notification by size, never by its text", function()
		local world = booted()
		local made = world.env.hs.notify.new({ title = "secret", informativeText = "typed words" })
		helpers.assert_true(made ~= nil, "the native notification is still returned")
		helpers.assert_eq(world:calls("hs.notify.new")[1][1].title, "secret")
		helpers.assert_true(world:logged("info", "title 6 byte(s), body 11 byte(s)") ~= nil)
		helpers.assert_eq(world:logged("info", "secret"), nil)
		helpers.assert_eq(world:logged("info", "typed words"), nil)
	end)

	helpers.it("says nothing about a notification without text or options", function()
		local world = booted()
		world.env.hs.notify.new({})
		world.env.hs.notify.new(function() end)
		helpers.assert_eq(#world:calls("hs.notify.new"), 2)
		helpers.assert_eq(world:logged("info", "User notification created"), nil)
	end)

	helpers.it("logs a notification that has only a title or only a body", function()
		local world = booted()
		world.env.hs.notify.new({ title = "abc" })
		world.env.hs.notify.new({ informativeText = "de" })
		helpers.assert_true(world:logged("info", "title 3 byte(s), body 0 byte(s)") ~= nil)
		helpers.assert_true(world:logged("info", "title 0 byte(s), body 2 byte(s)") ~= nil)
	end)

	helpers.it("leaves notifications that are already wrapped alone", function()
		local native = function() return "native" end
		local world = booted({ hs = { notify = { new = native, __ergopti_info_wrapped = true } } })
		helpers.assert_true(world.env.hs.notify.new == native)
		helpers.assert_true(booted().env.hs.notify.__ergopti_info_wrapped)
	end)

	helpers.it("boots without a notification port", function()
		helpers.assert_true(World.booted({ hs = { notify = {} } }).ok)
	end)
end)

helpers.describe("reload", function()
	helpers.it("announces the reload and hands it to the coordinator", function()
		local world = booted()
		world.env.hs.reload("why")
		helpers.assert_eq(world.notifications[1].title, "i18n:menu.reloading")
		helpers.assert_eq(world.notifications[1].kind, "info")
		local request = world:calls(COORDINATOR .. ".request_reload")[1]
		helpers.assert_eq(request[1], "hammerspoon_reload")
		helpers.assert_eq(request[2], "why")
		helpers.assert_eq(world:called("hs.reload"), false)
	end)

	helpers.it("reloads natively while no coordinator owns the session", function()
		for _, initialized in ipairs({ function() return false end, World.ABSENT }) do
			local world = booted({ modules = { [COORDINATOR] = { is_initialized = initialized,
				init = function() return true end } } })
			world.env.hs.reload("why")
			helpers.assert_eq(world:calls("hs.reload")[1][1], "why")
			helpers.assert_eq(world:called(COORDINATOR .. ".request_reload"), false)
			helpers.assert_eq(#world.notifications, 0)
		end
	end)

	helpers.it("still reloads when the announcement fails", function()
		local world = booted({ modules = { ["core.ui.engine.notifications"] = {
			notify = function() error("no center") end,
		} } })
		world.env.hs.reload()
		helpers.assert_true(world:logged("warn", "Reload notification failed") ~= nil)
		helpers.assert_true(world:called(COORDINATOR .. ".request_reload"))
	end)
end)

helpers.describe("crash reports and error window", function()
	local CRASH = "diagnostics.engine.reports.crash_reporter"

	helpers.it("offers the report of a crash to the user", function()
		local world = booted()
		world.env.ergopti_report_crash("boom", "ctx")
		helpers.assert_eq(world:calls(CRASH .. ".report")[1][1], "boom")
		helpers.assert_eq(world:calls(CRASH .. ".report")[1][2], "ctx")
		helpers.assert_eq(world:calls(CRASH .. ".prompt_user")[1][1].err, "boom")
	end)

	helpers.it("logs a reporter that fails", function()
		local world = booted({ modules = { [CRASH] = { report = function() error("no disk") end } } })
		world.env.ergopti_report_crash("boom")
		helpers.assert_true(world:logged("error", "Crash reporter itself failed") ~= nil)
	end)

	helpers.it("sends logged errors to the error window", function()
		local world = booted({ modules = { ["diagnostics.ui.error_dialog"] = {
			on_error = function(...) return table.concat({ ... }, "/") end,
		} } })
		helpers.assert_eq(world.error_handler("module", "message", "template"), "module/template/message")
	end)
end)

helpers.describe("launcher quit requests", function()
	local GUARD = "core.lifecycle.engine.launcher_guard"

	helpers.it("runs the controlled quit", function()
		local world = booted()
		world.quit_request()
		helpers.assert_eq(world:calls(COORDINATOR .. ".request_user_exit")[1][1], "launcher_quit")
	end)

	helpers.it("logs a guard that refuses to watch them", function()
		local world = World.booted({ modules = { [GUARD] = {
			watch_quit_request = function() return false, "no port" end,
		} } })
		helpers.assert_true(world:logged("error", "quit requests are not handled: no port") ~= nil)
		helpers.assert_eq(World.booted():logged("error", "quit requests are not handled"), nil)
	end)

	helpers.it("boots with a guard that cannot watch them", function()
		local world = World.booted({ modules = { [GUARD] = { watch_quit_request = World.ABSENT } } })
		helpers.assert_eq(world:logged("error", "quit requests"), nil)
		helpers.assert_true(world:called("menu.ui.start"))
	end)
end)
