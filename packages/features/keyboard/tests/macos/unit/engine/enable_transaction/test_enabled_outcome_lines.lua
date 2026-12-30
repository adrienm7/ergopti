--- tests/unit/keyboard/engine/enable_transaction/test_enabled_outcome_lines.lua

--- ==============================================================================
--- MODULE: What The Log Says Of A Switch That Did Not Change
--- DESCRIPTION:
--- A caller without a callback learns the outcome of « The app uses Karabiner »
--- from the log alone. It must name an enable another stop ended, say when a
--- refused disable has its rules back, and report one failure once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

helpers.describe("the log of a Karabiner switch that did not change", function()
	helpers.it("warns that an enable another stop ended left the switch off, and how that stop went", function()
		local superseded = require("keyboard.adapters.karabiner.lease_contract").STOPPED_BEFORE_READY
		World.with_world({ initially_enabled = false }, function(world)
			world.remap.set_enabled(true)
			world.calls.deliver_ready(false, superseded)
			helpers.assert_eq(world.logged("warn", "remained disabled"), 0, "the stop is not proven yet")
			world.calls.finish_stop(true, "fallback-revoked")
			helpers.assert_eq(world.logged("warn", "remained disabled after teardown (fallback-revoked)"), 1)
			helpers.assert_eq(world.logged("error", ""), 0, "a stop someone asked for is no error")
		end)
	end)

	helpers.it("says that a refused disable has its rules back, only once it has", function()
		World.with_world({}, function(world)
			world.remap.set_enabled(false)
			world.calls.finish_stop(false, "stop-cli-failed")
			world.calls.deliver_ready()
			helpers.assert_eq(world.logged("warn", "previous enabled state was restored"), 0)
			world.calls.deliver_resumed()
			helpers.assert_eq(world.logged("warn", "previous enabled state was restored"), 1)
		end)
	end)

	helpers.it("reports once an enable a quit ended while the layout was changing", function()
		World.with_world({ initially_enabled = false, layout_changes = true }, function(world)
			world.script_saves({ { true, { path = "/remap/tap_hold.toml", candidate = "ON",
				source = { status = "ok", content = "OFF" } } } })
			world.remap.set_enabled(true)
			world.calls.deliver_ready()
			world.announce_layout()
			helpers.assert_eq(world.remap.revoke("quit"), false, "the stop must still be pending")
			world.calls.timers[#world.calls.timers].callback()
			helpers.assert_eq(world.logged("error", "activation failed: lease-revocation-requested"), 1)
			helpers.assert_eq(world.logged("error", "enable activation failed"), 1)
			helpers.assert_eq(world.calls.stop, 1)
		end)
	end)
end)
