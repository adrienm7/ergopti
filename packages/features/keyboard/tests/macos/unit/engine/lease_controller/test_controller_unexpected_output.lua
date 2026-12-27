--- tests/unit/keyboard/engine/lease_controller/test_controller_unexpected_output.lua

--- ==============================================================================
--- MODULE: Lease Controller Unexpected Output
--- DESCRIPTION:
--- Whatever a worker writes outside the protocol ends its generation, even when the
--- pipe delivers the text and its newline apart.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller unexpected output", function()
	helpers.it("ends the generation at any text, whole or cut before its newline", function()
		for _, text in ipairs({ "mutated", "hello", "pong 1", "0", "nil", "\\n" }) do
			for _, chunks in ipairs({ { text .. "\n" }, { text, "\n" } }) do
				Rig.run_ready(function(rig, controller)
					rig:ready()
					for _, chunk in ipairs(chunks) do rig.tasks[1].out(chunk) end
					helpers.assert_eq(controller.status(), "fencing", text .. " in " .. #chunks .. " chunk(s)")
					helpers.assert_eq(rig.counted, "unknown watchdog protocol line: " .. text)
				end)
			end
		end
	end)
end)
