--- tests/unit/keyboard/engine/lease_controller/test_controller_timers.lua

--- ==============================================================================
--- MODULE: Lease Controller Timer Cleanup
--- DESCRIPTION:
--- A timer whose cancellation the system refuses is named, kept and canceled
--- again at the next occasion, and never acts on its generation meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")

--- Leads a rig to each kind of armed timer, then retires it.
local OWNERS = {
	{
		label = "Lease ACK timer", delay = 11.5,
		arm = function(_, controller) controller.start() end,
		retire = function(rig) rig.tasks[1].out("READY\n") end,
	},
	{
		label = "Lease heartbeat timer", delay = 5,
		arm = function(rig) rig:ready() end,
		retire = function(_, controller) controller.stop() end,
	},
	{
		label = "Lease heartbeat retry timer", delay = 1,
		arm = function(rig)
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
		end,
		retire = function(_, controller) controller.pause() end,
	},
	{
		label = "Lease heartbeat retry timer", delay = 1,
		arm = function(rig)
			rig:ready()
			rig:fire(5)
			rig.tasks[1].out("PING_FAILED 1\n")
		end,
		retire = function(_, controller) controller.stop() end,
	},
	{
		label = "Lease keepalive timer", delay = 5,
		arm = function(rig, controller)
			controller.start()
			rig:fire(11.5)
		end,
		retire = function(rig) rig.tasks[1].out("READY\n") end,
	},
	{
		label = "Lease fallback retry timer", delay = 1,
		arm = function(rig, controller)
			rig:ready()
			controller.stop()
			rig.tasks[1].exit(0, "", "")
			rig.tasks[2].exit(1, "", "busy")
		end,
		retire = function(rig) rig.tasks[1].out("STOPPED\n") end,
	},
}

--- Refuses every cancellation of one timer until it is allowed again.
--- @param timer table Timer handle.
--- @param refusal string|boolean "raise" or the port's answer.
--- @return table control `calls` counts the attempts, `healthy` allows the next one.
local function refuse_cancel(timer, refusal)
	local control = { calls = 0, healthy = false }
	local scheduler = package.loaded["core.events.timer_scheduler"]
	local cancel = scheduler.cancel
	scheduler.cancel = function(candidate)
		if candidate ~= timer then return cancel(candidate) end
		control.calls = control.calls + 1
		if control.healthy then return cancel(candidate) end
		if refusal == "raise" then error("timer port raised", 0) end
		return refusal
	end
	return control
end

