--- tests/unit/keyboard/engine/lease_controller/test_controller_second_signals.lua

--- ==============================================================================
--- MODULE: Lease Controller Second Signals
--- DESCRIPTION:
--- A signal may come twice, too late, or from inside the step that retires it. Each
--- one is judged once: it neither repeats a step nor answers another request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")

local REVOKER = "/helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A"

--- Lists the client callbacks heard since the last comparison.
--- @param rig table
--- @return string heard
local function heard(rig)
	local lines = {}
	for _, event in ipairs(rig.trace) do
		if event.text and event.text:find(" -> ", 1, true) then lines[#lines + 1] = event.text end
	end
	rig:forget()
	return table.concat(lines, "; ")
end

--- Runs an action from inside the next timer the controller arms.
--- @param verb string "after" or "every".
--- @param action function
local function while_arming(verb, action)
	local scheduler = package.loaded["core.events.timer_scheduler"]
	local arm = scheduler[verb]
	scheduler[verb] = function(...)
		scheduler[verb] = arm
		local timer, committed = arm(...)
		action()
		return timer, committed
	end
end





helpers.describe("lease controller late signals of a fence", function()
	helpers.it("waits for every generation when one that gave up stops late", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			controller.stop("first")
			controller.start()
			controller.stop("second", rig:client("stopped"))
			rig.start_answers = { false, false, false }
			rig.tasks[1].exit(0, "", "")
			rig:fire(1)
			rig:fire(1)
			helpers.assert_eq(select(2, controller.status()).fallback_exhausted, true)
			rig:forget()
			rig.tasks[1].out("STOPPED\n")
			helpers.assert_eq(heard(rig), "lease.phase -> phase stopping A", "the second generation still writes")
			rig.tasks[2].out("STOPPED\n")
			helpers.assert_eq(heard(rig),
				"lease.phase -> phase idle nil; lease.stop -> stopped false fallback-retry-exhausted")
		end)
	end)

	helpers.it("starts one revoker for a retry timer that fires twice", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig.tasks[1].out("HELLO\n")
			rig.tasks[2].exit(1, "", "busy")
			local retry = rig:timer(1)
			rig:forget()
			retry.fire()
			retry.fire()
			rig:expect("the second firing is not a third attempt", {
				"warn | A | unknown watchdog protocol line: HELLO", "spawn 3 " .. REVOKER,
			})
		end)
	end)

	helpers.it("cancels a refused retry timer once, even when STOPPED is read late", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.stop("disabled", rig:client("stopped"))
			rig.tasks[1].exit(0, "", "")
			rig.timer_faults["after 1s"] = "uncommitted"
			rig:forget()
			rig.tasks[2].exit(1, "", "busy")
			rig.tasks[1].out("STOPPED\n")
			rig:expect("the rolled back timer is no timer of the generation", {
				"error | A | 1 | busy", "after 1s", "cancel 1s", "error | A | invalid handle",
				"error | A | 1 | fallback-retry-unavailable",
				"lease.stop -> stopped false fallback-retry-unavailable",
				"cancel 7s", "lease.phase -> phase idle nil",
			})
		end)
	end)
end)





--- Leads to each timer the controller arms: the port's verb, the steps before it,
--- then the step that arms it.
local ARMED = {
	{ "ACK", "after", function() end, function(_, controller) controller.start() end },
	{ "heartbeat", "every", function(_, controller) controller.start() end,
		function(rig) rig.tasks[1].out("READY\n") end },
	{ "keepalive", "every", function(_, controller) controller.start() end, function(rig) rig:fire(11.5) end },
	{ "heartbeat retry", "after", function(rig) rig:ready(); rig:fire(5) end,
		function(rig) rig.tasks[1].out("PING_FAILED 1\n") end },
	{ "fallback retry", "after", function(rig) rig:ready(); rig.tasks[1].out("HELLO\n") end,
		function(rig) rig.tasks[2].exit(1, "", "busy") end },
}

helpers.describe("lease controller timer port that raises a table", function()
	helpers.it("takes the error for no timer to cancel", function()
		for _, case in ipairs(ARMED) do
			Rig.run_ready(function(rig, controller)
				case[3](rig, controller)
				local scheduler = package.loaded["core.events.timer_scheduler"]
				local refusal, canceled = { delay = 0 }, false
				local arm, cancel = scheduler[case[2]], scheduler.cancel
				scheduler[case[2]] = function()
					scheduler[case[2]] = arm
					error(refusal)
				end
				scheduler.cancel = function(timer)
					canceled = canceled or timer == refusal
					return cancel(timer)
				end
				case[4](rig, controller)
				helpers.assert_eq(scheduler[case[2]], arm, case[1] .. " timer was asked for")
				helpers.assert_eq(canceled, false, case[1] .. " error is no timer")
			end)
		end
	end)
end)





