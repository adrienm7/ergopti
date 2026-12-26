--- tests/unit/ai/engine/runtimes/test_mtplx_second_server.lua

--- ==============================================================================
--- MODULE: MTPLX Second Server (macOS)
--- DESCRIPTION:
--- The port search of runtimes/mtplx while a server it owns is alive.
---
--- ROOT CAUSE ENCODED:
--- The owned servers are the keys of a set and the search read its values: any
--- search made while a server was alive raised on a boolean.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.agt_runtime_host_fixture")

local REPO = "org/pack"

--- Installs the runtime and one complete pack.
local function install(world)
	world.host.files["/drv/.venv-mtplx/bin/mtplx"] = "file"
	world.host.files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
	world.host.files[world.Mtplx.model_dir() .. "/org--pack/" .. world.Mtplx.config().installed_marker] = "file"
end

helpers.describe("MTPLX port search beside a live server", function()
	helpers.it("starts a second server on the next port", function()
		Fixture.with(function(world)
			install(world)
			local first = world.Mtplx.config().port_range.first
			helpers.assert_eq(world.Mtplx.start(REPO), true)
			helpers.assert_eq(world.Mtplx.start(REPO), true)
			local servers = world.Mtplx.servers()
			helpers.assert_eq({ servers[1].port, servers[2].port }, { first, first + 1 })
			helpers.assert_eq(#world.host.spawned, 2)
		end)
	end)

	helpers.it("gives the port back once its server has exited", function()
		Fixture.with(function(world)
			install(world)
			local first = world.Mtplx.config().port_range.first
			world.Mtplx.start(REPO)
			local found
			world.Mtplx.find_free_port(function(port) found = port end)
			helpers.assert_eq(found, first + 1)
			world.host.spawned[1].on_exit(0)
			world.Mtplx.find_free_port(function(port) found = port end)
			helpers.assert_eq(found, first)
		end)
	end)
end)
