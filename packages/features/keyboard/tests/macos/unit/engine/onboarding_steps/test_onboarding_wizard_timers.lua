--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_wizard_timers.lua

--- ==============================================================================
--- MODULE: Karabiner First-Run Wizard Timers
--- DESCRIPTION:
--- Pins how the wizard of keyboard/engine/runtime/onboarding.lua owns its one
--- timer: what happens when macOS refuses to arm or cancel it, when a stop or a
--- new run arrives in the middle, and what is logged each time.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local KEY = "karabiner.onboarding."
local WAITING = { KEY .. "ext_waiting", "info" }
local TIMEOUT = { KEY .. "ext_timeout", "warning" }
local PENDING = ": exact onboarding timer cleanup remains pending — "

--- Runs a scenario whose wizard waits for the extension's approval once
--- world.wizard() is called.
--- @param run function fn(world, scheduler).
local function waiting(run)
	World.run({}, function(world)
		world.checks = 0
		world.onboarding.health_check = function()
			world.checks = world.checks + 1
			return { all_ok = false, ke_installed = true, grabber_present = true, grabber_running = true,
				sysext_activated = false }
		end
		world.onboarding.is_sysext_activated = function() world.looks = (world.looks or 0) + 1; return world.ready == true end
		world.onboarding.open_system_extensions_pane = function() end
		world.wizard = function()
			world.choices[#world.choices + 1] = KEY .. "btn_open_settings"
			return world.onboarding.run_first_run_wizard()
		end
		run(world, require("core.events.timer_scheduler"))
	end)
end

--- The error messages of a scenario.
--- @param world table Scenario world.
--- @return table messages Messages, without level and tag, cut at their first line.
local function errors(world)
	local prefix, out = "error|" .. World.TAG .. "|", {}
	for index, line in ipairs(World.level(world.lines, "error")) do
		out[index] = line:sub(#prefix + 1):match("^[^\n]*")
	end
	return out
end

--- Makes the scheduler refuse its next cancellations.
--- @param scheduler table Timer scheduler double.
--- @param refusals number How many are refused.
local function refuse_cancels(scheduler, refusals)
	local cancel = scheduler.cancel
	scheduler.cancel = function(handle)
		if refusals > 0 then
			refusals = refusals - 1
			return false
		end
		return cancel(handle)
	end
end





-- =================================
-- =================================
-- ======= 1/ Arming A Timer =======
-- =================================
-- =================================

helpers.describe("karabiner wizard timers: arming", function()
	helpers.it("tries three times to arm the wait, then says it gave up", function()
		for _, case in ipairs({
			{ function() return "handle", true end, "poll_until: onboarding timer acquisition failed — handle." },
			{ function() return nil, true end, "poll_until: onboarding timer acquisition failed — nil." },
			{ function() error("no run loop", 0) end, "poll_until: onboarding timer acquisition failed — no run loop" },
		}) do
			waiting(function(world, scheduler)
				local attempts = 0
				scheduler.every = function() attempts = attempts + 1; return case[1]() end
				helpers.assert_nil(world.wizard())
				helpers.assert_eq(attempts, 3)
				helpers.assert_eq(errors(world), { case[2], case[2], case[2] })
				helpers.assert_eq(world.notices, { WAITING, TIMEOUT })
				helpers.assert_eq(world.onboarding.stop(), true, "no timer is left")
			end)
		end
	end)

	helpers.it("says which timer function is missing", function()
		waiting(function(world, scheduler)
			scheduler.every = nil
			world.wizard()
			local message = "poll_until: TimerScheduler.every is unavailable."
			helpers.assert_eq(errors(world), { message, message, message })
			helpers.assert_eq(world.notices, { WAITING, TIMEOUT })
		end)
	end)

	helpers.it("cancels a timer that was created but not confirmed, then arms the next", function()
		waiting(function(world, scheduler)
			local every, attempts = scheduler.every, 0
			scheduler.every = function(...)
				attempts = attempts + 1
				local handle = every(...)
				return handle, attempts > 1
			end
			world.wizard()
			helpers.assert_eq(attempts, 2)
			helpers.assert_eq(world.calls.timers[1].cancelled, true)
			helpers.assert_eq(world.calls.timers[2].cancelled, false)
			helpers.assert_eq(world.notices, { WAITING })
			world.ready = true
			world.calls.timers[1].callback()
			helpers.assert_eq(#world.notices, 1, "a canceled timer's tick reads nothing")
			world.calls.timers[2].callback()
			helpers.assert_eq(world.notices[2], { KEY .. "ext_activated", "success" })
		end)
	end)
end)

helpers.describe("karabiner wizard timers: unconfirmed timers", function()
	helpers.it("arms nothing more while an unconfirmed timer cannot be canceled", function()
		waiting(function(world, scheduler)
			local every = scheduler.every
			scheduler.every = function(...) return (every(...)), false end
			refuse_cancels(scheduler, 5)
			world.wizard()
			helpers.assert_eq(#world.calls.timers, 1)
			local rollback = "poll_until acquisition rollback"
			helpers.assert_eq(errors(world), {
				rollback .. PENDING .. "false.", rollback .. ": onboarding timer cleanup attempt 1/3 refused.",
				rollback .. PENDING .. "false.", rollback .. ": onboarding timer cleanup attempt 2/3 refused.",
				rollback .. PENDING .. "false.", rollback .. ": onboarding timer cleanup attempt 3/3 refused.",
				"poll_until: onboarding timer acquisition failed — " .. tostring(world.calls.timers[1]) .. ".",
			})
			world.lines = {}
			world.calls.timers[1].callback()
			local stale = "poll_until stale callback"
			helpers.assert_eq(errors(world), {
				stale .. PENDING .. "false.", stale .. ": onboarding timer cleanup attempt 1/3 refused.",
				stale .. PENDING .. "false.", stale .. ": onboarding timer cleanup attempt 2/3 refused.",
			})
			helpers.assert_eq(world.calls.timers[1].cancelled, true, "its own tick cancels it")
			helpers.assert_nil(world.looks)
			helpers.assert_eq(#world.notices, 2)
		end)
	end)

	helpers.it("ignores a tick that comes before the timer is confirmed", function()
		waiting(function(world, scheduler)
			local every = scheduler.every
			scheduler.every = function(delay, fn)
				fn()
				return every(delay, fn)
			end
			world.wizard()
			helpers.assert_nil(world.looks)
			helpers.assert_eq(errors(world), {})
			helpers.assert_eq(world.calls.timers[1].cancelled, false)
			world.calls.timers[1].callback()
			helpers.assert_eq(world.looks, 1)
		end)
	end)

	helpers.it("arms one continuation when an install answers twice", function()
		World.run({ choices = { KEY .. "btn_install_now", "common.later" } }, function(world)
			world.onboarding.health_check = function() return { all_ok = false } end
			world.onboarding.install_karabiner_elements = function(callback) callback(true); callback(true) end
			world.onboarding.run_first_run_wizard()
			helpers.assert_eq(#world.calls.timers, 1)
			helpers.assert_eq(world.calls.timers[1].cancelled, false)
			World.assert_logged(world, "error",
				"post-install wizard continuation: onboarding timer sibling rejected while an active owner exists.")
			helpers.assert_eq(#world.dialogs, 2, "the second answer goes on at once")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Stops And Reruns =======
-- ===================================
-- ===================================

helpers.describe("karabiner wizard timers: stops", function()
	helpers.it("cancels the wait and reads nothing more", function()
		waiting(function(world)
			world.wizard()
			helpers.assert_eq(world.onboarding.stop(), true)
			helpers.assert_eq(world.calls.timers[1].cancelled, true)
			world.calls.timers[1].callback()
			helpers.assert_nil(world.looks)
			helpers.assert_eq(world.notices, { WAITING })
		end)
	end)

	helpers.it("answers that the timer stays when it cannot be canceled, then cancels it later", function()
		for _, joins in ipairs({ true, false }) do
			waiting(function(world, scheduler)
				world.wizard()
				refuse_cancels(scheduler, 3)
				local answer = {}
				local accepted = world.onboarding.stop(joins and function(ok, detail) answer = { ok, detail } end or nil)
				helpers.assert_eq(accepted, joins)
				helpers.assert_eq(answer, joins and { false, "onboarding-stop-incomplete" } or {})
				helpers.assert_eq(errors(world), {
					"M.stop" .. PENDING .. "false.", "M.stop: onboarding timer cleanup attempt 1/3 refused.",
					"M.stop" .. PENDING .. "false.", "M.stop: onboarding timer cleanup attempt 2/3 refused.",
					"M.stop" .. PENDING .. "false.", "M.stop: onboarding timer cleanup attempt 3/3 refused.",
					"Onboarding timer stop incomplete; exact cleanup debt retained for retry.",
				})
				answer = nil
				helpers.assert_eq(world.onboarding.stop(function(ok, detail) answer = { ok, detail } end), true)
				helpers.assert_eq(answer, { true, "onboarding-stopped" }, "an earlier failure is not repeated")
			end)
		end
	end)

	helpers.it("logs a cancellation that raised", function()
		waiting(function(world, scheduler)
			world.wizard()
			scheduler.cancel = function() error("no run loop", 0) end
			helpers.assert_eq(world.onboarding.stop(), false)
			helpers.assert_eq(errors(world)[1], "M.stop" .. PENDING .. "no run loop")
		end)
	end)
end)

helpers.describe("karabiner wizard timers: stops in the middle", function()
	helpers.it("answers a timer that stays only once the install has ended too", function()
		waiting(function(world, scheduler)
			world.wizard()
			local task = World.advance(world, "download")
			local answers = {}
			local cancel, poll = scheduler.cancel, world.calls.timers[1]
			scheduler.cancel = function(handle) if handle == poll then return false end return cancel(handle) end
			world.onboarding.stop(function(ok, detail) answers[#answers + 1] = { ok, detail } end)
			helpers.assert_eq(answers, {})
			World.assert_last_line(world, "debug",
				"Onboarding stop is awaiting installer terminal before reporting timer failure.")
			World.assert_logged(world, "error",
				"Onboarding timer stop incomplete; exact cleanup debt retained for retry.")
			task:complete(15, "", "")
			helpers.assert_eq(answers, { { false, "onboarding-stop-incomplete" } })
			scheduler.cancel = cancel
			helpers.assert_eq(world.onboarding.stop(function(ok, detail) answers[2] = { ok, detail } end), true)
			helpers.assert_eq(answers[2], { true, "onboarding-stopped" })
		end)
	end)

	helpers.it("cancels at its next tick a wait that was stopped while being armed", function()
		waiting(function(world, scheduler)
			local every = scheduler.every
			local settled
			scheduler.every = function(...)
				settled = world.onboarding.stop()
				return every(...)
			end
			world.wizard()
			helpers.assert_eq(settled, false, "the timer being armed is not settled")
			helpers.assert_eq(errors(world)[1], "M.stop: onboarding timer cleanup attempt 1/3 refused.")
			helpers.assert_eq(world.notices, { WAITING })
			helpers.assert_eq(world.calls.timers[1].cancelled, false)
			refuse_cancels(scheduler, 1)
			world.lines = {}
			world.calls.timers[1].callback()
			helpers.assert_eq(errors(world), { "poll_until stale epoch" .. PENDING .. "false.",
				"poll_until stale epoch: onboarding timer cleanup attempt 1/3 refused." })
			helpers.assert_eq(world.calls.timers[1].cancelled, true)
			helpers.assert_nil(world.looks)
		end)
	end)
end)

helpers.describe("karabiner wizard timers: restarts", function()
	helpers.it("tells nobody a wait stopped while it was failing to arm", function()
		waiting(function(world, scheduler)
			local attempts = 0
			scheduler.every = function()
				attempts = attempts + 1
				world.onboarding.stop()
				return nil, false
			end
			world.wizard()
			helpers.assert_eq(attempts, 1, "a stopped wizard arms nothing more")
			helpers.assert_eq(world.notices, { WAITING })
		end)
	end)

	helpers.it("starts a new run in place of the old one", function()
		waiting(function(world, scheduler)
			world.wizard()
			world.wizard()
			helpers.assert_eq(world.calls.timers[1].cancelled, true)
			helpers.assert_eq(world.calls.timers[2].cancelled, false)
			helpers.assert_eq(world.checks, 2)
			refuse_cancels(scheduler, 3)
			helpers.assert_eq(world.wizard(), false)
			helpers.assert_eq(world.checks, 2, "nothing is asked while the old timer stays")
			local message = "run_first_run_wizard replacement"
			helpers.assert_eq(errors(world)[1], message .. PENDING .. "false.")
			helpers.assert_eq(errors(world)[6], message .. ": onboarding timer cleanup attempt 3/3 refused.")
			world.ready = true
			world.calls.timers[2].callback()
			helpers.assert_nil(world.looks, "the replaced wait reads nothing")
			helpers.assert_eq(world.calls.timers[2].cancelled, true)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Its Callbacks =======
-- ================================
-- ================================

helpers.describe("karabiner wizard timers: callbacks", function()
	helpers.it("goes on after a wait whose timer would not stop at first", function()
		waiting(function(world, scheduler)
			world.wizard()
			world.ready = true
			refuse_cancels(scheduler, 1)
			world.calls.timers[1].callback()
			helpers.assert_eq(errors(world), { "poll_until terminal" .. PENDING .. "false.",
				"poll_until terminal: onboarding timer cleanup attempt 1/3 refused." })
			helpers.assert_eq(world.calls.timers[2].delay, 1)
			refuse_cancels(scheduler, 1)
			world.lines = {}
			world.calls.timers[2].callback()
			helpers.assert_eq(errors(world)[1], "post-system-extension wizard continuation completion" .. PENDING .. "false.")
			helpers.assert_eq(world.checks, 2)
			world.calls.timers[2].callback()
			helpers.assert_eq(world.checks, 2, "a continuation runs once")
		end)
	end)

	helpers.it("logs what raised after the wait and in the continuation", function()
		waiting(function(world)
			world.wizard()
			world.ready = true
			world.calls.timers[1].callback()
			world.onboarding.health_check = function() error("probe gone", 0) end
			world.calls.timers[2].callback()
			helpers.assert_eq(errors(world), { "post-system-extension wizard continuation callback failed: probe gone" })
		end)
		waiting(function(world, scheduler)
			world.wizard()
			world.ready = true
			scheduler.after = nil
			world.onboarding.health_check = function() error("probe gone", 0) end
			world.calls.timers[1].callback()
			helpers.assert_eq(errors(world)[4], "poll_until terminal callback failed: probe gone")
		end)
		waiting(function(world, scheduler)
			scheduler.every = nil
			local i18n = require("core.i18n.engine.i18n")
			local get = i18n.get
			i18n.get = function(key) if key == TIMEOUT[1] then error("no text", 0) end return get(key) end
			world.wizard()
			helpers.assert_eq(errors(world)[4], "poll_until acquisition failure callback failed: no text")
		end)
	end)
end)

helpers.describe("karabiner wizard timers: nested outcomes", function()
	helpers.it("tells one outcome when a look ends the wait it runs in", function()
		waiting(function(world, scheduler)
			local depth = 0
			world.onboarding.is_sysext_activated = function()
				depth = depth + 1
				if depth == 1 then world.calls.timers[1].callback() end
				return true
			end
			world.wizard()
			refuse_cancels(scheduler, 3)
			world.calls.timers[1].callback()
			helpers.assert_eq(depth, 2)
			helpers.assert_eq(world.notices, { WAITING, { KEY .. "ext_activated", "success" } })
			helpers.assert_eq(world.calls.timers[1].cancelled, true)
			helpers.assert_eq(#world.calls.timers, 2, "one continuation")
			helpers.assert_eq(world.checks, 1)
			world.calls.timers[2].callback()
			helpers.assert_eq(world.checks, 2, "the second answer does not lose the continuation")
		end)
	end)

	helpers.it("still tries to cancel a wait that ended twice", function()
		waiting(function(world, scheduler)
			local depth = 0
			world.onboarding.is_sysext_activated = function()
				depth = depth + 1
				if depth == 1 then world.calls.timers[1].callback() end
				return true
			end
			world.wizard()
			scheduler.cancel = function() return false end
			world.calls.timers[1].callback()
			local logged = errors(world)
			helpers.assert_eq(logged[#logged], "poll_until duplicate terminal" .. PENDING .. "false.")
			helpers.assert_eq(#world.calls.timers, 1)
		end)
	end)

	helpers.it("does nothing for a wizard stopped by the notification or the cancellation it caused", function()
		waiting(function(world)
			world.wizard()
			world.ready = true
			package.loaded["core.ui.engine.notifications"].notify = function() world.onboarding.stop() end
			world.calls.timers[1].callback()
			helpers.assert_eq(#world.calls.timers, 1, "no continuation is armed")
			helpers.assert_eq(world.checks, 1)
		end)
		waiting(function(world, scheduler)
			world.wizard()
			world.ready = true
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				scheduler.cancel = cancel
				world.onboarding.stop()
				return cancel(handle)
			end
			world.calls.timers[1].callback()
			helpers.assert_eq(world.notices, { WAITING })
			helpers.assert_eq(#world.calls.timers, 1)
		end)
		waiting(function(world, scheduler)
			world.wizard()
			world.ready = true
			world.calls.timers[1].callback()
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				scheduler.cancel = cancel
				world.onboarding.stop()
				return cancel(handle)
			end
			world.calls.timers[2].callback()
			helpers.assert_eq(world.checks, 1)
		end)
	end)
end)
