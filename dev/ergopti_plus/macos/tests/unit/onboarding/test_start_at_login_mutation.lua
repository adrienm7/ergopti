--- tests/unit/onboarding/test_start_at_login_mutation.lua

--- ==============================================================================
--- MODULE: Login Startup Menu Behaviour Tests, answers
--- DESCRIPTION:
--- Drives the login startup request through fake native ports and compares the
--- whole call log: dialogs, log lines, notices, refreshes and worker spawns.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.start_at_login_mutation_fixture")

local TAG = F.TAG
local TITLE = F.TITLE
local EXECUTABLE = F.EXECUTABLE
local with_module = F.with_module
local answer = F.answer
local drain = F.drain
local REFUSED_TOGGLE = F.REFUSED_TOGGLE
local notice = F.notice
local join = F.join
local warning = F.warning
local dialog = F.dialog
local FAILED = F.FAILED
local refusals = F.refusals
local observed = F.observed

local function start_at_login_native_worker_cases_1()
	helpers.it("starts off and spawns the helper with its action and environment", function()
		with_module(function(module, ctx)
			helpers.assert_eq(module.enabled(), false)
			helpers.assert_eq(module.request("status", nil, ctx.deps), true)
			local worker = ctx.workers[1]
			helpers.assert_eq(worker.executable, EXECUTABLE)
			helpers.assert_eq(worker.args, { "--login-startup", "status" })
			helpers.assert_eq(worker.stream, nil)
			helpers.assert_true(rawequal(worker.environment, ctx.environment))
			helpers.assert_eq(worker.starts, 1)
			helpers.assert_eq(module.enabled(), false)
		end)
	end)

	helpers.it("a status read publishes the state and refreshes only on a change", function()
		with_module(function(module, ctx)
			module.request("status", ctx.changed, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "enabled\n")
			helpers.assert_eq(module.enabled(), true)
			helpers.assert_eq(drain(ctx), { "changed" })
			module.request("status", ctx.changed, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "enabled")
			helpers.assert_eq(drain(ctx), {})
			module.request("status", ctx.changed, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "approval  \n")
			helpers.assert_eq(module.enabled(), false)
			helpers.assert_eq(drain(ctx), { "changed" }, "a status read tells no approval")
			module.request("status", ctx.changed, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "disabled\n")
			helpers.assert_eq(drain(ctx), {})
		end)
	end)

	helpers.it("a toggle tells the confirmed change with the level of its direction", function()
		with_module(function(module, ctx)
			module.request("toggle", ctx.changed, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "enabled\n")
			helpers.assert_eq(drain(ctx), join(notice("enabled", "success"), { "changed" }))
			module.request("toggle", ctx.changed, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "disabled\n")
			helpers.assert_eq(drain(ctx), join(notice("disabled", "error"), { "changed" }))
		end)
	end)

	helpers.it("an approval toggle warns, explains the step left and tells no change", function()
		with_module(function(module, ctx)
			module.request("toggle", ctx.changed, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "approval\n")
			helpers.assert_eq(drain(ctx), {
				"warn " .. TAG .. " Startup waits for the user's approval in System Settings.",
				"dialog <" .. TITLE .. "> <dialog.start_at_login.approval> <button.ok> informational",
			})
			helpers.assert_eq(module.enabled(), false)
		end)
	end)
end

