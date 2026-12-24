--- tests/unit/ai/engine/runtimes/test_mtplx_pull_outcome.lua

--- ==============================================================================
--- MODULE: MTPLX Pull Outcome (macOS)
--- DESCRIPTION:
--- What the caller of runtimes/mtplx receives when a pull ends well.
---
--- ROOT CAUSE ENCODED:
--- The error was written `ok and nil or message`, which never yields nil: a
--- successful pull carried an error text.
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

helpers.describe("MTPLX pull outcome", function()
	helpers.it("reports a successful pull without an error text", function()
		Fixture.with(function(world)
			install(world)
			local outcome
			world.Mtplx.pull(REPO, nil, function(...) outcome = table.pack(...) end)
			world.host.spawned[1].on_exit(0)
			helpers.assert_eq(outcome, { n = 2, true, nil })
		end)
	end)
end)
