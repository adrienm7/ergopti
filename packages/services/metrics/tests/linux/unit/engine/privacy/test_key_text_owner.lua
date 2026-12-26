--- tests/unit/metrics/engine/privacy/test_key_text_owner.lua

--- ==============================================================================
--- MODULE: Text Destination of a Typed Key
--- DESCRIPTION:
--- The daemon captured each character's text destination with a fresh answer
--- from the accessibility worker, so every key held the input loop for that
--- round trip. A key's destination now claims the receipt its own admission
--- just read. These cases pin that nothing waits, that the expansion's own
--- check still asks the worker before anything is erased, and that no change of
--- field, role, epoch or navigation in between lets the output through.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.text_owner_fixture")

helpers.describe("text destination of a typed key", function()
	helpers.it("(key-owner-no-wait) claims the key's own admission without asking the worker again", function()
		fixture.with(function(guard, state)
			helpers.assert_true(guard.text_automation(), "the key is admitted from the last receipt")
			state.budgets = {}
			local owner = guard.capture_text_owner(nil, true)
			helpers.assert_type(owner, "table", "the admitted key has a destination")
			helpers.assert_eq(state.budgets, {}, "capturing it waits on no barrier")
			helpers.assert_true(owner.current(), "the expansion's own check still passes")
			helpers.assert_eq(state.budgets, { require("core.timing.engine.timings").ms("privacy", "atspi_probe_timeout_ms") },
				"and that check, before anything is erased, asks the worker afresh")
		end)
	end)
	for _, change in ipairs({ "field", "password", "unknown", "epoch", "ABA" }) do
		helpers.it("(key-owner-no-wait) refuses the output when " .. change .. " changes after the key", function()
			fixture.with(function(guard, state, detector)
				helpers.assert_true(guard.text_automation())
				local owner = assert(guard.capture_text_owner(nil, true))
				if change == "field" then state.path = "/field/second"
				elseif change == "password" then state.role = 40
				elseif change == "unknown" then state.unknown = true
				elseif change == "epoch" then detector.invalidateFocus()
				else guard.invalidate(); assert(guard.refresh(true)) end
				helpers.assert_eq(owner.current(), false)
				helpers.assert_eq(owner.cached(), false)
			end)
		end)
	end
	helpers.it("(key-owner-no-wait) grants nothing without an admission still in force", function()
		fixture.with(function(guard)
			helpers.assert_eq(guard.capture_text_owner(nil, true), nil, "no key was admitted yet")
			helpers.assert_true(guard.text_automation())
			guard.invalidate()
			helpers.assert_eq(guard.capture_text_owner(nil, true), nil, "a navigation retired the admission")
		end)
	end)
end)
