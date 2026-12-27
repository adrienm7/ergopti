--- tests/unit/gestures/engine/config/test_conflicts_probe.lua

--- ==============================================================================
--- MODULE: System Gesture Preference Processes
--- DESCRIPTION:
--- The four `defaults` processes: what is run, how a refused or broken handle is
--- counted, and how a process that does not exit stays owned until it does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.system_conflicts_fixture")

local RETIRING = "Previous system gesture preference processes are still retiring."
local ALL_OFF = "TrackpadThreeFingerTapGesture = 0;"

--- Makes the first spawned process refuse to start, then lets the others answer.
local function refuse_first_start(env, configure)
	env.on_spawn = function(task, index)
		if index == 1 then task.start_answer = false; if configure then configure(task) end end
		return task.handle
	end
	helpers.assert_eq(env.subject.refresh(), true)
	env.on_spawn = nil
	env.answer(ALL_OFF)
	env.tasks[1].settled = false
	return env.tasks[1]
end

helpers.describe("system gesture preference processes", function()
	helpers.it("runs defaults on the three Trackpad sources and the Dock", function()
		Fixture.with(function(env)
			helpers.assert_eq(env.subject.refresh(), true)
			local run = {}
			for index, task in ipairs(env.tasks) do
				run[index] = task.bin .. " " .. table.concat(task.args, " ")
				helpers.assert_eq(task.starts, 1)
			end
			helpers.assert_eq(run, {
				"/usr/bin/defaults read com.apple.AppleMultitouchTrackpad",
				"/usr/bin/defaults read com.apple.driver.AppleBluetoothMultitouch.trackpad",
				"/usr/bin/defaults -currentHost read -globalDomain",
				"/usr/bin/defaults read com.apple.dock",
			})
		end)
	end)

	helpers.it("answers every waiter, even after one of them raises", function()
		Fixture.with(function(env)
			local calls = {}
			env.subject.refresh(function() error("first waiter") end)
			helpers.assert_eq(env.subject.refresh(function() calls[#calls + 1] = "second" end), true)
			env.subject.refresh()
			helpers.assert_eq(#env.tasks, 4)
			env.answer(ALL_OFF)
			helpers.assert_eq(calls, { "second" })
			local errors = env.texts("error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("^Gesture status callback failed: .*first waiter") ~= nil, errors[1])
		end)
	end)

	helpers.it("counts a spawn that raises or returns no handle as a failed read", function()
		for _, answer in ipairs({ "raise", "nothing", "boolean" }) do
			Fixture.with(function(env)
				env.on_spawn = function(task, index)
					if index ~= 2 then return task.handle end
					task.settled = true
					if answer == "raise" then error("no process") end
					if answer == "boolean" then return false end
					return nil
				end
				local done = 0
				helpers.assert_eq(env.subject.refresh(function() done = done + 1 end), true)
				env.answer(ALL_OFF)
				helpers.assert_eq(done, 1, answer)
				helpers.assert_eq(env.subject.slot_system_state("tap_3"), "unverified", answer)
				helpers.assert_eq(env.subject.restore_all_overrides(), true, answer)
			end)
		end
	end)
end)

helpers.describe("system gesture preference processes that cannot run", function()
	helpers.it("neither starts nor terminates a handle missing part of the contract", function()
		for _, missing in ipairs({ "isSettled", "start", "terminate" }) do
			Fixture.with(function(env)
				env.on_spawn = function(task, index)
					if index == 1 then task.handle[missing] = nil; task.settled = true end
					return task.handle
				end
				env.subject.refresh()
				env.answer(ALL_OFF)
				helpers.assert_eq(env.tasks[1].starts, 0, missing)
				helpers.assert_eq(env.tasks[1].terminations, 0, missing)
				helpers.assert_eq(env.texts("warn"),
					{ "System gesture preferences are unavailable; conflicts remain unverified." }, missing)
				env.on_spawn = nil
				helpers.assert_eq(env.subject.refresh(), true, missing)
			end)
		end
	end)

	helpers.it("does not start a process that already exited", function()
		Fixture.with(function(env)
			env.on_spawn = function(task, index)
				if index == 1 then task.settled = true end
				return task.handle
			end
			env.subject.refresh()
			env.answer(ALL_OFF)
			helpers.assert_eq(env.tasks[1].starts, 0)
			helpers.assert_eq(env.subject.slot_system_state("tap_3"), "unverified")
		end)
	end)

	helpers.it("names the read that could not start and ignores what it says while retiring", function()
		for _, refusal in ipairs({ "false", "truthy", "raise" }) do
			Fixture.with(function(env)
				env.on_spawn = function(task, index)
					if index == 1 then
						if refusal == "false" then task.start_answer = false end
						if refusal == "truthy" then task.start_answer = "yes" end
						task.start_raises = refusal == "raise"
						task.on_terminate = function() task.callback(0, "TrackpadPinch = 1;", "") end
					end
					return task.handle
				end
				env.subject.refresh()
				env.answer(ALL_OFF)
				helpers.assert_eq(env.tasks[1].terminations, 1, refusal)
				helpers.assert_nil(env.subject.native_pinch_enabled(), refusal)
				helpers.assert_eq(env.texts("warn")[1],
					"System gesture settings read 'com.apple.AppleMultitouchTrackpad' could not start.", refusal)
			end)
		end
	end)

	helpers.it("never takes a refused read's absence diagnostic as proof", function()
		for _, broken in ipairs({ "start", "query" }) do
			Fixture.with(function(env)
				env.on_spawn = function(task, index)
					local diagnostic = "Domain " .. Fixture.DOMAINS[index] .. " does not exist"
					if index == 1 then
						task.start_answer = broken ~= "start"
						task.query_raises = broken == "query"
						task.on_terminate = function()
							task.query_raises = false
							task.callback(1, "", diagnostic)
						end
					end
					return task.handle
				end
				env.subject.refresh()
				env.answer(ALL_OFF)
				helpers.assert_eq(env.subject.slot_system_state("tap_3"), "unverified", broken)
				helpers.assert_eq(env.tasks[1].terminations, 1, broken)
				helpers.assert_eq(env.tasks[1].starts, broken == "start" and 1 or 0, broken)
			end)
		end
	end)
end)

helpers.describe("system gesture preference processes being retired", function()
	helpers.it("stops launching and retires the process when shutdown arrives during a spawn", function()
		Fixture.with(function(env)
			env.on_spawn = function(task)
				env.subject.restore_all_overrides()
				return task.handle
			end
			env.subject.refresh()
			helpers.assert_eq(#env.tasks, 1)
			helpers.assert_eq(env.tasks[1].starts, 0)
			helpers.assert_eq(env.tasks[1].terminations, 1)
		end)
	end)

	helpers.it("retires, without starting, a process whose answer already completed the read", function()
		Fixture.with(function(env)
			env.on_spawn = function(task)
				task.callback(0, ALL_OFF, "")
				return task.handle
			end
			env.subject.refresh()
			helpers.assert_eq(env.tasks[4].starts, 0)
			helpers.assert_eq(env.tasks[4].terminations, 1)
			helpers.assert_eq(env.tasks[3].starts, 1)
			helpers.assert_eq(env.tasks[3].terminations, 0)
		end)
	end)

	helpers.it("refuses a new read while a refused process has not exited, then accepts one", function()
		Fixture.with(function(env)
			local task = refuse_first_start(env)
			helpers.assert_eq(env.subject.refresh(), false)
			helpers.assert_eq(env.texts("error"), { RETIRING })
			helpers.assert_eq(#task.observers, 1, "one exit observer")
			helpers.assert_eq(task.terminations, 2, "each attempt asks again")
			task.observers[1]()
			helpers.assert_eq(env.subject.refresh(), true, "the observed exit releases it")
		end)
	end)

	helpers.it("forgets an exited process once and never queries it again", function()
		Fixture.with(function(env)
			local task = refuse_first_start(env)
			task.settled = true
			helpers.assert_eq(env.subject.refresh(), true)
			env.answer(ALL_OFF)
			local queries = task.queries
			helpers.assert_eq(env.subject.refresh(), true)
			env.answer(ALL_OFF)
			helpers.assert_eq(task.queries, queries)
		end)
	end)
end)

helpers.describe("system gesture preference process exits", function()
	helpers.it("accepts an exit that termination produced at once", function()
		Fixture.with(function(env)
			env.on_spawn = function(task, index)
				if index == 1 then
					task.start_answer = false
					task.on_terminate = function() task.settled = true end
				end
				return task.handle
			end
			env.subject.refresh()
			local task, queries = env.tasks[1], env.tasks[1].queries
			helpers.assert_eq(#task.observers, 0, "nothing left to observe")
			env.on_spawn = nil
			env.answer(ALL_OFF)
			helpers.assert_eq(env.subject.refresh(), true)
			helpers.assert_eq(task.queries, queries)
		end)
	end)

	helpers.it("registers the exit observer again only when the first registration failed", function()
		for _, failure in ipairs({ "refused", "raised" }) do
			Fixture.with(function(env)
				local task = refuse_first_start(env, function(first)
					first.observe_answer = failure ~= "refused"
					first.observe_raises = failure == "raised"
				end)
				env.subject.refresh()
				helpers.assert_eq(#task.observers, 2, failure)
				task.observe_answer, task.observe_raises = true, false
				env.subject.refresh()
				env.subject.refresh()
				helpers.assert_eq(#task.observers, 3, failure)
			end)
		end
	end)

	helpers.it("keeps an unsettled process whose handle offers no exit observer", function()
		Fixture.with(function(env)
			local task = refuse_first_start(env, function(first) first.handle.onSettled = nil end)
			helpers.assert_eq(env.subject.refresh(), false)
			helpers.assert_eq(env.subject.refresh(), false)
			task.settled = true
			helpers.assert_eq(env.subject.refresh(), true)
		end)
	end)

	helpers.it("retries every retiring process, not only the first", function()
		Fixture.with(function(env)
			env.on_spawn = function(task, index)
				if index <= 2 then task.start_answer = false end
				return task.handle
			end
			env.subject.refresh()
			env.on_spawn = nil
			env.answer(ALL_OFF)
			env.tasks[1].settled, env.tasks[2].settled = false, false
			helpers.assert_eq(env.subject.refresh(), false)
			helpers.assert_eq(env.tasks[1].terminations, 2)
			helpers.assert_eq(env.tasks[2].terminations, 2)
			env.tasks[1].settled = true
			helpers.assert_eq(env.subject.refresh(), false, "one process is still running")
			env.tasks[2].settled = true
			helpers.assert_eq(env.subject.refresh(), true)
		end)
	end)
end)

helpers.describe("system gesture preference process completions", function()
	helpers.it("completes the read when a refused process never answers", function()
		for _, broken in ipairs({ "start", "query" }) do
			Fixture.with(function(env)
				env.on_spawn = function(task, index)
					if index == 1 then
						task.start_answer = broken ~= "start"
						task.query_raises = broken == "query"
					end
					return task.handle
				end
				local done = 0
				env.subject.refresh(function() done = done + 1 end)
				for index = 2, 4 do env.tasks[index].finish(0, ALL_OFF) end
				helpers.assert_eq(done, 1, broken)
			end)
		end
	end)

	helpers.it("counts each process once however often it answers", function()
		Fixture.with(function(env)
			local done = 0
			env.subject.refresh(function() done = done + 1 end)
			for _ = 1, 4 do env.tasks[1].finish(0, ALL_OFF) end
			helpers.assert_eq(done, 0, "three processes have not answered")
			env.answer(ALL_OFF)
			env.tasks[1].finish(0, ALL_OFF)
			helpers.assert_eq(done, 1)
		end)
	end)

	helpers.it("shuts down cleanly after a spawn that returned false", function()
		Fixture.with(function(env)
			env.on_spawn = function(task, index)
				if index == 1 then task.settled = true; return false end
				return task.handle
			end
			env.subject.refresh()
			for index = 2, 4 do env.tasks[index].settled = true end
			helpers.assert_eq(env.subject.restore_all_overrides(), true)
		end)
	end)

	helpers.it("never terminates a process found exited, and releases one a retry ended", function()
		Fixture.with(function(env)
			local task = refuse_first_start(env)
			task.settled = true
			helpers.assert_eq(env.subject.refresh(), true)
			helpers.assert_eq(task.terminations, 1, "only the first refusal terminated it")
		end)
		Fixture.with(function(env)
			local task = refuse_first_start(env)
			task.on_terminate = function() task.settled = true end
			helpers.assert_eq(env.subject.refresh(), true)
		end)
	end)
end)

helpers.describe("system gesture preference processes at shutdown", function()
	helpers.it("logs a canceled read at shutdown and nothing when there is none", function()
		Fixture.with(function(env)
			helpers.assert_eq(env.subject.restore_all_overrides(), true)
			helpers.assert_eq(env.texts("info"), {})
			env.subject.refresh()
			for _, task in ipairs(env.tasks) do task.on_terminate = function() task.settled = true end end
			helpers.assert_eq(env.subject.restore_all_overrides(), true)
			helpers.assert_eq(env.texts("info"), { "System gesture settings read cancelled during shutdown." })
			for _, task in ipairs(env.tasks) do helpers.assert_eq(task.terminations, 1) end
		end)
	end)

	helpers.it("leaves alone at shutdown a handle it could not ever own", function()
		for _, missing in ipairs({ "isSettled", "terminate" }) do
			Fixture.with(function(env)
				local terminated, queried = 0, 0
				env.on_spawn = function(_, index)
					if index ~= 1 then return env.tasks[index].handle end
					local handle = {
						start = function() return true end,
						isSettled = function() queried = queried + 1; return false end,
						terminate = function() terminated = terminated + 1; return false end,
					}
					handle[missing] = nil
					return handle
				end
				env.subject.refresh()
				for index = 2, 4 do env.tasks[index].settled = true end
				helpers.assert_eq(env.subject.restore_all_overrides(), true, missing)
				helpers.assert_eq(terminated + queried, 0, missing)
			end)
		end
	end)
end)

helpers.describe("system gesture preference notices", function()
	helpers.it("asks for no notification when the waiter is false", function()
		for _, order in ipairs({ { false }, { nil, false } }) do
			Fixture.with(function(env)
				local calls = 0
				env.subject.refresh(order[1])
				env.subject.refresh(order[2])
				env.subject.refresh(function() calls = calls + 1 end)
				env.answer(ALL_OFF)
				helpers.assert_eq(calls, 1)
				helpers.assert_eq(env.texts("error"), {})
			end)
		end
	end)

	helpers.it("lets no repeated exit notice of an earlier retirement release a later one", function()
		Fixture.with(function(env)
			env.on_spawn = function(task, index)
				if index == 1 then task.start_answer = false end
				return task.handle
			end
			env.subject.refresh()
			local task = env.tasks[1]
			task.observers[1]()
			env.subject.restore_all_overrides()
			for index = 2, 4 do env.tasks[index].settled = true end
			task.observers[1]()
			env.on_spawn = nil
			helpers.assert_eq(env.subject.refresh(), false, "the process retired again has not exited")
			task.observers[#task.observers]()
			helpers.assert_eq(env.subject.refresh(), true)
		end)
	end)
end)
