--- tests/unit/ai/ui/menu/startup/test_startup_switch_off.lua

--- ==============================================================================
--- MODULE: Startup Switch-Off
--- DESCRIPTION:
--- Fails the requirement check of the real startup controller for every reason,
--- and asserts each step that turns the AI off, refused or interrupted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")
local Errors = require("diagnostics._generated.adapter_errors")
local OllamaEndpoint = require("ai.engine.ollama.endpoint")
local RequirementRegistry = require("ai.ui.menu.requirement_operation_registry")

local with_startup = Fixture.with_startup
local join, dispatch = Fixture.join, Fixture.dispatch_check
local SETTLED = { "timer.cancel 0.5", "timer.cancel 3", "pause_requirements" }





-- =====================================
-- =====================================
-- ======= 1/ Turning The AI Off =======
-- =====================================
-- =====================================

local OFF = { "lock.preference false", "save", "disarm", "menu" }

local reasons = {
	{
		reason = OllamaEndpoint.UNREACHABLE, offer = true,
		text = Errors.STARTUP_OLLAMA_UNREACHABLE .. ": http://127.0.0.1:12345",
	},
	{
		reason = RequirementRegistry.CANCEL_DOWNLOAD_DECLINED,
		text = Errors.STARTUP_MODEL_DOWNLOAD_DECLINED .. ": model-a",
	},
	{
		reason = RequirementRegistry.CANCEL_DISK_INSUFFICIENT,
		text = Errors.STARTUP_MODEL_DISK_INSUFFICIENT .. ": model-a",
	},
	{
		reason = RequirementRegistry.CANCEL_RUNTIME_UPGRADE_REQUIRED,
		text = Errors.STARTUP_OLLAMA_UPGRADE_REQUIRED .. ": model-a",
	},
}

--- Each refused step stops the ones after it; the next resume finishes from
--- that very step without repeating the steps already done.
local steps = {
	{ port = "lock.preference", done = 0 },
	{ port = "save", done = 1 },
	{ port = "disarm", done = 2 },
	{ port = "menu", done = 3, raises_only = true },
}

helpers.describe("startup requirements: a failed check (1 of 3)", function()
	for _, case in ipairs(reasons) do
		helpers.it("turns the AI off with a warning for " .. case.reason, function()
			with_startup(function(f)
				local check = dispatch(f, "ollama")
				helpers.assert_eq(check.on_fail(case.reason), true)
				helpers.assert_eq(f.take_calls(), join(SETTLED, OFF, case.offer and { "offer" } or {}))
				helpers.assert_eq(f.take_lines(),
					{ "warn Disabling LLM: the ollama backend (" .. case.text .. ")." })
				helpers.assert_eq(f.state.llm_enabled, false)
				helpers.assert_eq(f.idle(), true)
			end)
		end)
	end

	helpers.it("turns the AI off with an error for an unexplained failure", function()
		for _, case in ipairs({ { reason = "exit 3", text = "exit 3" }, { text = "no reason given" } }) do
			with_startup(function(f)
				local check = dispatch(f, "mlx")
				helpers.assert_eq(check.on_fail(case.reason), true)
				helpers.assert_eq(f.take_calls(), join(SETTLED, { "lock.release" }, OFF))
				helpers.assert_eq(f.take_lines(),
					{ "error Disabling LLM (requirements check failed: " .. case.text .. ")." })
				helpers.assert_eq(f.state.llm_enabled, false)
			end)
		end
	end)

	helpers.it("turns the AI off before any check without the runtime", function()
		for _, case in ipairs({
			{ backend = "mlx", released = { "lock.release" }, offer = {} },
			{ backend = "ollama", released = {}, offer = { "offer" } },
		}) do
			for _, presence in ipairs({ false, "maybe", function() error(true, 0) end }) do
				with_startup(function(f)
					f.state.llm_backend = case.backend
					f.answers.runtime = presence
					f.boot()
					f.fire(1)
					helpers.assert_eq(f.take_calls(), join({ "timer.cancel 1", "runtime " .. case.backend },
						SETTLED, case.released, OFF, case.offer))
					helpers.assert_eq(f.take_lines("warn"), {
						"warn Disabling LLM: the " .. case.backend .. " backend ("
						.. Errors.STARTUP_RUNTIME_NOT_INSTALLED .. ").",
					})
				end)
			end
		end
	end)

	helpers.it("names a runtime probe that raises", function()
		with_startup(function(f)
			f.answers.runtime = Fixture.raises("stat failed")
			f.boot()
			f.fire(1)
			helpers.assert_eq(f.take_lines("error"),
				{ "error Callback 'Startup AI runtime presence' raised: stat failed." })
		end)
	end)
end)

