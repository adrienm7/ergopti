--- tests/unit/ai/engine/runtime/servers/test_servers_stored_entry_stopped.lua

--- ==============================================================================
--- MODULE: Stored Entry Of A Stopped Local Server
--- DESCRIPTION:
--- A stored entry at a server's catalogue address follows the port scan: while
--- the scan says the server is stopped, it is not probed and its row says so,
--- instead of passing for an address the user set.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")

helpers.describe("Local server targets: a stopped server with a stored entry", function()
	helpers.it("is reported stopped and never probed at its default address", function()
		World.run(function(Servers, world)
			world.entries = { World.entry() }
			world.sweep(Servers, {}, { alpha = { running = false }, beta = { running = false } })
			helpers.assert_eq({
				probes = #world.calls,
				source = Servers.target("alpha").port_source,
				reason = Servers.views()[1].reason,
			}, { probes = 0, reason = "not_running" })
		end)
	end)
end)
