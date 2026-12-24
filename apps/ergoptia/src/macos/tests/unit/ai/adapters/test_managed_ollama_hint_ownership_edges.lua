--- tests/unit/ai/adapters/test_managed_ollama_hint_ownership_edges.lua

--- ==============================================================================
--- MODULE: Optional Runtime Metadata Preflight And Edges
--- DESCRIPTION:
--- Pins the interpreter preflight of the metadata hint, its reentrancy guards
--- and the exact clock limits of one transaction.
--- ==============================================================================

local helpers = require("tests.helpers")
local Settings = require("ai.engine.bootstrap.retry_generated")
local Hint = require("tests.support.ai.managed_hint_fixture")
local with_hint = Hint.with_hint
local get = Hint.get
local finish = Hint.finish

local function preflight(world)
	world.python, world.python_state = nil, "pending"
end

helpers.describe("metadata interpreter preflight", function()
	helpers.it("waits for the preflight and registers one observer", function()
		with_hint(function(hint, world)
			preflight(world)
			helpers.assert_eq(select(2, get(hint)), "pending")
			get(hint)
			helpers.assert_eq(world.preflight_registrations, 1)
			helpers.assert_eq(#world.spawns, 0)
			world.python, world.python_state = "/native/python3", nil
			world.preflight_callback()
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)

	helpers.it("continues after an observer that settles during registration", function()
		with_hint(function(hint, world)
			preflight(world)
			world.preflight_now = true
			local answers = 0
			world.resolve_hook = function()
				answers = answers + 1
				if answers == 1 then return nil, "pending" end
				return "/native/python3"
			end
			get(hint)
			helpers.assert_eq(answers, 2)
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)

	helpers.it("cancels an unobservable preflight", function()
		with_hint(function(hint, world)
			preflight(world)
			world.preflight_registered = false
			local result, state = get(hint)
			helpers.assert_nil(result)
			helpers.assert_nil(state)
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("keeps the transaction until the preflight cancels", function()
		with_hint(function(hint, world)
			preflight(world)
			get(hint)
			world.cancel_preflight = false
			helpers.assert_eq(hint.cancel(), false)
			helpers.assert_eq(world.cancels, 1)
			world.cancel_preflight = true
			helpers.assert_eq(hint.cancel(), true)
			helpers.assert_eq(world.cancels, 2)
			helpers.assert_eq(#world.spawns, 0)
			helpers.assert_eq(world.timers[1].cancels, 1)
		end)
	end)
end)

helpers.describe("metadata reentrancy and clock edges", function()
	helpers.it("needs a native file system", function()
		for _, arrange in ipairs({ function() hs.fs = nil end, function() hs.fs.symlinkAttributes = nil end }) do
			with_hint(function(hint, world)
				arrange()
				helpers.assert_nil(get(hint))
				helpers.assert_eq(#world.files, 0)
			end)
		end
	end)

	helpers.it("probes nothing on an infinite clock", function()
		with_hint(function(hint, world)
			world.clock = math.huge
			helpers.assert_nil(get(hint))
			helpers.assert_eq(#world.files, 0)
			helpers.assert_eq(#world.resolves, 0)
		end)
	end)

	helpers.it("cancels from a clock failure observed while the start dispatches", function()
		with_hint(function(hint, world)
			world.start_hook = function()
				world.clock = -1
				get(hint)
				world.clock = 1000
			end
			get(hint)
			helpers.assert_eq(#world.terminated, 1)
		end)
	end)

	helpers.it("ignores a late observer of a retired task", function()
		with_hint(function(hint, world)
			get(hint)
			local first = world.spawns[1]
			finish(world)
			world.attributes.size = 2
			get(hint)
			first.observer()
			helpers.assert_eq(hint.cancel(), false, "the successor is still owned")
		end)
	end)

	helpers.it("waits for the timer handle when it fires while being armed", function()
		with_hint(function(hint, world)
			world.fire_at_once = true
			get(hint)
			helpers.assert_eq(#world.resolves, 0)
			helpers.assert_eq(world.timers[1].cancels, 1)
		end)
	end)

	helpers.it("does not advance again from inside its own preflight", function()
		with_hint(function(hint, world)
			local nested = false
			world.resolve_hook = function()
				if not nested then nested = true; get(hint) end
				return "/native/python3"
			end
			get(hint)
			helpers.assert_eq(#world.resolves, 1)
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)
end)

helpers.describe("metadata preflight settlement edges", function()
	helpers.it("consumes each preflight settlement once and cancels none while waiting", function()
		with_hint(function(hint, world)
			world.preflight_now = true
			world.resolve_hook = function()
				if #world.resolves < 4 then return nil, "pending" end
				return "/native/python3"
			end
			get(hint)
			helpers.assert_eq(#world.resolves, 2)
			get(hint)
			helpers.assert_eq(#world.resolves, 3)
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("cancels the preflight once, and only when one is pending", function()
		with_hint(function(hint, world)
			world.python, world.python_state = nil, "pending"
			get(hint)
			world.cancel_result = false
			helpers.assert_eq(hint.cancel(), false)
			world.cancel_result = true
			helpers.assert_eq(hint.cancel(), true)
			helpers.assert_eq(world.cancels, 1)
		end)
		with_hint(function(hint, world)
			get(hint)
			hint.cancel()
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("settles a task that was never started", function()
		with_hint(function(hint, world)
			world.observed = false
			get(hint)
			world.spawns[1].settled = true
			helpers.assert_eq(hint.cancel(), true)
		end)
	end)

	helpers.it("terminates at once when the deadline passes during the start", function()
		with_hint(function(hint, world)
			world.start_hook = function() world.clock = 1000 + Settings.admission_seconds end
			get(hint)
			helpers.assert_eq(#world.terminated, 1)
		end)
	end)
end)

helpers.describe("metadata budget remainder edges", function()
	helpers.it("arms the timer with the exact remainder", function()
		with_hint(function(hint, world)
			world.clock_sequence = { 1000, 1000 + Settings.admission_seconds - 0.5 }
			get(hint)
			helpers.assert_eq(world.timers[1].delay, 0.5)
		end)
	end)

	helpers.it("asks for an interpreter only while budget remains", function()
		for _, last in ipairs({ 1000 + Settings.admission_seconds, "raise" }) do
			with_hint(function(hint, world)
				-- admission, timer, expiry check, then the interpreter budget.
				world.clock_sequence = { 1000, 1000, 1000, last }
				get(hint)
				helpers.assert_eq(#world.resolves, 0, tostring(last))
			end)
		end
		with_hint(function(hint, world)
			world.clock_sequence = { 1000, 1000, 1000, 1000 + Settings.admission_seconds - 0.5 }
			get(hint)
			helpers.assert_eq(world.resolves, { 0.5 })
		end)
	end)

	helpers.it("launches only while budget remains after the preflight", function()
		with_hint(function(hint, world)
			world.resolve_hook = function() world.clock = 1000 + Settings.admission_seconds; return "/native/python3" end
			get(hint)
			helpers.assert_eq(#world.spawns, 0)
		end)
		with_hint(function(hint, world)
			world.resolve_hook = function() world.clock = 1000 + Settings.admission_seconds - 0.5; return "/native/python3" end
			get(hint)
			helpers.assert_eq(world.spawns[1].args[4], "0.5")
		end)
	end)

	helpers.it("retries after a refused processor or construction once the refusal was served", function()
		for _, arrange in ipairs({ function() hs.processInfo = { arch = "i386" } end,
			function(w) w.spawn_result = 5 end }) do
			with_hint(function(hint, world)
				arrange(world)
				get(hint)
				get(hint)
				helpers.assert_eq(#world.resolves, 1)
				get(hint)
				helpers.assert_eq(#world.resolves, 2)
			end)
		end
	end)
end)

return true
