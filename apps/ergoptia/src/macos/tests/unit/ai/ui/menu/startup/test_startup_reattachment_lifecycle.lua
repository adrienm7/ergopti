--- tests/unit/ai/ui/menu/startup/test_startup_reattachment_lifecycle.lua

--- ==============================================================================
--- MODULE: Startup Reattachment Lifecycle
--- DESCRIPTION:
--- Carries the interrupted download of the real startup controller across the AI
--- switch and across a pause, including the steps that refuse or re-enter.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup, boot = Fixture.with_startup, Fixture.boot_reattachment
local FOUND = "info Active download session found after reload — reattaching."





-- ============================
-- ============================
-- ======= 1/ AI Switch =======
-- ============================
-- ============================

helpers.describe("startup reattachment: the AI switch (1 of 2)", function()
	helpers.it("refuses to arm while the AI is off", function()
		with_startup(function(f)
			f.state.llm_enabled = false
			f.boot()
			helpers.assert_eq(f.switch.arm(), false)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(), { "error AI startup runtime cannot be armed while the AI is off." })
		end)
	end)

	helpers.it("arms the waiting reattachment once, and again after a switch-off", function()
		with_startup(function(f)
			f.state.llm_enabled = false
			f.boot()
			f.state.llm_enabled = true
			helpers.assert_eq(f.switch.arm(), true)
			helpers.assert_eq(f.take_calls(), { "timer.after 0.5" })
			helpers.assert_eq(f.take_lines(),
				{ "info AI switched on: the interrupted download reattachment is armed." })
			helpers.assert_eq(f.switch.arm(), true)
			helpers.assert_eq(f.take_calls(), {}, "a second switch-on arms no sibling")
			helpers.assert_eq(f.switch.disarm(), true)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5" })
			helpers.assert_eq(f.take_lines(),
				{ "info AI switched off: the pending download reattachment is disarmed." })
			helpers.assert_eq(f.switch.disarm(), true)
			helpers.assert_eq(f.take_lines(), {}, "nothing is left to disarm")
			helpers.assert_eq(f.switch.arm(), true)
			helpers.assert_eq(f.live(), { 0.5 })
		end)
	end)

	helpers.it("has nothing to arm before a boot or after a boot with the AI on", function()
		with_startup(function(f)
			f.build()
			f.forget()
			helpers.assert_eq(f.switch.arm(), true)
			helpers.assert_eq(f.take_calls(), {})
			f.boot()
			helpers.assert_eq(f.switch.arm(), true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("forgets the off boot once a boot with the AI on armed it", function()
		with_startup(function(f)
			f.state.llm_enabled = false
			f.boot()
			f.state.llm_enabled = true
			f.state.llm_model = nil
			helpers.assert_eq(f.check(), true)
			f.forget()
			helpers.assert_eq(f.switch.arm(), true)
			helpers.assert_eq(f.take_calls(), {})
		end)
	end)
end)

helpers.describe("startup reattachment: the AI switch (2 of 2)", function()
	helpers.it("keeps the reattachment waiting when its timer is refused", function()
		with_startup(function(f)
			f.state.llm_enabled = false
			f.boot()
			f.state.llm_enabled = true
			f.answers["timer.after"] = function(handle)
				handle.timer = nil
				return nil, false
			end
			helpers.assert_eq(f.switch.arm(), false)
			helpers.assert_eq(f.take_lines(), {
				"error Startup timer 'reattach' could not be armed: false.",
				"error Download reattachment timer could not be armed at the AI switch-on.",
			})
			f.answers["timer.after"] = nil
			helpers.assert_eq(f.switch.arm(), true)
			helpers.assert_eq(f.live(), { 0.5 })
		end)
	end)

	helpers.it("arms nothing under a pause or a deferred boot", function()
		for _, close in ipairs({
			function(f) f.owner.pause() end,
			function(f)
				f.paused = true
				helpers.assert_eq(f.check(), true, "deferred")
			end,
		}) do
			with_startup(function(f)
				f.state.llm_enabled = false
				f.boot()
				f.state.llm_enabled = true
				close(f)
				f.take_calls()
				helpers.assert_eq(f.switch.arm(), false)
				helpers.assert_eq(f.take_calls(), {})
			end)
		end
	end)

	helpers.it("refuses an arm that a pause re-enters", function()
		with_startup(function(f)
			f.state.llm_enabled = false
			f.boot()
			f.state.llm_enabled = true
			local during
			f.answers["timer.after"] = function(handle)
				f.answers["timer.after"] = nil
				during = f.owner.pause()
				return handle, true
			end
			helpers.assert_eq(f.switch.arm(), false)
			helpers.assert_eq(during, false, "the timer in flight is not settled")
			helpers.assert_eq(f.live(), {})
			helpers.assert_eq(f.owner.pause(), true)
		end)
	end)

	helpers.it("reports a disarm whose timer will not stop", function()
		with_startup(function(f)
			boot(f)
			f.answers["timer.cancel"] = false
			helpers.assert_eq(f.switch.disarm(), false)
			helpers.assert_eq(f.take_lines(), {
				"error Startup timer 'reattach' cancellation remains unsettled; exact owner retained: false.",
			})
			helpers.assert_eq(f.live(), { 0.5 }, "the exact timer stays owned for a retry")
			f.answers["timer.cancel"] = nil
			helpers.assert_eq(f.switch.disarm(), true)
			helpers.assert_eq(f.live(), {})
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 2/ Pause =======
-- ========================
-- ========================

helpers.describe("startup reattachment: a pause (1 of 3)", function()
	helpers.it("arms a reattachment that had not run again", function()
		with_startup(function(f)
			boot(f)
			helpers.assert_eq(f.pause(), true)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", "pause_requirements" })
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.take_calls(), { "timer.after 0.5" })
			f.fire(0.5)
			helpers.assert_eq(f.idle(), false)
			helpers.assert_eq(f.take_lines(), { FOUND })
		end)
	end)

	helpers.it("pauses and resumes the exact download monitor", function()
		with_startup(function(f)
			boot(f)
			f.fire(0.5)
			f.forget()
			helpers.assert_eq(f.pause(), true)
			helpers.assert_eq(f.take_calls(), { "pause_requirements", "pause_reattached" })
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.take_calls(), { "resume_reattached" })
			helpers.assert_eq(f.take_lines(), {})
			local opts = f.arguments.resume_reattached[1]
			helpers.assert_eq(opts.resume_is_current(), true)
			helpers.assert_eq(opts.is_current(), true)
			f.paused = true
			helpers.assert_eq(opts.resume_is_current(), true, "a resume commits while the public bit is set")
			helpers.assert_eq(opts.is_current(), false)
			f.paused = false
			f.epoch = f.epoch + 1
			helpers.assert_eq(opts.resume_is_current(), false)
			helpers.assert_eq(opts.is_current(), false)
			f.epoch = f.epoch - 1
			f.owner.pause()
			helpers.assert_eq(opts.resume_is_current(), false)
			helpers.assert_eq(opts.is_current(), false)
			helpers.assert_eq(opts.on_terminal(), true)
			helpers.assert_eq(f.idle(), true)
		end)
	end)
end)

helpers.describe("startup reattachment: a pause (2 of 3)", function()
	helpers.it("refuses the pause while the monitor will not stop", function()
		for _, case in ipairs({
			{ answer = false, errors = {} },
			{ answer = Fixture.silent, errors = {} },
			{ answer = "stopping", errors = {} },
			{
				answer = Fixture.raises("still reading"),
				errors = { "error Callback 'MLX reattached monitor pause' raised: still reading." },
			},
			{
				answer = function() error(true, 0) end,
				errors = { "error Callback 'MLX reattached monitor pause' raised: true." },
			},
		}) do
			with_startup(function(f)
				boot(f)
				f.fire(0.5)
				f.forget()
				f.answers.pause_reattached = case.answer
				helpers.assert_eq(f.pause(), false)
				helpers.assert_eq(f.take_lines(), case.errors)
				f.answers.pause_reattached = nil
				helpers.assert_eq(f.owner.pause(), true)
			end)
		end
		with_startup(function(f)
			boot(f)
			f.fire(0.5)
			f.models.pause_reattached_download = nil
			f.forget()
			helpers.assert_eq(f.pause(), false, "a monitor nothing can stop is never paused")
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("rolls a refused monitor resume back to the paused state", function()
		for _, case in ipairs({
			{ answer = false, errors = {} },
			{ answer = "resuming", errors = {} },
			{
				answer = Fixture.raises("log gone"),
				errors = { "error Callback 'MLX reattached monitor resume' raised: log gone." },
			},
			{
				answer = function() error(true, 0) end,
				errors = { "error Callback 'MLX reattached monitor resume' raised: true." },
			},
		}) do
			with_startup(function(f)
				boot(f)
				f.fire(0.5)
				f.pause()
				f.forget()
				f.answers.resume_reattached = case.answer
				helpers.assert_eq(f.resume(), false)
				helpers.assert_eq(f.take_calls(), { "resume_reattached", "pause_reattached" })
				helpers.assert_eq(f.take_lines(), case.errors)
				helpers.assert_eq(f.arguments.resume_reattached[1].resume_is_current(), false)
				f.answers.resume_reattached = nil
				helpers.assert_eq(f.resume(), true)
			end)
		end
	end)
end)

helpers.describe("startup reattachment: a pause (3 of 3)", function()
	helpers.it("rolls back when nothing can resume or pause the monitor", function()
		with_startup(function(f)
			boot(f)
			f.fire(0.5)
			f.pause()
			f.forget()
			f.models.resume_reattached_download = nil
			helpers.assert_eq(f.resume(), false)
			helpers.assert_eq(f.take_calls(), { "pause_reattached" })
			f.answers.pause_reattached = Fixture.raises("deaf")
			helpers.assert_eq(f.resume(), false)
			helpers.assert_eq(f.take_lines(),
				{ "error Callback 'MLX reattached monitor resume rollback' raised: deaf." })
			f.models.pause_reattached_download = nil
			f.take_calls()
			helpers.assert_eq(f.resume(), false)
			helpers.assert_eq(f.take_calls(), {})
		end)
	end)

	helpers.it("reads the session again after a pause that lands inside its read", function()
		with_startup(function(f)
			boot(f)
			f.session = function()
				f.owner.pause()
				return '{"log_path":"/tmp/fixture.log"}'
			end
			f.fire(0.5)
			helpers.assert_eq(f.arguments.reattach, nil)
			f.session = '{"log_path":"/tmp/fixture.log"}'
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.live(), { 0.5 })
			f.fire(0.5)
			helpers.assert_eq(f.arguments.reattach[1], { log_path = "/tmp/fixture.log" })
		end)
	end)

	helpers.it("retains the intent of a pause that lands inside the dispatch", function()
		with_startup(function(f)
			local during
			f.answers.reattach = function()
				during = f.pause()
				return true
			end
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(during, false, "the dispatch is still on the stack")
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0.5", "session.open r", "session.close", "reattach", "pause_requirements",
				"pause_reattached", "has_reattached", "pause_reattached",
			})
			helpers.assert_eq(f.owner.pause(), true)
			f.answers.reattach = nil
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.live(), {}, "the paused download resumes; it is not dispatched twice")
		end)
	end)
end)
