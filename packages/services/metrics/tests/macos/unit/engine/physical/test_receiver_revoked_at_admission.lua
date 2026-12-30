--- tests/unit/metrics/engine/physical/test_receiver_revoked_at_admission.lua

--- ==============================================================================
--- MODULE: A Receiver Revoked While Its Coverage Is Admitted
--- DESCRIPTION:
--- A frame refused while the coverage is being admitted ends the receiver: it
--- must not open afterwards as if nothing had happened.
--- ==============================================================================

local helpers = require("tests.helpers")
local Delivery = require("metrics.engine.capture.physical_delivery")
local Frames = require("tests.support.layouts.physical_stream_frames")

helpers.describe("a receiver that failed while its coverage was admitted", function()
	for _, call in ipairs({ "deliver", "baseline" }) do
		helpers.it("refuses to open after a refused " .. call, function()
			local receiver
			receiver = Delivery.new({ batch_limit = 8, keycode = Frames.keycode, context = function() end,
				emit = function() return true end,
				admit = function() pcall(receiver[call], {}); return "fixture-capture" end })
			local opened, reason = pcall(receiver.open, Frames.new("fixture", "1", { "41" }).opened)
			helpers.assert_eq({ opened, receiver.active() }, { false, false })
			helpers.assert_contains(reason, "Physical admission was revoked")
		end)
	end
end)