--- Keeps the reports about one timer.
--- @param rig table
--- @return string[] reports
local function errors_seen(rig)
	local reports = {}
	for _, event in ipairs(rig.trace) do
		if event.log == "error" then reports[#reports + 1] = event.message end
	end
	return reports
end





helpers.describe("lease controller refused cancellation", function()
	helpers.it("names the timer and retries it until the system accepts", function()
		for _, owner in ipairs(OWNERS) do
			for _, refusal in ipairs({ false, "raise", "yes" }) do
				Rig.run_ready(function(rig, controller)
					owner.arm(rig, controller)
					local control = refuse_cancel(rig:timer(owner.delay), refusal)
					rig:forget()
					owner.retire(rig, controller)
					local reports = errors_seen(rig)
					helpers.assert_true(#reports >= 1 and #reports == control.calls,
						owner.label .. ": every refused attempt is reported, seen " .. #reports)
					for _, report in ipairs(reports) do
						helpers.assert_true(report:find("^" .. owner.label .. " cancellation failed") ~= nil, report)
						helpers.assert_true(report:find(refusal == "raise" and "port raised" or tostring(refusal), 1, true) ~= nil,
							report)
					end
					local calls = control.calls
					controller.status()
					helpers.assert_eq(control.calls, calls + 1, owner.label .. " is still owned")
					control.healthy = true
					controller.status()
					controller.status()
					helpers.assert_eq(control.calls, calls + 2, owner.label .. " is forgotten once canceled")
				end)
			end
		end
	end)

	helpers.it("retries a refused cancellation at every later step of the lease", function()
		for _, step in ipairs({
			{ "refresh_liveness", function(controller) controller.refresh_liveness() end, 1 },
			{ "pause", function(controller) controller.pause() end, 2 },
			{ "stop", function(controller) controller.stop() end, 4 },
			{ "stop_exact", function(controller) controller.stop_exact("no token") end, 1 },
			{ "stop_exact of the live one", function(controller) controller.stop_exact(Rig.TOKENS.A) end, 5 },
			{ "refused launch", function(controller, rig)
				controller.stop()
				rig.tasks[1].out("STOPPED\n")
				rig.start_answers = { false }
				controller.start()
			end, 8 },
			{ "acknowledged pause", function(controller, rig)
				controller.pause()
				rig.tasks[1].out("PAUSED\n")
			end, 4 },
			{ "answered ping", function(controller, rig)
				controller.refresh_liveness()
				rig.tasks[1].out("PONG 1\n")
			end, 3 },
			{ "worker failure", function(_, rig) rig.tasks[1].out("HELLO\n") end, 2 },
		}) do
			Rig.run_ready(function(rig, controller)
				controller.start()
				local control = refuse_cancel(rig:timer(11.5), false)
				rig.tasks[1].out("READY\n")
				local calls = control.calls
				step[2](controller, rig)
				helpers.assert_eq(control.calls - calls, step[3], step[1] .. " cancels before each timer it touches")
			end)
		end
	end)
end)





helpers.describe("lease controller refused cancellation of several timers", function()
	helpers.it("retries every kept timer, not only the last one", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			local heartbeat = rig:timer(5)
			controller.pause()
			local deadline = rig:timer(4.5)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local healthy = scheduler.cancel
			scheduler.cancel = function() return false end
			controller.stop()
			scheduler.cancel = healthy
			rig:forget()
			controller.status()
			rig:expect("both are canceled in one pass, the newest first", { "cancel 4.5s", "cancel 5s" })
			helpers.assert_eq(heartbeat.canceled and deadline.canceled, true)
			controller.status()
			rig:expect("and forgotten", {})
		end)
	end)

	helpers.it("never lets a timer it could not cancel act", function()
		for _, owner in ipairs(OWNERS) do
			Rig.run_ready(function(rig, controller)
				owner.arm(rig, controller)
				local timer = rig:timer(owner.delay)
				refuse_cancel(timer, false)
				owner.retire(rig, controller)
				rig:forget()
				timer.fire()
				rig:expect(owner.label .. " is inert", {})
			end)
		end
	end)
end)





helpers.describe("lease controller refused rollback", function()
	helpers.it("keeps a timer that was never committed until it is canceled", function()
		for _, case in ipairs({
			{ "Lease ACK timer", "after 11.5s", function(_, controller) controller.start() end },
			{ "Lease heartbeat timer", "every 5s", function(rig) rig:ready() end },
			{ "Lease keepalive timer", "every 5s", function(rig, controller)
				controller.start()
				rig:fire(11.5)
			end },
			{ "Lease heartbeat retry timer", "after 1s", function(rig)
				rig:ready()
				rig:fire(5)
				rig.tasks[1].out("PING_FAILED 1\n")
			end },
			{ "Lease fallback retry timer", "after 1s", function(rig, controller)
				rig:ready()
				controller.stop()
				rig.tasks[1].exit(0, "", "")
				rig.tasks[2].exit(1, "", "busy")
			end },
		}) do
			Rig.run_ready(function(rig, controller)
				rig.timer_faults[case[2]] = "uncommitted"
				local refused
				local scheduler = package.loaded["core.events.timer_scheduler"]
				local cancel = scheduler.cancel
				local verb = case[2]:match("^%a+")
				local arm = scheduler[verb]
				scheduler[verb] = function(...)
					local timer, committed = arm(...)
					if not committed then refused = timer end
					return timer, committed
				end
				scheduler.cancel = function(timer) if timer == refused then return false end return cancel(timer) end
				case[3](rig, controller)
				local named = 0
				for _, report in ipairs(errors_seen(rig)) do
					if report:find("^" .. case[1] .. " cancellation failed") then named = named + 1 end
				end
				helpers.assert_true(named >= 1, case[1] .. " is named")
				scheduler.cancel = cancel
				controller.status()
				helpers.assert_eq(refused.canceled, true, case[1] .. " is canceled at the next occasion")
				rig:forget()
				controller.status()
				rig:expect(case[1] .. " is forgotten", {})
			end)
		end
	end)
end)
