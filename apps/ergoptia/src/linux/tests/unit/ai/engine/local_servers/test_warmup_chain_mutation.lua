--- tests/unit/ai/engine/local_servers/test_warmup_chain_mutation.lua

--- ==============================================================================
--- MODULE: Ollama Warmup Chain Tests
--- DESCRIPTION:
--- Proves target identity, the end of a chain whose model is already loaded,
--- and what reentrant ports leave behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.warmup_world")

local run, begin = World.run, World.begin

--- One origin and model of the case.
local function target(model, origin)
	return { origin = origin or World.ORIGIN, model = model }
end

helpers.describe("Warmup chain: target identity", function()
	helpers.it("warmup-chain: origin and model never run into one another", function()
		run(function(Warmup, world)
			world.target = target("4m", "http://127.0.0.1:1143")
			begin(Warmup, world)
			world.requests[1].on_done(true)
			world.target = target("m", "http://127.0.0.1:11434")
			helpers.assert_eq(Warmup.status(), "unreachable")
			helpers.assert_eq(Warmup.schedule("switch"), true)
			helpers.assert_eq(#world.armed, 2)
		end)
	end)

	helpers.it("warmup-chain: a retry for the loaded model leaves no other chain behind", function()
		run(function(Warmup, world)
			-- The first transport refuses its start yet still answers loaded later,
			-- while the retry it reserved stays armed.
			local first
			world.build = function() first = world.operation(false); return first end
			begin(Warmup, world)
			world.requests[1].on_done(true)
			world.target = target("other")
			world.fire()
			world.target = target("qwen:2b")
			world.fire()
			world.target = target("other")
			helpers.assert_eq(Warmup.status(), "unreachable", "no chain loads the other model")
			local armed = #world.armed
			helpers.assert_eq(Warmup.schedule("switch"), true)
			helpers.assert_eq(#world.armed, armed + 1, "the other model gets its own chain")
		end)
	end)
end)

helpers.describe("Warmup chain: reentrant ports", function()
	for _, case in ipairs({ { "returns nothing", function() return nil end },
		{ "raises", function() error("boom") end } }) do
		helpers.it("warmup-chain: a stop from a request that then " .. case[1] .. " ends quietly", function()
			run(function(Warmup, world)
				world.during_request = function() Warmup.stop() end
				world.build = case[2]
				begin(Warmup, world)
				helpers.assert_eq(Warmup.pending(), false)
				helpers.assert_eq(#world.armed, 1)
			end)
		end)
	end

	helpers.it("warmup-chain: a request stopped during its construction is cancelled once", function()
		run(function(Warmup, world)
			local cancels = 0
			world.during_request = function() helpers.assert_eq(Warmup.stop(), false) end
			world.build = function()
				local operation = world.operation(true)
				local cancel = operation.cancel
				function operation:cancel() cancels = cancels + 1; return cancel(self) end
				return operation
			end
			begin(Warmup, world)
			helpers.assert_eq(Warmup.stop(), true)
			helpers.assert_eq(cancels, 1, "a retired request is released at once")
		end)
	end)

	helpers.it("warmup-chain: a schedule from the cancellation answers that a chain runs", function()
		run(function(Warmup, world)
			local nested
			world.build = function()
				local operation = world.operation(true)
				function operation:cancel()
					self.closed = true
					if nested == nil then
						nested = false
						nested = Warmup.schedule("observer")
					end
					return true
				end
				return operation
			end
			begin(Warmup, world)
			world.target = target("other")
			helpers.assert_eq(Warmup.schedule("switch"), true)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(Warmup.pending(), true)
			local live = 0
			for index = 2, #world.armed do
				if not world.armed[index].cancelled then live = live + 1 end
			end
			helpers.assert_eq(live, 1, "one retry timer serves both calls")
		end)
	end)
end)
