--- tests/unit/ai/engine/runtimes/test_mtplx_simultaneous_starts.lua

--- ==============================================================================
--- MODULE: MTPLX Servers Started Together (macOS)
--- DESCRIPTION:
--- Two packs may be started before either has answered.
---
--- ROOT CAUSE ENCODED:
--- A port was checked against the servers already started before it was probed,
--- never once the probe had answered: two searches running together both found
--- the same port free, and the second server could not listen on it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.agt_runtime_host_fixture")

local REPO = "org/pack"

helpers.describe("MTPLX servers started together", function()
	helpers.it("listen on different ports", function()
		Fixture.with(function(world)
			world.host.files["/drv/.venv-mtplx/bin/mtplx"] = "file"
			world.host.files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
			world.host.files[world.Mtplx.model_dir() .. "/org--pack/"
				.. world.Mtplx.config().installed_marker] = "file"
			local first = world.Mtplx.config().port_range.first
			local probes = {}
			world.host.probe = function(_, on_result) probes[#probes + 1] = on_result end
			world.Mtplx.start(REPO)
			world.Mtplx.start(REPO)
			local answered = 0
			while probes[answered + 1] and answered < 6 do
				answered = answered + 1
				probes[answered](0, nil)
			end
			local ports = {}
			for index, server in ipairs(world.Mtplx.servers()) do ports[index] = server.port end
			helpers.assert_eq(ports, { first, first + 1 })
		end)
	end)
end)
