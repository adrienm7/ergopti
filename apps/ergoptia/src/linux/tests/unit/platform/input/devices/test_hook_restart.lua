--- tests/unit/platform/input/devices/test_hook_restart.lua

--- ==============================================================================
--- MODULE: What Follows A Restarted Keyboard Hook
--- DESCRIPTION:
--- A step after the start that raises never leaves a running hook whose restart
--- counts as failed: on the last attempt, that verdict ended the daemon.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.platform.input_devices_fixture")
local Restart = helpers.fresh_module("platform.input.hook_restart")
local Supervisor = helpers.fresh_module("platform.input.hook_supervisor")

--- A restart over a recorded hook; `answers` replaces a port's answer.
local function session(answers)
	local s = { events = {}, running = false }
	local function step(name, default)
		return function(...)
			s.events[#s.events + 1] = name
			local answer = answers[name]
			if answer == nil then return default end
			if type(answer) == "function" then return answer(...) end
			return answer
		end
	end
	local started = step("start", true)
	s.options = { onDesync = step("forget") }
	s.hook = {
		start = function(options)
			s.broker = options.outputBroker
			local answer = started()
			s.running = answer == true and not answers.dead
			return answer
		end,
		isRunning = function() return s.running end,
		isRecovering = function() return false end,
		last_stop = function() return nil end,
		emergency_stop = function(why) s.running = false; s.stopped = why end,
	}
	s.restart = Restart.of({ hook = s.hook, start_options = s.options, publish = step("publish", true),
		reopen_output = answers.reopen ~= "none" and step("reopen", true) or nil,
		output_broker = function() return "broker" end })
	return s
end

local function raises() error("boom", 0) end

helpers.describe("keyboard hook restart", function()
	helpers.it("reopens the output, starts, publishes, then forgets the text", function()
		local s = session({})
		helpers.assert_eq({ s.restart() }, { true })
		helpers.assert_eq({ s.events, s.broker }, { { "reopen", "start", "publish", "forget" }, "broker" })
		s = session({ reopen = "none" })
		helpers.assert_eq({ s.restart() }, { true })
		helpers.assert_eq(s.events, { "start", "publish", "forget" }, "nothing to reopen without the grab")
	end)

	helpers.it("goes no further than the step refused", function()
		for _, case in ipairs({
			{ { reopen = false }, "the uinput output channel could not be reopened", { "reopen" } },
			{ { start = false }, "start refused", { "reopen", "start" } },
			{ { dead = true }, "start refused", { "reopen", "start" } },
		}) do
			local s = session(case[1])
			helpers.assert_eq({ s.restart() }, { false, case[2] })
			helpers.assert_eq(s.events, case[3])
			helpers.assert_nil(s.stopped)
		end
	end)

	helpers.it("stops the hook whose capture was not published, refused or raised", function()
		for _, case in ipairs({ { false, "capture publication refused" }, { raises, "capture publication raised: boom" } }) do
			local s = session({ publish = case[1] })
			helpers.assert_eq({ s.restart() }, { false, case[2] })
			helpers.assert_eq({ s.running, s.stopped }, { false, "capture publication refused after a restart" })
			helpers.assert_eq(s.events, { "reopen", "start", "publish" })
		end
	end)

	helpers.it("keeps the hook that runs on the last attempt when the text cannot be forgotten", function()
		local now, attempts = 0, 0
		local s = session({ forget = raises, start = function()
			attempts = attempts + 1
			return attempts == #Supervisor.RESTART_BACKOFF_MS
		end })
		local supervisor = Supervisor.new({ hook = s.hook, now_ms = function() return now end, restart = s.restart })
		local state
		local lines = Fixture.log_lines(function()
			state = supervisor.poll()
			for _, pause in ipairs(Supervisor.RESTART_BACKOFF_MS) do
				now = now + pause
				state = supervisor.poll()
			end
		end)
		helpers.assert_eq({ state, supervisor.attempts(), s.running }, { "restarted", #Supervisor.RESTART_BACKOFF_MS, true })
		local told = 0
		for _, line in ipairs(lines) do
			if line.text == "The text before the restart could not be forgotten: boom." then told = told + 1 end
		end
		helpers.assert_eq(told, 1)
	end)
end)
