--- tests/unit/ai/ui/menu/startup/test_startup_reattachment.lua

--- ==============================================================================
--- MODULE: Startup Download Reattachment
--- DESCRIPTION:
--- Follows the MLX download a Hammerspoon reload interrupted: the session file
--- the real startup controller reads, the manager dispatch, who owns the work
--- after an ambiguous answer, and its fate across the AI switch and a pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup
local FOUND = "info Active download session found after reload — reattaching."
local SESSION_READ = { "session.open r", "session.close" }

--- Builds a controller whose reattachment owns nothing beyond the download.
local function boot(f)
	f.state.llm_model = nil
	return f.boot()
end





-- =======================================
-- =======================================
-- ======= 1/ Session And Dispatch =======
-- =======================================
-- =======================================

helpers.describe("startup reattachment: the session file", function()
	helpers.it("hands the exact session to the manager and refreshes the menu", function()
		with_startup(function(f)
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0.5", "session.open r", "session.close", "reattach", "has_reattached", "deps.menu",
			})
			helpers.assert_eq(f.arguments.reattach[1], { log_path = "/tmp/fixture.log" })
			helpers.assert_eq(f.take_lines(), { FOUND })
			helpers.assert_eq(f.idle(), false, "the manager owns a live download")
			helpers.assert_eq(f.arguments.reattach[2].is_current(), true)
			helpers.assert_eq(f.arguments.reattach[2].on_terminal(), true)
			helpers.assert_eq(f.idle(), true, "its end releases the startup scope")
		end)
	end)

	helpers.it("does nothing without a usable session", function()
		for _, session in ipairs({ "{broken", "3", '{"log_path":4}', "{}", "null" }) do
			with_startup(function(f)
				f.session = session
				boot(f)
				f.fire(0.5)
				helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", table.unpack(SESSION_READ) }, session)
				for _, line in ipairs(f.take_lines()) do helpers.assert_true(line ~= FOUND, session) end
				helpers.assert_eq(f.idle(), true, session)
			end)
		end
		with_startup(function(f)
			f.session = false
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", "session.open r" })
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("only reports a session the manager cannot reattach", function()
		with_startup(function(f)
			f.models.reattach_download = nil
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", table.unpack(SESSION_READ) })
			helpers.assert_eq(f.take_lines(), { FOUND })
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("reports a session file that raises, then lets the boot go on", function()
		with_startup(function(f)
			f.session = Fixture.raises("disk gone")
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines(), { "error MLX reattachment callback failed: disk gone." })
			helpers.assert_eq(f.idle(), true)
			helpers.assert_eq(f.owner.pause(), true, "no callback stays on the stack")
		end)
	end)

	helpers.it("drops a session read under another epoch or an unreadable gate", function()
		for _, change in ipairs({
			function(f) f.epoch = 7 end,
			function(f) f.paused = true end,
			function(f) f.paused = Fixture.raises("gate lost") end,
		}) do
			with_startup(function(f)
				boot(f)
				f.session = function()
					change(f)
					return '{"log_path":"/tmp/fixture.log"}'
				end
				f.fire(0.5)
				helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", table.unpack(SESSION_READ) })
				helpers.assert_eq(f.take_lines(), {})
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)

	helpers.it("leaves the menu alone when nothing can refresh it", function()
		with_startup(function(f)
			f.ctx.deps.update_menu = nil
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines(), { FOUND })
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("reports a menu refresh that raises and keeps the download", function()
		with_startup(function(f)
			f.answers["deps.menu"] = Fixture.raises("no menu")
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines("error"),
				{ "error Callback 'MLX reattachment menu refresh' raised: no menu." })
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("reattaches without script control and without menu dependencies", function()
		with_startup(function(f)
			f.ctx.deps = nil
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0.5", "session.open r", "session.close", "reattach", "has_reattached",
			})
			helpers.assert_eq(f.arguments.reattach[2].is_current(), true)
		end)
	end)

	helpers.it("reattaches under a script control without epoch or pause state", function()
		with_startup(function(f)
			f.script_control.get_pause_epoch = nil
			f.script_control.is_paused = nil
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines(), { FOUND })
			helpers.assert_eq(f.arguments.reattach[2].is_current(), true)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Ambiguous Ownership =======
-- ======================================
-- ======================================

helpers.describe("startup reattachment: an ambiguous dispatch", function()
	helpers.it("compensates a refused dispatch that may own work", function()
		for _, case in ipairs({
			{ answer = false, shown = "false" },
			{ answer = Fixture.silent, shown = "nil" },
			{ answer = "started", shown = "started" },
			{ answer = Fixture.raises("spawn failed"), shown = "spawn failed" },
			{ answer = function() error(true, 0) end, shown = "true" },
		}) do
			with_startup(function(f)
				f.answers.reattach = case.answer
				boot(f)
				f.fire(0.5)
				helpers.assert_eq(f.take_calls(), {
					"timer.cancel 0.5", "session.open r", "session.close", "reattach", "has_reattached", "pause_reattached",
				}, case.shown)
				local errors = f.take_lines("error")
				helpers.assert_eq(errors[#errors],
					"error MLX download reattachment was refused or superseded: " .. case.shown .. ".")
				helpers.assert_eq(f.arguments.reattach[2].is_current(), false, "refused work never continues")
				helpers.assert_eq(f.idle(), false, "the compensated owner stays until its terminal")
			end)
		end
	end)

	helpers.it("names the dispatch that raised", function()
		with_startup(function(f)
			f.answers.reattach = Fixture.raises("spawn failed")
			f.answers.has_reattached = Fixture.raises("probe failed")
			f.answers.pause_reattached = Fixture.raises("stop failed")
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines("error"), {
				"error Callback 'MLX download reattachment dispatch' raised: spawn failed.",
				"error Callback 'MLX reattachment ownership probe' raised: probe failed.",
				"error Callback 'MLX reattachment refusal compensation' raised: stop failed.",
				"error MLX download reattachment was refused or superseded: spawn failed.",
			})
		end)
	end)

	helpers.it("owns nothing once the manager proves it kept nothing", function()
		with_startup(function(f)
			f.answers.reattach = false
			f.answers.has_reattached = false
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0.5", "session.open r", "session.close", "reattach", "has_reattached",
			})
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("keeps the owner when the probe proves nothing", function()
		for _, probe in ipairs({ Fixture.silent, "no", Fixture.raises("probe failed"), function() error(false, 0) end }) do
			with_startup(function(f)
				f.answers.has_reattached = probe
				boot(f)
				f.fire(0.5)
				helpers.assert_eq(f.idle(), false)
			end)
		end
		with_startup(function(f)
			f.models.has_reattached_download = nil
			f.models.pause_reattached_download = nil
			f.answers.reattach = false
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", "session.open r", "session.close", "reattach" })
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("owns nothing when the download ended during its own dispatch", function()
		for _, probe in ipairs({ true, "none" }) do
			with_startup(function(f)
				if probe == "none" then f.models.has_reattached_download = nil end
				f.answers.reattach = function(_, opts) return opts.on_terminal() end
				boot(f)
				f.fire(0.5)
				helpers.assert_eq(f.idle(), true)
				helpers.assert_eq(f.take_lines("error"), {})
			end)
		end
	end)

	helpers.it("never takes an unreadable epoch for a real one", function()
		with_startup(function(f)
			f.epoch = 1
			boot(f)
			f.fire(0.5)
			local opts = f.arguments.reattach[2]
			helpers.assert_eq(opts.is_current(), true)
			f.epoch = Fixture.raises("no epoch")
			helpers.assert_eq(opts.is_current(), false)
		end)
	end)

	helpers.it("stops currency when the epoch or the public gate moves on", function()
		with_startup(function(f)
			boot(f)
			f.fire(0.5)
			local opts = f.arguments.reattach[2]
			f.epoch = 1
			helpers.assert_eq(opts.is_current(), false)
			f.epoch = 0
			f.paused = true
			helpers.assert_eq(opts.is_current(), false)
			f.paused = false
			f.epoch = Fixture.raises("no epoch")
			helpers.assert_eq(opts.is_current(), false, "an unreadable epoch matches none")
			f.epoch = 0
			f.paused = true
			f.paused = false
			helpers.assert_eq(opts.is_current(), true)
			f.owner.pause()
			helpers.assert_eq(opts.is_current(), false, "the owner's own fence, before the public bit")
		end)
	end)

	helpers.it("adopts the epoch of a pause rolled back during the dispatch", function()
		with_startup(function(f)
			f.answers.reattach = function()
				f.epoch = f.epoch + 1
				return true
			end
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.arguments.reattach[2].is_current(), true)
			helpers.assert_eq(f.take_lines(), { FOUND })
		end)
	end)

	helpers.it("supersedes a dispatch that ended under a committed pause", function()
		with_startup(function(f)
			f.answers.reattach = function()
				f.epoch = f.epoch + 1
				f.paused = true
				return true
			end
			boot(f)
			f.fire(0.5)
			f.paused = false
			helpers.assert_eq(f.arguments.reattach[2].is_current(), false)
			helpers.assert_eq(f.take_lines("error"),
				{ "error MLX download reattachment was refused or superseded: true." })
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 3/ AI Switch =======
-- ============================
-- ============================

helpers.describe("startup reattachment: the AI switch", function()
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
				"error Startup timer 'reattach' could not be armed: nil.",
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
-- ======= 4/ Pause =======
-- ========================
-- ========================

helpers.describe("startup reattachment: a pause", function()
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
			helpers.assert_eq(f.pause(), false, "a monitor nothing can stop is never paused")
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
