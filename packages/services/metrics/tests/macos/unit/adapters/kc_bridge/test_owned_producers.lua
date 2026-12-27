--- tests/unit/metrics/adapters/kc_bridge/test_owned_producers.lua

--- ==============================================================================
--- MODULE: Karabiner Ledger Producers
--- DESCRIPTION:
--- metrics.adapters.kc_bridge owns one watcher and at most one continuation. A
--- refusal of either is recovered from, so that no key waits for ever and no
--- retired producer reads the ledger.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")

-- Longer than one drain window, shorter than two.
local BURST = 250

--- Schedules by hand: mode is "queue", "refuse" or "immediate".
local function make_scheduler()
	local scheduler = { mode = "queue", queue = {}, delays = {}, cancel_answers = true }
	function scheduler.after(delay, callback)
		scheduler.delays[#scheduler.delays + 1] = delay
		local handle = { fired = false }
		if scheduler.mode == "refuse" then return handle, false end
		if scheduler.mode == "immediate" then
			handle.fired = true
			callback()
			return handle, true
		end
		scheduler.queue[#scheduler.queue + 1] = function() handle.fired = true; callback() end
		return handle, true
	end
	function scheduler.cancel()
		if scheduler.cancel_answers == "raise" then error("busy timer") end
		return scheduler.cancel_answers
	end
	function scheduler.deliver()
		local due = scheduler.queue
		scheduler.queue = {}
		for _, callback in ipairs(due) do callback() end
	end
	return scheduler
end

--- Runs a scenario on a loaded bridge over the hand-driven scheduler.
local function with_bridge(callback)
	fixture.with_context(function(ctx)
		ctx.scheduler = make_scheduler()
		package.loaded["core.events.timer_scheduler"] = ctx.scheduler
		ctx.bridge, ctx.errors = ctx.load(), {}
		package.loaded["core.logger.engine.logger"].error = function(_, message, ...)
			ctx.errors[#ctx.errors + 1] = string.format(message, ...)
		end
		function ctx.init()
			return ctx.bridge.init({}, nil, {}, {}, function() return false end)
		end
		--- Appends one burst and delivers its watcher event.
		function ctx.burst()
			ctx.append(("a\n"):rep(BURST - 1) .. "a")
			ctx.watcher_callback()
		end
		function ctx.drained() return ctx.bridge.get_stats().drained_total end
		callback(ctx)
	end)
end

--- Makes the ledger's reader answer something else during one call.
local function with_reader(answer, body)
	local real = io.open
	io.open = function(path, mode, ...)
		if mode == "r" then return answer() end
		return real(path, mode, ...)
	end
	local ok, failure = pcall(body)
	io.open = real
	if not ok then error(failure, 0) end
end

helpers.describe("KC ledger watcher ownership", function()
	helpers.it("keeps its running watcher when started again", function()
		with_bridge(function(ctx)
			helpers.assert_eq(ctx.init(), true)
			helpers.assert_eq(ctx.bridge.start(), true)
			helpers.assert_eq(#ctx.watchers, 1)
			helpers.assert_true(ctx.watchers[1].active, "a second start must not silence the ledger")
		end)
	end)

	helpers.it("stops each watcher once", function()
		with_bridge(function(ctx)
			ctx.init()
			local stops, stop = 0, ctx.watchers[1].stop
			ctx.watchers[1].stop = function() stops = stops + 1; return stop() end
			helpers.assert_eq(ctx.bridge.stop(), true)
			helpers.assert_eq(ctx.bridge.start(), true)
			helpers.assert_eq(ctx.bridge.stop(), true)
			helpers.assert_eq(stops, 1)
			helpers.assert_eq(ctx.watchers[2].active, false)
		end)
	end)

	helpers.it("starts after a watcher the system had refused to build", function()
		for _, build in ipairs({ function() error("no stream") end, function() return nil end, function() return false end }) do
			with_bridge(function(ctx)
				ctx.init()
				ctx.bridge.stop()
				local new = _G.hs.pathwatcher.new
				_G.hs.pathwatcher.new = build
				helpers.assert_eq(ctx.bridge.start(), false)
				_G.hs.pathwatcher.new = new
				helpers.assert_eq(ctx.bridge.start(), true)
				ctx.append("a")
				ctx.watcher_callback()
				helpers.assert_eq(ctx.drained(), 1)
			end)
		end
	end)

	helpers.it("never reads the ledger for a watcher whose start was refused", function()
		with_bridge(function(ctx)
			local new, refused = _G.hs.pathwatcher.new, nil
			_G.hs.pathwatcher.new = function(_, callback)
				refused = callback
				return { start = function() error("start cause") end, stop = function() end }
			end
			helpers.assert_eq(ctx.init(), false)
			helpers.assert_contains(table.concat(ctx.errors, "\n"), "start cause")
			_G.hs.pathwatcher.new = new
			helpers.assert_eq(ctx.bridge.start(), true)
			ctx.append("a")
			refused()
			helpers.assert_eq(ctx.drained(), 0)
			ctx.watcher_callback()
			helpers.assert_eq(ctx.drained(), 1)
		end)
	end)
end)

helpers.describe("KC ledger continuation ownership", function()
	helpers.it("continues a burst at once, not after a delay that would lengthen its holds", function()
		with_bridge(function(ctx)
			ctx.init()
			ctx.burst()
			ctx.scheduler.deliver()
			helpers.assert_eq(ctx.scheduler.delays, { 0 })
			helpers.assert_eq(ctx.drained(), BURST)
		end)
	end)

	helpers.it("continues the next burst after a refused or an already finished continuation", function()
		for _, mode in ipairs({ "refuse", "immediate" }) do
			with_bridge(function(ctx)
				ctx.init()
				ctx.scheduler.mode = mode
				ctx.burst()
				ctx.scheduler.mode = "queue"
				ctx.burst()
				while #ctx.scheduler.queue > 0 do ctx.scheduler.deliver() end
				helpers.assert_eq(ctx.drained(), 2 * BURST, mode)
			end)
		end
	end)

	helpers.it("continues bursts again after a stop canceled one", function()
		with_bridge(function(ctx)
			ctx.init()
			ctx.burst()
			local before = ctx.drained()
			helpers.assert_eq(ctx.bridge.stop(), true)
			ctx.scheduler.queue = {}
			helpers.assert_eq(ctx.bridge.start(), true)
			ctx.burst()
			ctx.scheduler.deliver()
			helpers.assert_eq(ctx.drained(), before + BURST)
		end)
	end)

	helpers.it("answers a stop as incomplete while the continuation refuses to be canceled", function()
		for _, answer in ipairs({ false, "raise" }) do
			with_bridge(function(ctx)
				ctx.init()
				ctx.burst()
				ctx.scheduler.cancel_answers = answer
				helpers.assert_eq(ctx.bridge.stop(), false)
				if answer == "raise" then
					helpers.assert_contains(table.concat(ctx.errors, "\n"), "busy timer")
				end
				helpers.assert_eq(ctx.bridge.start(), false)
				helpers.assert_eq(#ctx.watchers, 1)
				ctx.scheduler.cancel_answers = true
				helpers.assert_eq(ctx.bridge.start(), true)
			end)
		end
	end)

	helpers.it("schedules nothing for a ledger it cannot open or measure", function()
		local answers = {
			function() return nil, "absent", 2 end,
			function() return nil, "denied", 13 end,
			function() return { seek = function() return nil, "no size" end, close = function() return true end } end,
		}
		with_bridge(function(ctx)
			ctx.init()
			for _, answer in ipairs(answers) do with_reader(answer, ctx.watcher_callback) end
			helpers.assert_eq(ctx.scheduler.delays, {}, "a refused read must not be retried in a loop")
		end)
	end)
end)
