--- tests/unit/ai/engine/api/ollama/test_ollama_late_streams.lua

--- ==============================================================================
--- MODULE: Ollama Stream Payload Lifetime
--- DESCRIPTION:
--- Pins that the private payload of a stream stays on the disk as long as its
--- exact curl may still read it, even past the cleanup delay.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

--- Whether the only payload file is still on the disk.
--- @param world table
--- @return boolean
local function payload_exists(world)
	local handle = io.open(world.payload_paths[1], "rb")
	if handle then handle:close() end
	return handle ~= nil
end

helpers.describe("Ollama stream payload lifetime", function()
	helpers.it("keeps the payload past the cleanup delay until its own curl settled", function()
		World.run(nil, function(world)
			local ok = World.recorder()
			world.api.fetch_batch("typed context", "context", "m", 0.4, 8, 1, { system = "x" }, ok.fn, nil, nil, true, nil)
			world.fire()
			helpers.assert_eq({ payload_exists(world), world.api.migration_idle() }, { true, false })
			world.tasks[1].settled = true
			world.tasks[1].on_done(0, World.record("some words", true), "")
			helpers.assert_eq({ payload_exists(world), world.api.migration_idle(), #ok.calls }, { false, true, 1 })
		end)
	end)
end)
