--- _shared/tests/lua/shortcuts/sequence_listing_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Listing Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/shortcuts/sequence_listing_vectors.json through
--- the listing of a Lua driver, the Windows suite replaying it through its own.
--- ==============================================================================

local MIN_CASES = 5

--- The expected row of a driver, every absent field written out.
local function expected_row(row, driver, running)
	local steps = {}
	for index, step in ipairs(row.steps) do
		steps[index] = { step = step.step, modifiers = step.modifiers[driver] or {}, key = step.key,
			physical = step.physical == true }
	end
	local refused = row.refused or (row.refused_on or {})[driver] or false
	return {
		id = row.id, kind = row.kind, count = row.count or 0, steps = steps, action = row.action,
		scope = row.scope or "all", apps = row.apps or {}, refused = refused, other = row.other,
		enabled = running and refused == false,
	}
end

--- @param helpers table The driver's assertion helpers.
--- @param Listing table The shared listing module.
--- @param fixture table { corpus, driver = "macos"|"linux" }.
return function(helpers, Listing, fixture)
	helpers.describe("shortcut sequences: the listing a window draws (sequence-listing)", function()
		helpers.it("keeps its inventory", function()
			helpers.assert_true(#fixture.corpus.cases >= MIN_CASES)
		end)
		for _, case in ipairs(fixture.corpus.cases) do
			helpers.it(case.id .. " (sequence-listing)", function()
				local bindings, rows = {}, {}
				for index, binding in ipairs(case.bindings) do
					bindings[index] = { trigger = binding[1], action = binding[2],
						scope = binding[3] and { mode = binding[3], apps = binding[4] } or nil }
				end
				for index, row in ipairs(case.rows) do rows[index] = expected_row(row, fixture.driver, case.running) end
				helpers.assert_eq(Listing.list({ bindings = bindings, leader = case.leader, slots = case.slots,
					driver = fixture.driver }, case.running), rows)
			end)
		end
	end)
end
