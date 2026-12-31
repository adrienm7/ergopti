--- tests/unit/updater/engine/check/test_manager_b_allocation.lua

--- ==============================================================================
--- MODULE: Refusal Before Anything Was Acquired (Linux)
--- DESCRIPTION:
--- A transfer refused before it acquired anything returns the updater to the
--- state it started from, even when an offer appeared while the installation was
--- being resolved. Every other ending returns to the state the request was made
--- in.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

--- Requests a release while idle; an offer appears before the transfer starts,
--- then the transfer ends as the case says.
--- @param case table { started, refusal, path, brand, error, stage, silent }
--- @return string state
local function ending(case)
	local state
	World.run({ start = function(h, held)
		held.object.started = case.started == true
		held.object.closed_allocation_refusal = case.refusal ~= false
		return held.object
	end }, function(h)
		local resolve = h.manager._resolve_installation
		h.manager._resolve_installation = function()
			h.manager._resolve_installation = resolve
			h.manager._test_set_cached_release(h.release)
			return resolve()
		end
		h.download()
		h.closed = true
		if not case.silent then
			local message = case.error
			if message == nil then message = "no room" end
			h.terminal(case.path, message, case.stage or "download", nil, case.brand and h.brand or nil)
		end
		h.transfer.ack()
		state = h.manager.get_state()
	end)
	return state
end

helpers.describe("refusal before acquisition", function()
	helpers.it("(allocation-offer) returns to the offer the transfer started from", function()
		helpers.assert_eq(ending({}), "available")
	end)

	helpers.it("(allocation-other) returns to the requested state for any other ending", function()
		local cases = {
			started = { started = true }, refusal = { refusal = false }, brand = { brand = true },
			error = { error = false }, stage = { stage = "verify" }, silent = { silent = true },
		}
		for name, case in pairs(cases) do helpers.assert_eq(ending(case), "idle", name) end
	end)

	helpers.it("(allocation-withdrawn) keeps the requested state when the source was withdrawn", function()
		World.run({ start = function(h, held)
			held.object.started, held.object.closed_allocation_refusal = false, true
			return held.object
		end }, function(h)
			local resolve = h.manager._resolve_installation
			h.manager._resolve_installation = function()
				h.manager._resolve_installation = resolve
				h.manager._test_set_cached_release(h.release)
				return resolve()
			end
			h.download()
			h.manager._http_client = {}
			h.terminal(nil, "no room", "download")
			h.transfer.ack()
			helpers.assert_eq(h.manager.get_state(), "idle")
		end)
	end)
end)