local function start_at_login_native_worker_cases_2()
	for index, case in ipairs({
		{ 1, "enabled\n" }, { 69, "enabled\n" }, { 0, "bogus\n" }, { 0, "" }, { 0, "enabled now\n" },
		{ 0, " enabled\n" }, { 0, 7 }, { 1, "unavailable\n" }, { 70, "unavailable\n" }, { 1, "disabled\n" },
	}) do
		helpers.it("refuses the worker answer " .. index, function()
			with_module(function(module, ctx)
				module.request("toggle", ctx.changed, ctx.deps)
				drain(ctx)
				answer(ctx, case[1], case[2])
				helpers.assert_eq(drain(ctx), REFUSED_TOGGLE)
				helpers.assert_eq(module.enabled(), false)
				helpers.assert_eq(module.request("toggle", ctx.changed, ctx.deps), true, "the module is free again")
				helpers.assert_eq(#ctx.workers, 2)
			end)
		end)
	end

	helpers.it("keeps the confirmed state through a refused query", function()
		with_module(function(module, ctx)
			module.request("status", nil, ctx.deps)
			answer(ctx, 0, "enabled\n")
			module.request("status", ctx.changed, ctx.deps)
			drain(ctx)
			answer(ctx, 3, "disabled\n")
			helpers.assert_eq(module.enabled(), true)
			helpers.assert_eq(drain(ctx),
				{ "warn " .. TAG .. " Startup state could not be read: native settings query was refused." })
		end)
	end)

	helpers.it("reports each distinct status failure once until a status read succeeds", function()
		with_module(function(module, ctx)
			local function warned(detail) return { "warn " .. TAG .. " Startup state could not be read: " .. detail .. "." } end
			ctx.missing = "helper missing"
			helpers.assert_eq(module.request("status", nil, ctx.deps), false)
			helpers.assert_eq(drain(ctx), warned("helper missing"))
			module.request("status", nil, ctx.deps)
			helpers.assert_eq(drain(ctx), {})
			ctx.missing = "helper gone"
			module.request("status", nil, ctx.deps)
			helpers.assert_eq(drain(ctx), warned("helper gone"))
			-- A successful toggle is no status read: the repeat stays silent.
			ctx.missing = nil
			module.request("toggle", nil, ctx.deps)
			answer(ctx, 0, "enabled\n")
			drain(ctx)
			ctx.missing = "helper gone"
			module.request("status", nil, ctx.deps)
			helpers.assert_eq(drain(ctx), {})
			ctx.missing = nil
			module.request("status", nil, ctx.deps)
			answer(ctx, 0, "enabled\n")
			drain(ctx)
			ctx.missing = "helper gone"
			module.request("status", nil, ctx.deps)
			helpers.assert_eq(drain(ctx), warned("helper gone"))
		end)
	end)

	helpers.it("reports once a resolver that gives no reason", function()
		with_module(function(module, ctx)
			ctx.deps.resolver.resolve = function() return nil end
			module.request("status", nil, ctx.deps)
			module.request("status", nil, ctx.deps)
			helpers.assert_eq(drain(ctx), { "warn " .. TAG .. " Startup state could not be read: nil." })
		end)
	end)
end

local function start_at_login_native_worker_cases_3()
	helpers.it("reports every toggle that finds no helper", function()
		with_module(function(module, ctx)
			ctx.missing = "helper missing"
			for _ = 1, 2 do
				helpers.assert_eq(module.request("toggle", nil, ctx.deps), false)
				helpers.assert_eq(drain(ctx), {
					"error " .. TAG .. " Startup setting failed: helper missing.",
					"dialog <" .. TITLE .. "> <dialog.start_at_login.failed> <button.ok> critical",
				})
			end
			helpers.assert_eq(#ctx.workers, 0)
		end)
	end)
end

local function start_at_login_on_a_system_without_login_items_cases()
	for _, code in ipairs({ 0, 69 }) do
		helpers.it("turns startup off and refreshes a ticked row, status " .. code, function()
			with_module(function(module, ctx)
				module.request("status", nil, ctx.deps)
				answer(ctx, 0, "enabled\n")
				module.request("status", ctx.changed, ctx.deps)
				drain(ctx)
				answer(ctx, code, "unavailable\n")
				helpers.assert_eq(module.enabled(), false)
				helpers.assert_eq(drain(ctx), { warning, "changed" })
				module.request("status", ctx.changed, ctx.deps)
				drain(ctx)
				answer(ctx, code, "unavailable")
				helpers.assert_eq(drain(ctx), {}, "told once, and an unticked row needs no refresh")
				helpers.assert_eq(module.request("toggle", ctx.changed, ctx.deps), true)
				drain(ctx)
				answer(ctx, code, "unavailable")
				helpers.assert_eq(drain(ctx), { warning, dialog }, "a click is always answered")
			end)
		end)
	end

	helpers.it("logs a raising refresh and still runs the queued click", function()
		with_module(function(module, ctx)
			module.request("status", nil, ctx.deps)
			answer(ctx, 0, "enabled\n")
			module.request("status", function() error("menu gone", 0) end, ctx.deps)
			module.request("toggle", nil, ctx.deps)
			drain(ctx)
			answer(ctx, 69, "unavailable\n")
			helpers.assert_eq(drain(ctx), {
				warning,
				"error " .. TAG .. " Startup menu refresh failed: menu gone.",
				"spawn --login-startup toggle",
			})
		end)
	end)

	helpers.it("needs no refresh callback", function()
		with_module(function(module, ctx)
			module.request("status", nil, ctx.deps)
			answer(ctx, 0, "enabled\n")
			module.request("status", nil, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "unavailable\n")
			helpers.assert_eq(drain(ctx), { warning })
		end)
	end)
end

local function start_at_login_queued_click_cases()
	helpers.it("answers false to a status read while busy and queues only the latest click", function()
		with_module(function(module, ctx)
			module.request("status", ctx.changed, ctx.deps)
			helpers.assert_eq(module.request("status", ctx.changed, ctx.deps), false)
			helpers.assert_eq(module.request("toggle", function() ctx.push("first") end, ctx.deps), true)
			helpers.assert_eq(module.request("toggle", function() ctx.push("second") end, ctx.deps), true)
			helpers.assert_eq(module.request("status", ctx.changed, ctx.deps), false)
			helpers.assert_eq(#ctx.workers, 1)
			drain(ctx)
			answer(ctx, 0, "disabled\n")
			helpers.assert_eq(drain(ctx), { "spawn --login-startup toggle" })
			answer(ctx, 0, "enabled\n")
			helpers.assert_eq(drain(ctx), join(notice("enabled", "success"), { "second" }))
			helpers.assert_eq(#ctx.workers, 2, "the queued click runs once")
		end)
	end)

	helpers.it("a status read while busy queues nothing", function()
		with_module(function(module, ctx)
			module.request("toggle", nil, ctx.deps)
			module.request("status", nil, ctx.deps)
			answer(ctx, 0, "enabled\n")
			helpers.assert_eq(#ctx.workers, 1)
		end)
	end)

	helpers.it("runs the queued click after a refused answer", function()
		with_module(function(module, ctx)
			module.request("status", nil, ctx.deps)
			module.request("toggle", nil, ctx.deps)
			answer(ctx, 5, "")
			helpers.assert_eq(#ctx.workers, 2)
			helpers.assert_eq(ctx.workers[2].args, { "--login-startup", "toggle" })
		end)
	end)

	helpers.it("logs a raising dialog, a raising refresh and a raising notice", function()
		with_module(function(module, ctx)
			ctx.deps.dialog.block_alert = function() error("no window server", 0) end
			module.request("toggle", nil, ctx.deps)
			drain(ctx)
			answer(ctx, 1, "")
			helpers.assert_eq(drain(ctx), {
				"error " .. TAG .. " Startup setting failed: native settings query was refused.",
				"error " .. TAG .. " Startup dialog failed: no window server.",
			})
			module.request("status", function() error("menu gone", 0) end, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "enabled\n")
			helpers.assert_eq(drain(ctx), { "error " .. TAG .. " Startup menu refresh failed: menu gone." })
			ctx.deps.i18n = { get = function() error("no locale", 0) end }
			module.request("toggle", nil, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "disabled\n")
			helpers.assert_eq(drain(ctx), {
				"info " .. TAG .. " Start at login changed from the menu: disabled.",
				"error " .. TAG .. " Startup notice failed: no locale.",
			})
		end)
	end)

	helpers.it("warns under its own tag when the notice is not shown", function()
		with_module(function(module, ctx)
			ctx.deps.notifications.notify = function() return false end
			module.request("toggle", nil, ctx.deps)
			drain(ctx)
			answer(ctx, 0, "enabled\n")
			helpers.assert_eq(drain(ctx), {
				"info " .. TAG .. " Start at login changed from the menu: enabled.",
				"warn " .. TAG .. " Start at login notification was not shown.",
			})
		end)
	end)
end

local function start_at_login_worker_that_does_not_start_cases()
	for label, spawn in pairs(refusals) do
		helpers.it("frees the module when " .. label, function()
			with_module(function(module, ctx)
				ctx.spawn = spawn
				helpers.assert_eq(module.request("toggle", nil, ctx.deps), false)
				helpers.assert_eq(drain(ctx), FAILED)
				ctx.spawn = nil
				helpers.assert_eq(module.request("toggle", nil, ctx.deps), true)
				helpers.assert_eq(#ctx.workers, 2)
			end)
		end)
	end

	for label, case in pairs(observed) do
		helpers.it("stays busy until the refused task settles when " .. label, function()
			with_module(function(module, ctx)
				local settle
				ctx.spawn = function()
					return { start = function() return false end, isSettled = case.settled,
						onSettled = function(callback) settle = callback; return true end }
				end
				helpers.assert_eq(module.request("toggle", nil, ctx.deps), false)
				helpers.assert_eq(drain(ctx), FAILED, "an accepted subscription is not an error")
				ctx.spawn = nil
				helpers.assert_eq(module.request("status", nil, ctx.deps), false)
				helpers.assert_eq(module.request("toggle", nil, ctx.deps), true)
				helpers.assert_eq(#ctx.workers, 1)
				settle()
				helpers.assert_eq(#ctx.workers, 2)
				helpers.assert_eq(ctx.workers[2].args, { "--login-startup", "toggle" })
			end)
		end)
	end

	for label, subscribe in pairs({
		["refused"] = function() return false end,
		["answered with a truthy non-boolean"] = function() return 1 end,
		["raised"] = function() error("closed", 0) end,
	}) do
		helpers.it("reports a settle subscription that is " .. label, function()
			with_module(function(module, ctx)
				ctx.spawn = function()
					return { start = function() return false end, isSettled = function() return false end,
						onSettled = subscribe }
				end
				helpers.assert_eq(module.request("toggle", nil, ctx.deps), false)
				helpers.assert_eq(drain(ctx), join(FAILED,
					{ "error " .. TAG .. " Unsettled startup worker could not be observed." }))
				ctx.spawn = nil
				helpers.assert_eq(module.request("status", nil, ctx.deps), false, "the worker may still run")
				helpers.assert_eq(#ctx.workers, 1)
			end)
		end)
	end

	helpers.it("replays at once a click made while the refused worker was starting", function()
		with_module(function(module, ctx)
			local refused = false
			ctx.spawn = function()
				if refused then return { start = function() return true end } end
				refused = true
				helpers.assert_eq(module.request("toggle", ctx.changed, ctx.deps), true)
				return nil
			end
			helpers.assert_eq(module.request("toggle", nil, ctx.deps), false)
			helpers.assert_eq(#ctx.workers, 2, "the queued click has its own worker")
			drain(ctx)
			answer(ctx, 0, "enabled\n")
			helpers.assert_eq(drain(ctx), join(notice("enabled", "success"), { "changed" }))
		end)
	end)
end

local function start_at_login_without_injected_ports_cases()
	helpers.it("uses the launcher resolver, the shell, the dialog and the notification centre", function()
		with_module(function(module, ctx)
			package.loaded["keyboard.adapters.karabiner.lease_helper"] = ctx.deps.resolver
			package.loaded["core.process.adapters.shell_runner"] = ctx.deps.shell
			package.loaded["core.logger.engine.logger"] = ctx.deps.logger
			package.loaded["core.i18n.engine.i18n"] = ctx.deps.i18n
			package.loaded["core.ui.engine.dialog_util"] = ctx.deps.dialog
			package.loaded["core.ui.engine.notifications"] = ctx.deps.notifications
			helpers.assert_eq(module.request("toggle"), true)
			drain(ctx)
			answer(ctx, 0, "enabled\n")
			helpers.assert_eq(drain(ctx), notice("enabled", "success"))
			module.request("toggle")
			drain(ctx)
			answer(ctx, 1, "")
			helpers.assert_eq(drain(ctx), REFUSED_TOGGLE)
		end)
	end)
end

helpers.describe("start at login native worker", function()
	start_at_login_native_worker_cases_1()
	start_at_login_native_worker_cases_2()
	start_at_login_native_worker_cases_3()
end)

helpers.describe("start at login on a system without login items", function()
	start_at_login_on_a_system_without_login_items_cases()
end)

helpers.describe("start at login queued click", function()
	start_at_login_queued_click_cases()
end)

helpers.describe("start at login worker that does not start", function()
	start_at_login_worker_that_does_not_start_cases()
end)

helpers.describe("start at login without injected ports", function()
	start_at_login_without_injected_ports_cases()
end)