helpers.describe("lease controller stop overtaken by other signals", function()
	helpers.it("tells a queued pause that the stop superseded it when STOPPED is read early", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started", function() rig.tasks[1].out("STOPPED\n") end))
			controller.pause(rig:client("paused"))
			rig:forget()
			controller.stop("disabled", rig:client("stopped"))
			helpers.assert_eq(heard(rig), table.concat({
				"lease.phase -> phase stopping A", "lease.start -> started false stopped-before-ready",
				"lease.phase -> phase idle nil", "lease.stop -> stopped true stopped",
				"lease.command -> paused false lease-stopping",
			}, "; "))
		end)
	end)

	helpers.it("tells a queued resume of the stop, not of the pause asked before it", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			controller.pause(rig:client("paused", function()
				controller.pause()
				controller.stop("disabled")
			end))
			controller.resume(rig:client("resumed"))
			rig:forget()
			rig.tasks[1].out("PAUSED\n")
			helpers.assert_eq(heard(rig), table.concat({
				"lease.phase -> phase paused A", "lease.pause -> paused true paused",
				"lease.phase -> phase stopping A", "lease.command -> resumed false generation-stopping",
			}, "; "))
		end)
	end)

	helpers.it("pings no worker from a tick queued before the wait was retired", function()
		for _, ending in ipairs({
			function(_, controller) controller.stop("disabled") end,
			function(rig) rig.tasks[1].out("HELLO\n") end,
		}) do
			Rig.run_ready(function(rig, controller)
				controller.start()
				rig:fire(11.5)
				local tick = rig:timer(5)
				rig.clock = rig.clock + 5
				rig.cancel_answers = { function() tick.fire(); return true end }
				rig:forget()
				ending(rig, controller)
				for _, event in ipairs(rig.trace) do
					helpers.assert_true((event.text or ""):find("PING", 1, true) == nil, "written: " .. tostring(event.text))
				end
			end)
		end
	end)

	helpers.it("sends no heartbeat retry that a pause replaced", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
			local retry = rig:timer(1)
			controller.pause()
			rig.tasks[1].out("PAUSED\n")
			rig:forget()
			retry.fire()
			rig:expect("the acknowledged pause already proved the worker", {})
		end)
	end)

	helpers.it("sends no heartbeat from a tick queued before the stop retired its timer", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			local tick = rig:timer(5)
			rig.cancel_answers = { function() tick.fire(); return true end }
			rig:forget()
			rig:call("stop", "disabled")
			rig:expect("only STOP is written", {
				"cancel 5s", "lease.phase -> phase stopping A", "info | A | disabled",
				"write 1 STOP\\n", "after 7s", "stop = true",
			})
		end)
	end)
end)





helpers.describe("lease controller signals that come while a wait is armed", function()
	helpers.it("judges no worker whose answer was read while its deadline was armed", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			while_arming("after", function() rig.tasks[1].out("PONG 1\n") end)
			controller.refresh_liveness()
			rig:forget()
			rig:fire(4.5)
			rig:expect("the deadline has nothing left to judge", {})
			helpers.assert_eq(controller.status(), "active")
		end)
	end)

	helpers.it("writes one keepalive while the output probe starts", function()
		Rig.run_ready(function(rig, controller)
			controller.start()
			rig.turn_answers = { function()
				rig.clock = rig.clock + 5
				rig:timer(5).fire()
				return true
			end }
			rig:forget()
			rig:fire(11.5)
			rig:expect("a tick before the probe is there waits for the next one", {
				"write 1 PING 1\\n", "info | A | PING 1", "every 5s", "after 120s",
				"turn Karabiner lease A", "debug | A | READY",
			})
		end)
	end)
end)





helpers.describe("lease controller phase after an earlier failure", function()
	helpers.it("answers the end of the newest generation, not the refusal before it", function()
		Rig.run_ready(function(rig, controller)
			rig.start_answers = { false }
			controller.start()
			helpers.assert_eq(controller.status(), "failed")
			controller.start()
			controller.stop("disabled")
			rig:forget()
			controller.stop("again")
			rig:expect("nothing is idle while the worker still writes", {})
			rig.tasks[2].out("STOPPED\n")
			helpers.assert_eq(controller.status(), "idle")
			controller.start()
			rig.tasks[3].out("HELLO\n")
			rig.tasks[4].exit(0, "", "")
			helpers.assert_eq(controller.status(), "failed")
		end)
	end)

	helpers.it("keeps the newest guardian answer when an old probe is canceled", function()
		Rig.run_ready(function(rig, controller)
			local oldest = controller.probe_guardian_status(rig:client("oldest"))
			controller.probe_guardian_status(rig:client("older"))
			controller.probe_guardian_status(rig:client("newest"))
			oldest.terminate()
			rig:forget()
			rig.tasks[3].exit(0, "ready\n", "")
			helpers.assert_eq(heard(rig), "guardian status probe -> newest ready nil")
		end)
	end)

	helpers.it("keeps the newest guardian answer when the launch it replaced is refused", function()
		Rig.run_ready(function(rig, controller)
			rig.start_answers = { function()
				controller.probe_guardian_status(rig:client("older"))
				controller.probe_guardian_status(rig:client("newest"))
				return false
			end }
			controller.probe_guardian_status(rig:client("refused"))
			rig:forget()
			rig.tasks[3].exit(0, "ready\n", "")
			helpers.assert_eq(heard(rig), "guardian status probe -> newest ready nil")
		end)
	end)
end)
