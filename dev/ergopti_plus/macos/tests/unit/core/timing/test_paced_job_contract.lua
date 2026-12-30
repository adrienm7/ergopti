--- tests/unit/core/timing/test_paced_job_contract.lua

--- ==============================================================================
--- MODULE: Paced Job Contract
--- DESCRIPTION:
--- Pins the defaults, the refusals, the counters and the outcomes of the slice
--- runner over an injected clock and timer queue: a job that runs past its
--- budget freezes typing, and one that never calls back leaves a window waiting
--- for good.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.timing.engine.paced_job", "core.logger.engine.logger", "core.events.timer_scheduler" }

local function recording_logger(f)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "start", "success", "info", "error" }) do
		logger[level] = function(tag, message, ...)
			f.logs[#f.logs + 1] = { level = level, tag = tag, message = message, args = { ... } }
		end
	end
	return logger
end

--- The levels logged, after proving each line's tag and message.
local function levels(f)
	local list = {}
	for index, line in ipairs(f.logs) do
		helpers.assert_eq(line.tag, "core.timing.engine.paced_job", "line " .. index)
		helpers.assert_true(line.message ~= "", "line " .. index)
		list[index] = line.level
	end
	return table.concat(list, " ")
end

local function with_runner(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { ns = 0, queue = {}, delays = {}, outcomes = {}, cancelled = {}, cancels = 0, logs = {} }
		package.loaded["core.logger.engine.logger"] = recording_logger(f)
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, fn)
				f.delays[#f.delays + 1] = delay
				if f.after then return f.after(delay, fn) end
				local handle = { timer = {} }
				f.queue[#f.queue + 1] = { handle = handle, fn = fn }
				return handle, true
			end,
			cancel = function(handle)
				f.cancels = f.cancels + 1
				f.cancelled[#f.cancelled + 1] = handle
				if f.refuse_cancel then return false end
				handle.timer = nil
				return true
			end,
		}
		local previous = rawget(_G, "hs")
		_G.hs = { timer = { absoluteTime = function() return f.ns end } }
		local ok, err = xpcall(function()
			f.runner = require("core.timing.engine.paced_job")
			f.advance = function(ms) f.ns = f.ns + ms * 1000000 end
			f.run = function()
				local entry = table.remove(f.queue, 1)
				if entry then entry.fn() end
				return entry
			end
			f.start = function(options)
				options.label = options.label or "job"
				options.body = options.body or function() return "result" end
				options.on_done = options.on_done or function(done, result)
					f.outcomes[#f.outcomes + 1] = { done, result }
				end
				return f.runner.start(options)
			end
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

helpers.describe("paced_job: defaults and refused options", function()
	helpers.it("runs 12 ms slices with a 10 ms gap by default", function()
		with_runner(function(f)
			helpers.assert_eq(f.runner.DEFAULT_SLICE_MS, 12)
			helpers.assert_eq(f.runner.DEFAULT_GAP_SEC, 0.01)
			local reached = 0
			f.start({ body = function(pacer)
				f.advance(11.999); pacer.pause(); reached = 1
				f.advance(0.001); pacer.pause(); reached = 2
			end })
			f.run()
			helpers.assert_eq(reached, 1, "the budget is spent at exactly 12 ms")
			helpers.assert_eq(f.delays, { 0.01, 0.01 })
		end)
	end)

	helpers.it("uses the given gap, zero included", function()
		with_runner(function(f)
			f.start({ gap_sec = 0 })
			f.start({ gap_sec = 0.5 })
			helpers.assert_eq(f.delays, { 0, 0.5 })
		end)
	end)

	helpers.it("raises for every malformed option table", function()
		with_runner(function(f)
			local function noop() end
			local invalid = {
				false, {}, { body = noop, on_done = noop }, { label = "", body = noop, on_done = noop },
				{ label = 1, body = noop, on_done = noop }, { label = "a", on_done = noop },
				{ label = "a", body = noop },
				{ label = "a", body = noop, on_done = noop, slice_ms = 0 },
				{ label = "a", body = noop, on_done = noop, slice_ms = -1 },
				{ label = "a", body = noop, on_done = noop, slice_ms = "1" },
				{ label = "a", body = noop, on_done = noop, gap_sec = -0.001 },
				{ label = "a", body = noop, on_done = noop, gap_sec = "0" },
			}
			for index, options in ipairs(invalid) do
				helpers.assert_eq(pcall(f.runner.start, options), false, "case " .. index)
			end
			helpers.assert_eq(f.delays, {})
		end)
	end)
end)

helpers.describe("paced_job: outcomes and counters", function()
	helpers.it("counts slices and keeps the longest one", function()
		with_runner(function(f)
			local job = f.start({ slice_ms = 1, body = function(pacer)
				f.advance(3); pacer.pause()
				f.advance(7); pacer.pause()
				f.advance(2); return 42
			end })
			helpers.assert_eq(job.label, "job")
			helpers.assert_eq(job.state, "scheduled")
			helpers.assert_eq(job.slices, 0)
			helpers.assert_eq(job.max_slice_ms, 0)
			helpers.assert_not_nil(job.timer)
			f.run()
			helpers.assert_eq(job.state, "running")
			helpers.assert_eq(job.max_slice_ms, 3)
			f.run(); f.run()
			helpers.assert_eq(job.slices, 3)
			helpers.assert_eq(job.max_slice_ms, 7)
			helpers.assert_eq(job.state, "done")
			helpers.assert_nil(job.timer)
			helpers.assert_eq(f.outcomes, { { true, 42 } })
			helpers.assert_eq(#f.queue, 0)
		end)
	end)

	helpers.it("reports a failure with the message and the job's traceback", function()
		with_runner(function(f)
			local job = f.start({ body = function() error("boom") end })
			f.run()
			helpers.assert_eq(job.state, "failed")
			helpers.assert_eq(#f.outcomes, 1)
			helpers.assert_eq(f.outcomes[1][1], false)
			helpers.assert_contains(f.outcomes[1][2], "boom")
			helpers.assert_contains(f.outcomes[1][2], "stack traceback")
		end)
	end)

	helpers.it("refuses a pause from outside its own coroutine", function()
		with_runner(function(f)
			local captured
			f.start({ body = function(pacer) captured = pacer end })
			f.run()
			local ok, err = pcall(captured.pause)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "outside its own job")
		end)
	end)
end)

helpers.describe("paced_job: a refused timer", function()
	local refusals = {
		{ "an uncommitted handle", function() return { timer = {} }, false end, 1 },
		{ "no handle", function() return nil, true end, 0 },
		{ "a raising scheduler", function() error("no timers") end, 0 },
	}
	for _, case in ipairs(refusals) do
		helpers.it("refuses to start on " .. case[1], function()
			with_runner(function(f)
				f.after = case[2]
				local job, reason = f.start({})
				helpers.assert_nil(job)
				helpers.assert_eq(reason, "slice timer refused")
				helpers.assert_eq(#f.cancelled, case[3], "a refused handle is released")
				helpers.assert_eq(f.outcomes, {}, "a job that never started does not call back")
			end)
		end)
	end

	helpers.it("fails the running job when the next slice cannot be armed", function()
		with_runner(function(f)
			local job = f.start({ slice_ms = 1, body = function(pacer) f.advance(2); pacer.pause() end })
			f.after = function() return { timer = {} }, "native said no" end
			f.run()
			helpers.assert_eq(job.state, "failed")
			helpers.assert_eq(f.outcomes, { { false, "slice timer refused: native said no" } })
		end)
	end)
end)

helpers.describe("paced_job: cancellation", function()
	helpers.it("stops the pending timer and closes the suspended body", function()
		with_runner(function(f)
			local closed = false
			local job = f.start({ slice_ms = 1, body = function(pacer)
				local guard <close> = setmetatable({}, { __close = function() closed = true end })
				f.advance(2); pacer.pause()
			end })
			f.run()
			local pending = job.timer
			helpers.assert_eq(job.cancel(), true)
			helpers.assert_eq(f.cancelled[#f.cancelled], pending)
			helpers.assert_eq(closed, true)
			helpers.assert_nil(job.timer)
			helpers.assert_eq(job.state, "cancelled")
		end)
	end)

	helpers.it("never starts a job cancelled before its first slice", function()
		with_runner(function(f)
			local ran = false
			local job = f.start({ body = function() ran = true end })
			helpers.assert_eq(job.cancel(), true)
			f.run()
			helpers.assert_eq(ran, false)
			helpers.assert_eq(job.slices, 0)
			helpers.assert_eq(job.state, "cancelled")
		end)
	end)

	helpers.it("stays silent when its own body cancels it", function()
		with_runner(function(f)
			local job
			job = f.start({ body = function() job.cancel(); return "late" end })
			f.run()
			helpers.assert_eq(job.state, "cancelled")
			helpers.assert_eq(f.outcomes, {})
		end)
	end)

	helpers.it("keeps the outcome of a finished job", function()
		with_runner(function(f)
			local job = f.start({})
			f.run()
			helpers.assert_eq(job.cancel(), true)
			helpers.assert_eq(job.state, "done")
			local failed = f.start({ body = function() error("x") end })
			f.run()
			failed.cancel()
			helpers.assert_eq(failed.state, "failed")
		end)
	end)
end)

helpers.describe("paced_job: the log trail", function()
	helpers.it("reports the slices, the longest and the wall time of a finished job", function()
		with_runner(function(f)
			f.advance(100)
			f.start({ slice_ms = 1, body = function(pacer)
				f.advance(3); pacer.pause()
				f.advance(5)
			end })
			f.advance(1)
			f.run(); f.advance(10); f.run()
			helpers.assert_eq(levels(f), "start success")
			helpers.assert_eq(f.logs[2].args, { "job", 2, 5, 19 })
		end)
	end)

	helpers.it("reports a failure and a refused start as errors", function()
		with_runner(function(f)
			f.start({ body = function() error("x") end })
			f.run()
			helpers.assert_eq(levels(f), "start error")
			f.logs = {}
			f.after = function() return nil, false end
			f.start({})
			helpers.assert_eq(levels(f), "start error")
		end)
	end)

	helpers.it("reports the first cancellation only, and none of a finished job", function()
		with_runner(function(f)
			local job = f.start({})
			job.cancel(); job.cancel()
			helpers.assert_eq(levels(f), "start info")
			f.logs = {}
			local finished = f.start({})
			table.remove(f.queue, 1)
			f.run()
			finished.cancel()
			helpers.assert_eq(levels(f), "start success")
		end)
	end)
end)

helpers.describe("paced_job: who is blamed for a refusal", function()
	--- The error of a call made on `line` must name that line.
	local function assert_blames(line, ok, err)
		helpers.assert_eq(ok, false)
		local reported, message = err:match(":(%d+): (.+)")
		helpers.assert_eq(tonumber(reported), line, err)
		helpers.assert_true(message ~= nil and message ~= "")
	end

	helpers.it("names the caller of start()", function()
		with_runner(function(f)
			local bad = { {}, { label = "a", body = print, on_done = print, slice_ms = 0 } }
			for _, options in ipairs(bad) do
				local line
				local ok, err = pcall(function()
					line = debug.getinfo(1, "l").currentline; f.runner.start(options)
				end)
				assert_blames(line, ok, err)
			end
		end)
	end)

	helpers.it("names the caller of pause()", function()
		with_runner(function(f)
			local pacer
			f.start({ body = function(own) pacer = own end })
			f.run()
			local line
			local ok, err = pcall(function()
				line = debug.getinfo(1, "l").currentline; pacer.pause()
			end)
			assert_blames(line, ok, err)
		end)
	end)
end)

helpers.describe("paced_job: timers no longer owned", function()
	helpers.it("cancels only the pending timer, not the delivered ones", function()
		with_runner(function(f)
			local job = f.start({ slice_ms = 1, body = function(pacer)
				f.advance(2); pacer.pause(); f.advance(2); pacer.pause()
			end })
			local first = table.remove(f.queue, 1)
			first.handle.timer = nil
			first.fn()
			local pending = job.timer
			job.cancel()
			helpers.assert_eq(f.cancelled, { pending })
			helpers.assert_eq(f.cancels, 1)
		end)
	end)

	helpers.it("keeps the current timer when only an older one could be stopped", function()
		with_runner(function(f)
			local job = f.start({ slice_ms = 1, body = function(pacer) f.advance(2); pacer.pause() end })
			local older = job.timer
			f.run()
			local current = job.timer
			local scheduler = package.loaded["core.events.timer_scheduler"]
			scheduler.cancel = function(handle)
				if handle == current then return false end
				handle.timer = nil
				return true
			end
			helpers.assert_eq(job.cancel(), false)
			helpers.assert_true(rawequal(job.timer, current))
			helpers.assert_true(older ~= current)
		end)
	end)

	helpers.it("cancels no handle the scheduler never gave", function()
		for _, after in ipairs({ function() return nil, true end, function() error({}) end }) do
			with_runner(function(f)
				f.after = after
				f.start({})
				helpers.assert_eq(f.cancels, 0)
			end)
		end
	end)

	helpers.it("never runs the body of a job whose start was refused", function()
		with_runner(function(f)
			local ran, fire_late = false, nil
			f.after = function(_, fn) fire_late = fn; return { timer = {} }, false end
			f.refuse_cancel = true
			f.start({ body = function() ran = true end })
			fire_late()
			helpers.assert_eq(ran, false)
		end)
	end)

	helpers.it("arms nothing for a job its body cancelled before yielding", function()
		with_runner(function(f)
			local job
			job = f.start({ slice_ms = 1, body = function(pacer)
				job.cancel(); f.advance(2); pacer.pause()
			end })
			f.run()
			helpers.assert_eq(#f.delays, 1)
		end)
	end)
end)

return true
