--- tests/unit/ai/engine/runtime/test_servers_warmup.lua

--- ==============================================================================
--- MODULE: Ollama Warmup Ownership And Refusal Tests
--- DESCRIPTION:
--- Drives the warmup chain over a hand-fired scheduler and scripted transports:
--- refused ports, stale callbacks, a target that changes while a chain waits,
--- malformed transports, and the shutdown that releases the ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local Policy = require("ai.engine.ollama.local_model_policy")

local SUBJECT = "ai.engine.local_servers.warmup"
local LOGGER = "core.logger.engine.shim"
local INITIAL_SEC = Timings.ms("llm", "warmup_initial_delay_ms") / 1000
local BASE_SEC = Timings.ms("llm", "warmup_retry_base_ms") / 1000
local ORIGIN = "http://127.0.0.1:11434"

--- Loads an unbound module over a recording logger and runs one scenario.
--- @param scenario function Receives (Warmup, world).
local function run(scenario)
	local held_subject, held_logger = package.loaded[SUBJECT], package.loaded[LOGGER]
	local world = { armed = {}, requests = {}, logs = {}, changed = 0, target = { origin = ORIGIN, model = "qwen:2b" } }
	package.loaded[LOGGER] = setmetatable({}, { __index = function(_, level)
		return function(_, message, ...)
			world.logs[#world.logs + 1] = { level = level, text = select("#", ...) > 0 and message:format(...) or message }
		end
	end })
	package.loaded[SUBJECT] = nil
	local loaded, Warmup = pcall(require, SUBJECT)
	package.loaded[SUBJECT], package.loaded[LOGGER] = held_subject, held_logger
	assert(loaded, Warmup)

	--- Counts the log lines of one level holding a text.
	function world.logged(level, text)
		local count = 0
		for _, entry in ipairs(world.logs) do
			if entry.level == level and entry.text:find(text, 1, true) then count = count + 1 end
		end
		return count
	end

	--- Fires the latest armed timer, as the loop does once its delay passed.
	function world.fire()
		local timer = world.armed[#world.armed]
		assert(timer and not timer.fired and not timer.cancelled, "no live timer to fire")
		timer.fired = true
		timer.callback()
	end

	--- Builds a well-formed transport.
	function world.operation(started)
		local operation = { started = started, closed = false }
		function operation:is_settled() return self.closed end
		function operation:cancel()
			self.cancelled = true
			self.closed = self.closed or not world.hold_cancel
			return self.closed
		end
		return operation
	end

	world.ports = {
		scheduler = {
			after = function(seconds, callback)
				if world.refuse_timer ~= nil then return world.refuse_timer end
				local timer = { seconds = seconds, callback = callback, fired = false }
				world.armed[#world.armed + 1] = timer
				return timer
			end,
			cancel = function(timer)
				if world.refuse_cancel then return false end
				timer.cancelled = true
				return true
			end,
		},
		target = function()
			if world.target_raises then error("target unavailable") end
			return world.target
		end,
		busy = function()
			if world.during_busy then world.during_busy() end
			return world.busy
		end,
		changed = function()
			world.changed = world.changed + 1
			if world.during_changed then world.during_changed() end
		end,
		request = function(target, on_done)
			local request = { target = target, on_done = on_done }
			world.requests[#world.requests + 1] = request
			if world.during_request then world.during_request(request) end
			if world.build then request.operation = world.build() else request.operation = world.operation(true) end
			return request.operation
		end,
	}
	scenario(Warmup, world)
end

--- Binds the ports and starts one chain up to its first request.
local function begin(Warmup, world)
	helpers.assert_eq(Warmup.init(world.ports), true)
	helpers.assert_eq(Warmup.schedule("enable"), true)
	world.fire()
end

helpers.describe("Ollama warmup ports", function()
	helpers.it("each missing or malformed port refuses the binding and leaves the module unbound", function()
		run(function(Warmup, world)
			helpers.assert_eq(Warmup.init(nil), false)
			local function without(change)
				local ports = {}
				for key, value in pairs(world.ports) do ports[key] = value end
				ports.scheduler = { after = world.ports.scheduler.after, cancel = world.ports.scheduler.cancel }
				change(ports)
				return Warmup.init(ports)
			end
			helpers.assert_eq(without(function(ports) ports.scheduler = nil end), false, "scheduler")
			helpers.assert_eq(without(function(ports) ports.scheduler.after = nil end), false, "scheduler.after")
			helpers.assert_eq(without(function(ports) ports.scheduler.cancel = nil end), false, "scheduler.cancel")
			for _, name in ipairs({ "target", "request", "busy" }) do
				helpers.assert_eq(without(function(ports) ports[name] = nil end), false, name)
			end
			for _, name in ipairs({ "changed", "repair" }) do
				helpers.assert_eq(without(function(ports) ports[name] = true end), false, name)
			end
			helpers.assert_eq(Warmup.schedule("enable"), false, "no refused table was kept")
			helpers.assert_eq(without(function(ports) ports.changed, ports.repair = nil, nil end), true,
				"the two optional ports may be absent")
			helpers.assert_eq(Warmup.init(world.ports), false, "a second owner is refused")
		end)
	end)

	helpers.it("a shutdown keeps the ports while a request lives, then releases them for a new owner", function()
		run(function(Warmup, world)
			world.hold_cancel = true
			begin(Warmup, world)
			helpers.assert_eq(Warmup.shutdown(), false, "the load request still owns its transport")
			helpers.assert_eq(Warmup.init(world.ports), false, "a refused shutdown keeps its owner")
			world.requests[1].operation.closed = true
			helpers.assert_eq(Warmup.shutdown(), true)
			helpers.assert_nil(Warmup.status(), "an unbound module has no health")
			helpers.assert_eq(Warmup.schedule("enable"), false)
			helpers.assert_eq(Warmup.init(world.ports), true)
		end)
	end)

	helpers.it("the port is optional and a raising one is reported, not raised", function()
		run(function(Warmup, world)
			world.ports.changed = nil
			begin(Warmup, world)
			world.requests[1].operation.closed = true
			world.requests[1].on_done(true)
			helpers.assert_eq(Warmup.status(), "ready")
			helpers.assert_eq(world.logged("error", "health change"), 0, "an absent port is no failure")
		end)
		run(function(Warmup, world)
			world.during_changed = function() error("tray gone") end
			begin(Warmup, world)
			world.requests[1].on_done(true)
			helpers.assert_eq(world.logged("error", "tray gone"), 1)
			helpers.assert_eq(Warmup.status(), "ready")
		end)
		run(function(Warmup, world)
			begin(Warmup, world)
			world.requests[1].on_done(true)
			helpers.assert_eq(world.changed, 1)
			helpers.assert_eq(world.logged("error", ""), 0, "a published change is no failure")
		end)
	end)
end)

helpers.describe("Ollama warmup target and timers", function()
	helpers.it("a target without an origin or a model schedules nothing", function()
		run(function(Warmup, world)
			Warmup.init(world.ports)
			for _, target in ipairs({ { model = "m" }, { origin = "", model = "m" }, { origin = ORIGIN },
				{ origin = ORIGIN, model = "" }, "target" }) do
				world.target = target
				helpers.assert_eq(Warmup.schedule("enable"), false)
				helpers.assert_nil(Warmup.status())
			end
			world.target_raises = true
			helpers.assert_eq(Warmup.schedule("enable"), false)
			helpers.assert_eq(#world.armed, 0)
		end)
	end)

	helpers.it("the scheduler receives seconds: the initial delay, then the doubled interval", function()
		run(function(Warmup, world)
			begin(Warmup, world)
			helpers.assert_eq(world.armed[1].seconds, INITIAL_SEC)
			world.requests[1].operation.closed = true
			world.requests[1].on_done(false, "refused")
			helpers.assert_eq(world.armed[2].seconds, BASE_SEC * 2)
			world.busy = true
			world.fire()
			helpers.assert_eq(#world.requests, 1, "a prediction runs")
			helpers.assert_eq(world.armed[3].seconds, BASE_SEC * 2, "waiting behind a prediction does not double")
		end)
	end)

	helpers.it("a timer the scheduler refuses is not reported as a running chain", function()
		for _, refused in ipairs({ false, { fired = true } }) do
			run(function(Warmup, world)
				Warmup.init(world.ports)
				world.refuse_timer = refused
				helpers.assert_eq(Warmup.schedule("enable"), false)
				helpers.assert_eq(Warmup.pending(), false)
				world.refuse_timer = nil
				helpers.assert_eq(Warmup.schedule("enable"), true, "the next request arms again")
			end)
		end
	end)

	helpers.it("a timer that cannot be cancelled keeps its ownership and defers a new chain", function()
		run(function(Warmup, world)
			Warmup.init(world.ports)
			Warmup.schedule("enable")
			world.refuse_cancel = true
			helpers.assert_eq(Warmup.stop(), false)
			helpers.assert_true(Warmup.pending())
			helpers.assert_eq(Warmup.schedule("resume"), false)
			helpers.assert_eq(#world.armed, 1)
			world.refuse_cancel = false
			helpers.assert_eq(Warmup.stop(), true)
			helpers.assert_eq(Warmup.pending(), false)
		end)
	end)

	helpers.it("a callback delivered after its chain stopped sends nothing", function()
		run(function(Warmup, world)
			Warmup.init(world.ports)
			Warmup.schedule("enable")
			local stale = world.armed[1].callback
			Warmup.stop()
			stale()
			helpers.assert_eq(#world.requests, 0)
			Warmup.schedule("resume")
			stale()
			helpers.assert_eq(#world.requests, 0, "the new chain is still waiting")
			helpers.assert_true(Warmup.pending())
		end)
	end)

	helpers.it("a stop from the busy port or the health port leaves no retry behind", function()
		run(function(Warmup, world)
			Warmup.init(world.ports)
			Warmup.schedule("enable")
			world.busy, world.during_busy = true, function() Warmup.stop() end
			world.fire()
			helpers.assert_eq(#world.armed, 1)
			helpers.assert_eq(Warmup.pending(), false)
		end)
		run(function(Warmup, world)
			begin(Warmup, world)
			world.during_changed = function() Warmup.stop() end
			world.requests[1].on_done(false, "refused")
			helpers.assert_eq(#world.armed, 1)
			helpers.assert_eq(Warmup.pending(), false)
		end)
	end)

	helpers.it("the running chain is joined for its target and replaced for another", function()
		run(function(Warmup, world)
			Warmup.init(world.ports)
			Warmup.schedule("enable")
			helpers.assert_eq(Warmup.schedule("again"), true)
			helpers.assert_eq(#world.armed, 1, "one chain per target")
			world.target = { origin = ORIGIN, model = "gemma:1b" }
			helpers.assert_eq(Warmup.schedule("model"), true)
			helpers.assert_eq(#world.armed, 2)
			helpers.assert_true(world.armed[1].cancelled)
			helpers.assert_eq(world.armed[2].seconds, INITIAL_SEC)
			world.target = { origin = "http://127.0.0.1:11500", model = "gemma:1b" }
			Warmup.schedule("origin")
			helpers.assert_eq(#world.armed, 3, "another origin is another target")
		end)
	end)

	helpers.it("a model switched while the chain waits is the one warming", function()
		run(function(Warmup, world)
			Warmup.init(world.ports)
			Warmup.schedule("enable")
			world.target = { origin = ORIGIN, model = "gemma:1b" }
			world.fire()
			helpers.assert_eq(world.requests[1].target.model, "gemma:1b")
			helpers.assert_eq(Warmup.status(), "warming")
		end)
	end)

	helpers.it("a target that vanished ends the chain, and its return starts a new one", function()
		run(function(Warmup, world)
			world.hold_cancel = true
			world.build = function() return world.operation(false) end
			begin(Warmup, world)
			world.target = nil
			world.fire()
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq(#world.armed, 2)
			world.target = { origin = ORIGIN, model = "qwen:2b" }
			helpers.assert_eq(Warmup.schedule("resume"), false, "the refused transport is still closing")
			helpers.assert_true(world.requests[1].operation.cancelled)
			world.requests[1].operation.closed = true
			helpers.assert_eq(Warmup.schedule("resume"), true)
			helpers.assert_eq(#world.armed, 3)
		end)
	end)

	helpers.it("a stop forgets the loaded model, so the next schedule loads it again", function()
		run(function(Warmup, world)
			begin(Warmup, world)
			world.requests[1].operation.closed = true
			world.requests[1].on_done(true)
			helpers.assert_eq(Warmup.stop(), true)
			helpers.assert_eq(Warmup.status(), "unreachable")
			helpers.assert_eq(Warmup.schedule("resume"), true)
			helpers.assert_eq(#world.armed, 2)
		end)
	end)
end)

helpers.describe("Ollama warmup answers and transports", function()
	helpers.it("the first failure redraws the tray at once and later ones do not", function()
		run(function(Warmup, world)
			begin(Warmup, world)
			world.requests[1].operation.closed = true
			world.requests[1].on_done(false, "refused")
			helpers.assert_eq(world.changed, 1)
			world.fire()
			world.requests[2].operation.closed = true
			world.requests[2].on_done(false, "refused")
			helpers.assert_eq(world.changed, 1)
		end)
	end)

	helpers.it("an ended chain redraws the tray and no longer claims its closing request", function()
		for _, case in ipairs({ { failure = Policy.failure("qwen:2b", ORIGIN) },
			{ failure = Policy.load_failure("qwen:2b", ORIGIN), repair = function() return true end } }) do
			run(function(Warmup, world)
				world.ports.repair = case.repair
				begin(Warmup, world)
				world.requests[1].on_done(false, case.failure)
				helpers.assert_eq(world.changed, 1)
				helpers.assert_eq(#world.armed, 1, "no retry")
				helpers.assert_eq(Warmup.schedule("again"), true)
				helpers.assert_true(world.requests[1].operation.cancelled)
				helpers.assert_eq(#world.armed, 2, "a new chain, not the ended one")
			end)
		end
	end)

	helpers.it("a refused repair keeps the same chain and its retry timer", function()
		run(function(Warmup, world)
			world.ports.repair = function() return false end
			begin(Warmup, world)
			world.requests[1].operation.closed = true
			world.requests[1].on_done(false, Policy.load_failure("qwen:2b", ORIGIN))
			helpers.assert_eq(world.changed, 1)
			helpers.assert_eq(#world.armed, 2)
			helpers.assert_eq(Warmup.schedule("again"), true)
			helpers.assert_eq(#world.armed, 2)
			helpers.assert_true(not world.armed[2].cancelled)
		end)
	end)

	helpers.it("a load failure without a repair port is retried", function()
		run(function(Warmup, world)
			begin(Warmup, world)
			world.requests[1].on_done(false, Policy.load_failure("qwen:2b", ORIGIN))
			helpers.assert_eq(#world.armed, 2)
			helpers.assert_eq(world.logged("error", "repair"), 0)
		end)
	end)

	helpers.it("a load confirmed behind a refused start makes the pending retry a no-op", function()
		run(function(Warmup, world)
			world.build = function() return world.operation(false) end
			begin(Warmup, world)
			world.requests[1].operation.closed = true
			world.requests[1].on_done(true)
			world.fire()
			helpers.assert_eq(#world.requests, 1, "the model is already loaded")
			helpers.assert_eq(#world.armed, 2)
			helpers.assert_eq(Warmup.status(), "ready")
		end)
	end)

	helpers.it("a load confirmed late clears its earlier failure for the next model", function()
		run(function(Warmup, world)
			world.build = function() return world.operation(false) end
			begin(Warmup, world)
			world.requests[1].operation.closed = true
			world.requests[1].on_done(true)
			world.target = { origin = ORIGIN, model = "gemma:1b" }
			world.build = nil
			world.fire()
			helpers.assert_eq(world.requests[2].target.model, "gemma:1b")
			helpers.assert_eq(Warmup.status(), "warming")
		end)
	end)

	helpers.it("a failure behind a refused start announces only the retry already armed", function()
		run(function(Warmup, world)
			world.build = function() return world.operation(false) end
			begin(Warmup, world)
			world.requests[1].on_done(false, "closed")
			helpers.assert_eq(#world.armed, 2)
			helpers.assert_eq(world.logged("info", "pending retry timer is retained"), 1)
			helpers.assert_eq(world.logged("info", "next attempt in"), 0)
		end)
	end)

	helpers.it("a refusal without a complete transport owns nothing and is retried", function()
		local function noop() return true end
		local builds = {
			function() return nil end,
			function() error("no transport") end,
			function() return { started = false } end,
			function() return { started = false, cancel = noop } end,
			function() return { started = false, is_settled = function() return false end } end,
		}
		for index, build in ipairs(builds) do
			run(function(Warmup, world)
				world.build = build
				begin(Warmup, world)
				helpers.assert_eq(#world.armed, 2, "case " .. index)
				helpers.assert_eq(world.armed[2].seconds, BASE_SEC * 2)
				world.fire()
				helpers.assert_eq(#world.requests, 2, "case " .. index .. ": nothing blocks the retry")
				helpers.assert_eq(Warmup.stop(), true, "case " .. index)
			end)
		end
	end)

	helpers.it("a started transport without its capabilities is never declared retired", function()
		run(function(Warmup, world)
			world.build = function() return { started = true } end
			begin(Warmup, world)
			helpers.assert_true(Warmup.pending())
			helpers.assert_eq(Warmup.stop(), false)
		end)
	end)

	helpers.it("a refusal returned to a chain stopped meanwhile is dropped without a retry or a warning", function()
		run(function(Warmup, world)
			world.during_request = function() Warmup.stop() end
			world.build = function() return world.operation(false) end
			begin(Warmup, world)
			helpers.assert_true(world.requests[1].operation.cancelled)
			helpers.assert_eq(Warmup.pending(), false)
			helpers.assert_eq(#world.armed, 1)
			helpers.assert_eq(world.logged("warn", "refused before it was sent"), 0)
		end)
	end)
end)
