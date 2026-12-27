--- tests/unit/keyboard/engine/runtime_owner/test_owner_lost_capture_settles.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner After A Capture Lost Before It Opened
--- DESCRIPTION:
--- A capture that never opened a session has nothing to settle: its port answers
--- the stop with true at once and calls nobody back.
---
--- ROOT CAUSE ENCODED: the owner only listened to the callback after a loss, so
--- it kept a capture that no longer existed and refused every new start.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.runtime_owner_fixture")
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local OPTIONS = { close_other_instances = true }

--- An owner whose capture was lost, with a port answering its stop so.
--- @param answer any What capture.stop returns, without calling back.
--- @return table owner
--- @return table world
local function lost(answer)
	local world = Fixture.new_world()
	world.ports.capture.stop = function() return answer end
	local owner = require("keyboard.adapters.runtime.owner")
	owner.init(world.ports)
	owner.start(OPTIONS)
	Fixture.start_peers(owner)
	world.lost_callback("acquisition gave up")
	helpers.assert_eq(owner.status().reason, "capture_lost")
	return owner, world
end

helpers.describe("owned runtime owner: a capture lost before it opened", function()
	Scope.it("starts again without a stop in between", function()
		local owner = lost(true)
		owner.start(OPTIONS)
		helpers.assert_eq(owner.status().state, "admitted")
	end)

	Scope.it("releases its ports", function()
		helpers.assert_eq(lost(true).release(), true)
	end)

	Scope.it("keeps a capture its port has not settled", function()
		for _, answer in ipairs({ false, 1, "settled" }) do
			local owner = lost(answer)
			owner.start(OPTIONS)
			helpers.assert_eq(owner.status().state, "failed", tostring(answer))
			helpers.assert_eq(owner.release(), false, tostring(answer))
			package.loaded["keyboard.adapters.runtime.owner"] = nil
		end
	end)
end)
