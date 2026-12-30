--- tests/unit/metrics/engine/physical/capture/test_stop_inside_calls.lua

--- ==============================================================================
--- MODULE: A Capture Stopped From Inside Its Own Calls (macOS)
--- DESCRIPTION:
--- The user may turn the metrics off while the capture is starting a task,
--- handing over its clock or reporting a loss. Such a stop is never lost, never
--- announced before the call that is running has ended, and is announced once.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

local STOPPED = "Physical capture session stopped."
local STOPPING = "Stopping physical capture session…"
local VERIFYING = "Physical capture session verifying its owned executable."

--- Records the lifecycle lines of the owner: `tag level message`.
local function journal()
	local logger, lines = package.loaded["core.logger.engine.logger"], {}
	for _, level in ipairs({ "start", "info", "success" }) do
		logger[level] = function(tag, message) lines[#lines + 1] = tag .. " " .. level .. " " .. message end
	end
	return lines
end

--- Counts the journal lines that carry `message`.
local function count(lines, message)
	local total = 0
	for _, line in ipairs(lines) do
		if line:find(message, 1, true) then total = total + 1 end
	end
	return total
end

--- Runs `act(task)` when the native task `index` is created.
local function on_task(observed, controls, index, act)
	controls.on_spawn = function(task)
		if #observed.tasks == index then act(task) end
	end
end

helpers.describe("the lifecycle lines of a capture", function()
	helpers.it("tell its whole life once, under one name", function()
		with_capture(function(capture, observed, controls)
			local lines = journal()
			capture.init(controls.dependencies)
			capture.start(controls.options)
			capture.stop()
			capture.stop()
			observed.tasks[1].settle()
			local own = {}
			for _, line in ipairs(lines) do
				if line:find("keystats.physical_capture ", 1, true) == 1 then own[#own + 1] = line:sub(27) end
			end
			helpers.assert_eq(own, { "start Initializing dormant physical capture owner…",
				"success Dormant physical capture owner initialized.", "info " .. VERIFYING,
				"start " .. STOPPING, "success " .. STOPPED })
		end)
	end)
end)

helpers.describe("a stop asked while a task is created", function()
	helpers.it("is announced once, and asks nothing of a task that is already over", function()
		for _, index in ipairs({ 1, 2 }) do
			for _, over in ipairs({ true, false }) do
				with_capture(function(capture, observed, controls)
					local lines = journal()
					on_task(observed, controls, index, function(task)
						if over then task.state = "settled" end
						capture.stop()
					end)
					capture.init(controls.dependencies)
					capture.start(controls.options)
					if index == 2 then controls.verified() end
					helpers.assert_eq({ capture.status().state, observed.tasks[index].stops, observed.tasks[index].started },
						{ "stopped", over and 0 or 1, nil })
					helpers.assert_eq(count(lines, STOPPED), 1)
				end)
			end
		end
	end)

	helpers.it("asks again at once for an accounting release refused the first time", function()
		for _, index in ipairs({ 1, 2 }) do
			with_capture(function(capture, observed, controls)
				local release, refused = controls.mode.release, false
				controls.mode.release = function(...)
					if not refused then refused = true; return false end
					return release(...)
				end
				on_task(observed, controls, index, function() capture.stop() end)
				capture.init(controls.dependencies)
				capture.start(controls.options)
				if index == 2 then controls.verified() end
				helpers.assert_eq({ refused, capture.status().state }, { true, "stopped" })
				helpers.assert_eq(controls.mode.credit_source(), "legacy")
			end)
		end
	end)
end)

helpers.describe("a stop asked while the clock task starts", function()
	helpers.it("waits for that start to end before it is announced", function()
		for _, outcome in ipairs({ "accepted", "refused", "raised" }) do
			for _, settles in ipairs({ true, false }) do
				with_capture(function(capture, observed, controls)
					local heard, inside = 0, nil
					on_task(observed, controls, 2, function(task)
						function task.start()
							task.state = "running"
							local answer = { capture.stop(function() heard = heard + 1 end) }
							if settles then task.settle() end
							inside = { answer, heard, capture.status().state, capture.status().settled }
							if outcome == "raised" then error("start refused", 0) end
							return outcome == "accepted"
						end
					end)
					capture.init(controls.dependencies)
					capture.start(controls.options)
					controls.verified()
					helpers.assert_eq(inside, { { false, "pending" }, 0, "stopping", false }, outcome)
					if not settles then
						helpers.assert_eq({ heard, capture.status().state }, { 0, "stopping" }, outcome)
						observed.tasks[2].settle()
					end
					helpers.assert_eq({ heard, capture.status().state }, { 1, "stopped" }, outcome)
					helpers.assert_eq({ #observed.clocks, #observed.tasks }, { 0, 2 })
				end)
			end
		end
	end)
end)

helpers.describe("a stop asked while the clock is handed over", function()
	helpers.it("is announced after its receiver has answered", function()
		with_capture(function(capture, observed, controls)
			local heard, inside = 0, nil
			controls.dependencies.clock_ready = function()
				inside = { { capture.stop(function() heard = heard + 1 end) }, heard, capture.status().state }
				return true
			end
			capture.init(controls.dependencies)
			capture.start(controls.options)
			controls.verified()
			controls.clocked()
			helpers.assert_eq(inside, { { false, "pending" }, 0, "stopping" })
			helpers.assert_eq({ heard, capture.status().state, #observed.tasks }, { 1, "stopped", 2 })
		end)
	end)
end)

helpers.describe("a stop asked by the observer of the completed baseline", function()
	--- Stops the capture inside its baseline observer, and returns what it saw there.
	local function stopped(capture, observed, controls)
		local inside
		controls.dependencies.baseline_ready = function()
			inside = { { capture.stop() }, observed.tasks[3].stops, controls.mode.credit_source() }
			return true
		end
		capture.init(controls.dependencies)
		capture.start(controls.options)
		controls.verified()
		controls.open()
		return inside
	end

	helpers.it("ends the stream after the observer, and counts nothing from then on", function()
		with_capture(function(capture, observed, controls)
			helpers.assert_eq(stopped(capture, observed, controls), { { false, "pending" }, 0, "stream" })
			helpers.assert_eq({ observed.tasks[3].stops, controls.mode.credit_source() }, { 1, "gap" })
			helpers.assert_eq({ capture.status().state, observed.errors }, { "stopping", {} })
			observed.tasks[3].settle()
			helpers.assert_eq(capture.status(), { state = "stopped", settled = true })
		end)
	end)

	helpers.it("keeps a refused interruption owed until the next stop", function()
		with_capture(function(capture, observed, controls)
			local interrupt, refuse = controls.mode.interrupt, true
			controls.mode.interrupt = function(...)
				if refuse then return false end
				return interrupt(...)
			end
			stopped(capture, observed, controls)
			refuse = false
			observed.tasks[3].settle()
			helpers.assert_eq(capture.status(), { state = "stopping", settled = false })
			helpers.assert_eq(controls.mode.credit_source(), "stream")
			helpers.assert_eq(capture.stop(), true)
			helpers.assert_eq(capture.status(), { state = "stopped", settled = true })
			helpers.assert_eq(controls.mode.credit_source(), "legacy")
		end)
	end)
end)

helpers.describe("a stop asked by the observer of a failure", function()
	helpers.it("waits for it, whatever ends inside it", function()
		with_capture(function(capture, observed, controls)
			local heard, inside = 0, nil
			controls.dependencies.on_verdict = function()
				local task = observed.tasks[1]
				inside = { { capture.stop(function() heard = heard + 1 end) }, task.stops }
				task.settle()
				inside[3], inside[4] = capture.status().state, heard
				return true
			end
			on_task(observed, controls, 1, function(task) function task.start() return false end end)
			capture.init(controls.dependencies)
			helpers.assert_eq(capture.start(controls.options), false)
			helpers.assert_eq(inside, { { false, "pending" }, 0, "stopping", 0 })
			helpers.assert_eq({ heard, capture.status().state }, { 1, "stopped" })
		end)
	end)

	helpers.it("stays a stop when the observer then refuses the failure", function()
		with_capture(function(capture, observed, controls)
			controls.dependencies.on_verdict = function() capture.stop(); return false end
			capture.init(controls.dependencies)
			capture.start(controls.options)
			controls.verified()
			controls.open()
			observed.tasks[3].done(1)
			helpers.assert_eq({ capture.status().state, capture.status().reason }, { "stopping", "capture_failed" })
		end)
	end)
end)

helpers.describe("a stop asked while the accounting changes", function()
	helpers.it("waits for the interruption during which the stream ends", function()
		with_capture(function(capture, observed, controls)
			capture.init(controls.dependencies)
			capture.start(controls.options)
			controls.verified()
			controls.open()
			local interrupt, inside = controls.mode.interrupt, nil
			controls.mode.interrupt = function(...)
				local settled, message = pcall(observed.tasks[3].settle)
				inside = { settled, message, capture.status().state }
				return interrupt(...)
			end
			helpers.assert_eq(capture.stop(), true)
			helpers.assert_eq(inside, { true, nil, "stopping" })
			helpers.assert_eq(controls.mode.credit_source(), "legacy")
		end)
	end)

	helpers.it("verifies nothing when it came with the selection or with its report", function()
		for _, moment in ipairs({ "selection", "refused selection", "report" }) do
			with_capture(function(capture, observed, controls)
				local lines, heard = journal(), 0
				local function stop() capture.stop(function() heard = heard + 1 end) end
				if moment == "report" then
					package.loaded["core.logger.engine.logger"].info = function(_, message)
						if message == VERIFYING then stop() end
					end
				else
					local select = controls.mode.select_stream
					controls.mode.select_stream = function(...)
						stop()
						return moment == "selection" and select(...)
					end
				end
				capture.init(controls.dependencies)
				helpers.assert_eq(capture.start(controls.options), false, moment)
				helpers.assert_eq({ heard, #observed.tasks, count(lines, STOPPED), count(lines, VERIFYING) },
					{ 1, 0, 1, 0 }, moment)
				helpers.assert_eq(controls.mode.credit_source(), "legacy", moment)
				helpers.assert_eq(capture.status().settled, true, moment)
			end)
		end
	end)
end)
