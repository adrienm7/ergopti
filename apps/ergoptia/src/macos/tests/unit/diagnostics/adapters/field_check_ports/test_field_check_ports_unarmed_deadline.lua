--- tests/unit/diagnostics/adapters/field_check_ports/test_field_check_ports_unarmed_deadline.lua

--- ==============================================================================
--- MODULE: Field Check Command Without a Deadline Handle (macOS)
--- DESCRIPTION:
--- A command that completes while the scheduler refuses its deadline leaves no
--- handle to cancel.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_check_ports_fixture")

helpers.describe("field check command: refused deadline", function()
	helpers.it("cancels nothing when the child completed and no timer exists", function()
		local completion, cancellations, codes = nil, 0, {}
		Fixture.with_ports({
			["core.events.timer_scheduler"] = {
				after = function() completion(0, "ok", ""); return nil, false end,
				cancel = function() cancellations = cancellations + 1; return true end,
			},
			["core.process.adapters.shell_runner"] = { spawn = function(_, _, done)
				completion = done
				return { isSettled = function() return false end, start = function() return true end }
			end },
		}, function(module)
			module.exec("/bin/echo", {}, 5, function(code) codes[#codes + 1] = code end)
		end)
		helpers.assert_eq(codes, { 0 })
		helpers.assert_eq(cancellations, 0)
	end)
end)
