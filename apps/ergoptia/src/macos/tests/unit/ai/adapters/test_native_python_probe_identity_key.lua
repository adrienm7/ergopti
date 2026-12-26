--- tests/unit/ai/adapters/test_native_python_probe_identity_key.lua

--- ==============================================================================
--- MODULE: Python Header Proof Is Bound To Each Identity Field
--- DESCRIPTION:
--- A file whose identity changed is probed again, also when the digits of two
--- neighbouring fields read the same once written one after the other.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.native_probe_fixture")

helpers.describe("retained header proof identity", function()
	helpers.it("probes again when device and inode only trade a digit", function()
		Fixture.with_scripted_probe(function(probe, world)
			local function get() return probe.get(Fixture.CANDIDATE, Fixture.NAMESPACE, "arm64") end
			world.attributes.dev, world.attributes.ino = 1, 23
			get()
			local first = world.spawns[1]
			first.settled = true
			first.done(0, Fixture.ARM_HEADER, "")
			helpers.assert_eq(get(), Fixture.CANDIDATE)
			world.attributes.dev, world.attributes.ino = 12, 3
			get()
			helpers.assert_eq(#world.spawns, 2)
		end)
	end)
end)

return true
