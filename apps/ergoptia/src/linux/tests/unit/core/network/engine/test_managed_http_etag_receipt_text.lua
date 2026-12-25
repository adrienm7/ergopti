--- tests/unit/core/network/engine/test_managed_http_etag_receipt_text.lua

--- ==============================================================================
--- MODULE: Managed HTTP Tag Receipt That Is No Table
--- DESCRIPTION:
--- The completion callback published a malformed tag receipt as it came, while the
--- final result of the same operation dropped it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")
helpers.describe("managed HTTP: a tag receipt that is no table", function()
	helpers.it("is dropped from the completion as it is from the final result", function()
		local _, state = Ports.new()
		local operation, results = state.start()
		state.curls[1].finish({ ok = true, etag_receipt = "tag" })
		helpers.assert_eq(operation:settled_result(), { ok = true })
		helpers.assert_eq(results[1], { ok = true })
	end)
end)