helpers.describe("startup requirements: a failed check (2 of 3)", function()
	for _, step in ipairs(steps) do
		helpers.it("resumes the switch-off at the refused step " .. step.port, function()
			local answers = step.raises_only and { Fixture.raises("busy") } or { false, "later" }
			for _, answer in ipairs(answers) do
				with_startup(function(f)
					local check = dispatch(f, "ollama")
					f.answers[step.port] = answer
					helpers.assert_eq(check.on_fail(OllamaEndpoint.UNREACHABLE), false)
					helpers.assert_eq(f.take_calls(), join(SETTLED, { table.unpack(OFF, 1, step.done + 1) }))
					helpers.assert_eq(f.idle(), false)
					f.answers[step.port] = nil
					f.owner.pause()
					f.forget()
					helpers.assert_eq(f.owner.resume(), true)
					helpers.assert_eq(f.take_calls(),
						join({ "pause_requirements" }, { table.unpack(OFF, step.done + 1) }, { "offer" }))
					helpers.assert_eq(f.idle(), true)
				end)
			end
		end)

		helpers.it("stops the switch-off when a pause lands in the step " .. step.port, function()
			with_startup(function(f)
				local check = dispatch(f, "ollama")
				f.answers[step.port] = function()
					f.owner.pause()
					return true
				end
				helpers.assert_eq(check.on_fail(OllamaEndpoint.UNREACHABLE), false)
				local offered = false
				for _, call in ipairs(f.take_calls()) do offered = offered or call == "offer" end
				helpers.assert_eq(offered, false, "nothing is shown under a pause")
				f.answers[step.port] = nil
				helpers.assert_eq(f.owner.resume(), true)
				helpers.assert_eq(f.take_calls(),
					join({ "pause_requirements" }, { table.unpack(OFF, step.done + 2) }, { "offer" }),
					"the finished step is not repeated")
			end)
		end)
	end

	helpers.it("names the switch-off steps that raise", function()
		for port, label in pairs({ disarm = "Disabled startup shortcut release", menu = "Disabled startup menu refresh" }) do
			with_startup(function(f)
				local check = dispatch(f, "ollama")
				f.answers[port] = Fixture.raises("busy")
				check.on_fail("exit 3")
				helpers.assert_eq(f.take_lines("error")[2], "error Callback '" .. label .. "' raised: busy.")
			end)
		end
		with_startup(function(f)
			local check = dispatch(f, "ollama")
			f.answers.disarm = function() error(true, 0) end
			helpers.assert_eq(check.on_fail("exit 3"), false, "a raise is no release, whatever it carries")
		end)
		with_startup(function(f)
			local check = dispatch(f, "ollama")
			f.answers.save = Fixture.raises("disk full")
			helpers.assert_eq(check.on_fail("exit 3"), false)
			helpers.assert_eq(f.take_lines("error"), {
				"error Disabling LLM (requirements check failed: exit 3).",
				"error Callback 'Startup terminal finalization' raised: disk full.",
				"error Startup-cycle settlement remains unsettled after 'failed requirements terminal'.",
			})
		end)
	end)
end)

helpers.describe("startup requirements: a failed check (3 of 3)", function()
	helpers.it("reports a missing shortcut owner and a missing offer owner", function()
		with_startup(function(f)
			f.ctx.disarm_shortcuts = nil
			local check = dispatch(f, "ollama")
			helpers.assert_eq(check.on_fail("exit 3"), false)
			helpers.assert_eq(f.take_lines("error")[2],
				"error Profile hotkeys cannot be released: no shortcut owner.")
		end)
		with_startup(function(f)
			f.ctx.offer_unreachable_ollama = nil
			local check = dispatch(f, "ollama")
			helpers.assert_eq(check.on_fail(OllamaEndpoint.UNREACHABLE), true)
			helpers.assert_eq(f.take_lines("error"),
				{ "error The unreachable-backend error cannot be offered: no offer owner." })
		end)
		with_startup(function(f)
			f.answers.offer = Fixture.raises("no notification")
			local check = dispatch(f, "ollama")
			helpers.assert_eq(check.on_fail(OllamaEndpoint.UNREACHABLE), true, "the AI is off all the same")
			helpers.assert_eq(f.take_lines("error"),
				{ "error Callback 'Unreachable backend offer' raised: no notification." })
		end)
	end)

	helpers.it("turns the AI off over locks that keep no preference", function()
		with_startup(function(f)
			f.locks.apply_preference = nil
			local check = dispatch(f, "ollama")
			helpers.assert_eq(check.on_fail("exit 3"), true)
			helpers.assert_eq(f.take_calls(), join(SETTLED, { "save", "disarm", "menu" }))
		end)
	end)
end)
