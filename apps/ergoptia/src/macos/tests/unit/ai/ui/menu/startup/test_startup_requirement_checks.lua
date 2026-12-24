--- tests/unit/ai/ui/menu/startup/test_startup_requirement_checks.lua

--- ==============================================================================
--- MODULE: Startup Requirement Checks
--- DESCRIPTION:
--- Fires the 1 s primary check and the 3 s backup check of the real startup
--- controller and asserts what each terminal publishes: the retries over an
--- empty model cache, the exact dispatch options, the lock release, and every
--- reason that turns the AI off.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")
local Errors = require("diagnostics.engine.adapter_errors")
local OllamaEndpoint = require("ai.engine.ollama.endpoint")
local RequirementRegistry = require("ai.ui.menu.requirement_operation_registry")

local with_startup = Fixture.with_startup
local SETTLED = { "timer.cancel 0.5", "timer.cancel 3", "pause_requirements" }

--- Appends lists of calls into one journal.
local function join(...)
	local all = {}
	for _, list in ipairs({ ... }) do
		for _, call in ipairs(list) do all[#all + 1] = call end
	end
	return all
end

--- Boots, then fires the primary check up to its dispatch.
--- @param backend string
--- @return table check { on_ok, on_fail, opts }
local function dispatch(f, backend)
	f.state.llm_backend = backend
	f.boot()
	f.fire(1)
	f.forget()
	local arguments = f.arguments[backend == "mlx" and "mlx_check" or "check"]
	return { on_ok = arguments[2], on_fail = arguments[3], opts = arguments[4] }
end





-- ================================
-- ================================
-- ======= 1/ Primary Check =======
-- ================================
-- ================================

helpers.describe("startup requirements: the primary check", function()
	for _, case in ipairs({
		{ backend = "mlx", port = "mlx_check", lines = { "debug Startup MLX: forcing requirements check for model-a." } },
		{ backend = "ollama", port = "check", lines = {}, reports_unreachable = true },
	}) do
		helpers.it("dispatches the exact " .. case.backend .. " check", function()
			with_startup(function(f)
				f.state.llm_backend = case.backend
				f.boot()
				f.fire(1)
				helpers.assert_eq(f.take_calls(),
					{ "timer.cancel 1", "runtime " .. case.backend, "installed", case.port .. " model-a" })
				helpers.assert_eq(f.take_lines(),
					join({ "debug Startup installed-models cache count: 1." }, case.lines))
				local opts = f.arguments[case.port][4]
				helpers.assert_eq(opts.silent_notifications, false)
				helpers.assert_eq(opts.reports_unreachable, case.reports_unreachable)
				helpers.assert_true(rawequal(opts.requirement_owner, f.requirement_owner))
				helpers.assert_eq(opts.is_current(), true)
				f.epoch = 1
				helpers.assert_eq(opts.is_current(), false)
				f.epoch = 0
				f.paused = true
				helpers.assert_eq(opts.is_current(), false)
				f.paused = false
				f.arguments[case.port][2]()
				helpers.assert_eq(opts.is_current(), false, "a settled check is current no more")
			end)
		end)
	end

	helpers.it("uses the ordinary check when MLX has no forced one", function()
		with_startup(function(f)
			f.models.force_mlx_check = nil
			f.boot()
			f.fire(1)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 1", "runtime mlx", "installed", "check model-a" })
			helpers.assert_eq(#f.take_lines(), 1)
		end)
	end)

	helpers.it("never forces an MLX check for another backend", function()
		with_startup(function(f)
			dispatch(f, "ollama")
			f.fire(3)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 3" })
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("verifies MLX, joins the losing work and gives the predictions back", function()
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_calls(), join(SETTLED, { "lock.release" }))
			helpers.assert_eq(f.take_lines(), {
				"info Requirements verified for model-a.", "debug Reactivating MLX predictions.",
			})
			helpers.assert_eq(f.idle(), true)
			helpers.assert_eq(f.state.llm_enabled, true)
			helpers.assert_eq(check.on_ok(), false, "a terminal is delivered once")
			helpers.assert_eq(check.on_fail("late"), false)
			helpers.assert_eq(f.take_calls(), {})
		end)
	end)

	helpers.it("says when the AI was switched off during the check", function()
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.state.llm_enabled = false
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_lines(), {
				"info Requirements verified for model-a.",
				"debug MLX check succeeded but AI was turned off meanwhile — not re-enabling.",
			})
			helpers.assert_eq(f.state.llm_enabled, false)
		end)
	end)

	helpers.it("verifies Ollama without a prediction lock", function()
		with_startup(function(f)
			local check = dispatch(f, "ollama")
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_calls(), SETTLED)
			helpers.assert_eq(f.take_lines(), { "info Requirements verified for model-a." })
		end)
	end)

	helpers.it("retains a success whose lock will not open", function()
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.answers["lock.release"] = false
			helpers.assert_eq(check.on_ok(), false)
			helpers.assert_eq(f.take_lines(), {
				"error Startup-cycle settlement remains unsettled after 'primary requirements success'.",
			})
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("discards terminals of a superseded cycle", function()
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.epoch = 1
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(),
				{ "debug Startup primary check: stale success discarded (gen 0 != 0)." })
		end)
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.owner.pause()
			f.forget()
			helpers.assert_eq(check.on_fail("late"), false)
			helpers.assert_eq(f.state.llm_enabled, true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(),
				{ "debug Startup primary failure terminal discarded after pause/supersession." })
		end)
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.paused = true
			helpers.assert_eq(check.on_fail("late"), false)
			helpers.assert_eq(f.state.llm_enabled, true)
		end)
	end)

	helpers.it("ends an API boot without any local check", function()
		with_startup(function(f)
			f.state.llm_backend = "api"
			f.boot()
			f.fire(1)
			helpers.assert_eq(f.take_calls(), join({ "timer.cancel 1" }, SETTLED))
			helpers.assert_eq(f.take_lines(), { "info API backend: no local runtime to check at startup." })
			helpers.assert_eq(f.idle(), true)
		end)
		with_startup(function(f)
			f.state.llm_backend = "api"
			f.boot()
			f.answers.pause_requirements = false
			f.answers.observe = function() return nil, false end
			f.fire(1)
			local lines = f.take_lines()
			helpers.assert_eq(lines[#lines],
				"error Startup-cycle settlement remains unsettled after 'API backend requirements'.")
		end)
	end)

	helpers.it("does nothing under another epoch or a closed gate", function()
		for _, change in ipairs({ function(f) f.epoch = 1 end, function(f) f.paused = true end }) do
			with_startup(function(f)
				f.boot()
				change(f)
				f.fire(1)
				f.fire(3)
				helpers.assert_eq(f.take_calls(), { "timer.cancel 1", "timer.cancel 3" })
				helpers.assert_eq(f.take_lines(), {
					"debug Startup MLX backup check: primary chain already resolved (gen 0 != 0) — skipping.",
				})
			end)
		end
	end)

	helpers.it("drops the check when the gate closes while the cache is read", function()
		for _, change in ipairs({ function(f) f.epoch = 1 end, function(f) f.owner.pause() end }) do
			with_startup(function(f)
				f.boot()
				f.answers.installed = function()
					change(f)
					f.forget()
					return { ["model-a"] = true }
				end
				f.fire(1)
				helpers.assert_eq(f.take_calls(), {})
				helpers.assert_eq(f.take_lines(), {})
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Empty Model Cache =======
-- ====================================
-- ====================================

helpers.describe("startup requirements: an empty model cache", function()
	helpers.it("asks again every second and checks anyway at the tenth attempt", function()
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			for attempt = 1, 9 do
				f.fire(1)
				helpers.assert_eq(f.take_calls(),
					{ "timer.cancel 1", "runtime mlx", "installed", "timer.after 1" }, "attempt " .. attempt)
				helpers.assert_eq(f.take_lines(), {
					"debug Startup installed-models cache count: 0.",
					"debug Requirements deferred (attempt " .. attempt .. "/10).",
				})
			end
			f.fire(1)
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 1", "runtime mlx", "installed", "mlx_check model-a" })
			helpers.assert_eq(f.take_lines()[2], "debug Requirements deferred (attempt 10/10).")
		end)
	end)

	helpers.it("checks as soon as the cache fills, and counts the next boot from one", function()
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			f.fire(1)
			f.answers.installed = nil
			f.fire(1)
			helpers.assert_eq(f.take_calls()[8], "mlx_check model-a")
			f.arguments.mlx_check[2]()
			f.answers.installed = {}
			f.boot()
			f.fire(1)
			helpers.assert_eq(f.take_lines()[2], "debug Requirements deferred (attempt 1/10).")
			f.pause()
			f.resume()
			f.forget()
			f.fire(1)
			helpers.assert_eq(f.take_lines()[2], "debug Requirements deferred (attempt 1/10).",
				"a resumed cycle counts from one too")
		end)
	end)

	helpers.it("ends the cycle when the retry timer is refused", function()
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			f.answers["timer.after"] = function(handle)
				handle.timer = nil
				return nil, false
			end
			f.fire(1)
			helpers.assert_eq(f.take_calls(), join({ "timer.cancel 1", "runtime mlx", "installed", "timer.after 1" },
				SETTLED, { "lock.release" }))
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("names the refused retry in the settlement error", function()
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			f.answers["timer.after"] = Fixture.raises("no timer left")
			f.answers["lock.release"] = false
			f.fire(1)
			local errors = f.take_lines("error")
			helpers.assert_eq(errors, {
				"error Startup timer 'primary' could not be armed: no timer left.",
				"error Startup-cycle settlement remains unsettled after 'primary retry timer'.",
			})
		end)
	end)

	helpers.it("ends the cycle when the check itself raises", function()
		with_startup(function(f)
			f.answers.installed = Fixture.raises("cache torn")
			f.boot()
			f.answers["lock.release"] = false
			f.fire(1)
			helpers.assert_eq(f.take_calls(), join({ "timer.cancel 1", "runtime mlx", "installed" },
				SETTLED, { "lock.release" }))
			helpers.assert_eq(f.take_lines(), {
				"error Startup timer 'primary' callback failed: cache torn.",
				"error Startup-cycle settlement remains unsettled after 'primary callback'.",
			})
		end)
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			f.fire(1)
			f.answers.installed = Fixture.raises("cache torn")
			f.fire(1)
			helpers.assert_eq(f.live(), {}, "a raising retry ends the cycle too")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Turning The AI Off =======
-- =====================================
-- =====================================

local OFF = { "lock.preference false", "save", "disarm", "menu" }

helpers.describe("startup requirements: a failed check", function()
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

	--- Each refused step stops the ones after it; the next resume finishes from
	--- that very step without repeating the steps already done.
	local steps = {
		{ port = "lock.preference", done = 0 },
		{ port = "save", done = 1 },
		{ port = "disarm", done = 2 },
		{ port = "menu", done = 3, raises_only = true },
	}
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
