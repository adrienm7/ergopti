--- tests/unit/ai/engine/local_servers/test_local_servers_look_alikes.lua

--- ==============================================================================
--- MODULE: Local Server Discovery Changed Target
--- DESCRIPTION:
--- The answer of a probe whose server can no longer be read, or whose key has
--- changed, is dropped, and the sweep still ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")

local eq = helpers.assert_eq

helpers.describe("Local servers: an answer whose target cannot be read", function()
	for _, raised in ipairs({ { label = "a message", value = "store unreadable" }, { label = "a bare code", value = 5 } }) do
		helpers.it("is dropped and ends the sweep when the store raises " .. raised.label, function()
			World.run(function(Servers, world)
				local ended = 0
				local call = World.probe(Servers, world, World.yes, function() ended = ended + 1 end)
				local entries = package.loaded["ai.engine.settings.api_entries"]
				local active, failures = entries.active, 0
				entries.active = function()
					failures = failures + 1
					error(raised.value, 0)
				end
				call.finish(World.models("m"))
				entries.active = active
				helpers.assert_true(failures > 0, "the store was read for the answer")
				eq(ended, 1)
				eq(Servers.is_sweeping(), false)
				eq(#Servers.result("alpha").models, 0, "no model of the dropped answer is offered")
				eq(world.logged("error", "HTTP callback raised"), 0)
			end)
		end)
	end
end)

helpers.describe("Local servers: an answer for a key that is no longer the stored one", function()
	helpers.it("is dropped", function()
		World.run(function(Servers, world)
			world.entries = { World.entry({ token = "old" }) }
			local call = World.probe(Servers, world)
			eq(call.headers.Authorization, "Bearer old")
			world.entries = { World.entry({ token = "new" }) }
			call.finish(World.models("m"))
			eq(Servers.is_sweeping(), false)
			eq(#Servers.result("alpha").models, 0)
		end)
	end)
end)

helpers.describe("Local servers: a server configured since the last reading", function()
	local CUSTOM = "http://127.0.0.1:9100/v1"
	--- Stores a server of an OpenAI-like provider, as the user's own entry.
	local function configure(world)
		world.entries = { World.entry({ provider = "openai_compat", base_url = CUSTOM }) }
	end

	helpers.it("is among the servers at the first question asked", function()
		World.run(function(Servers, world)
			local function addresses()
				local found = {}
				for _, server in pairs(Servers.servers()) do found[server.base_url] = true end
				return found
			end
			eq(addresses()[CUSTOM], nil)
			configure(world)
			eq(addresses()[CUSTOM], true)
		end)
	end)

	helpers.it("holds the verdicts of a pause at the first question asked", function()
		World.run(function(Servers, world)
			world.sweep(Servers, {})
			Servers.pause()
			eq(Servers.is_held(), false)
			configure(world)
			eq(Servers.is_held(), true)
		end)
	end)
end)
