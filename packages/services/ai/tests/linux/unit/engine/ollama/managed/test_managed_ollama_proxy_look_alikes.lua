--- tests/unit/ai/engine/ollama/managed/test_managed_ollama_proxy_look_alikes.lua

--- ==============================================================================
--- MODULE: Managed Ollama Proxy Repeated Lookup Answer
--- DESCRIPTION:
--- Which sign-in probe a cancel stops when the lookup answers again while the
--- first probe is being started.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.managed_proxy_world")

helpers.describe("Managed Ollama proxy sign-in probe started twice", function()
	helpers.it("a cancel stops the newest probe", function()
		local w = { rows = {}, receipts = {}, calls = {}, origins = { World.REGISTRY }, cancel_answer = true }
		local deps = World.dependencies(w)
		local probe, repeated = deps.relay.probe, false
		deps.relay.probe = function(...)
			local child = probe(...)
			if not repeated then
				repeated = true
				w.calls[1].callback(World.pac(World.RELAY))
			end
			return child
		end
		local results = {}
		local operation = World.Proxy.new(deps)({ remaining_ms = function() return 5000 end },
			function() return true end, function(result) results[#results + 1] = result end)
		w.calls[1].callback(World.pac(World.RELAY))
		helpers.assert_eq(World.kinds(w), "lookup relay relay")
		helpers.assert_eq(operation:cancel(), true)
		helpers.assert_eq(w.calls[3].child.cancelled, 1)
		helpers.assert_eq(results, {})
	end)
end)
