--- tests/unit/keyboard/engine/regeneration/test_deploy_ends_lifecycle.lua

--- ==============================================================================
--- MODULE: A Deploy That Ends The Lifecycle
--- DESCRIPTION:
--- Legacy rules refuse a deploy, and their cleanup offer waits for its timer. When
--- the bridge ends inside a later build or deploy, that offer belongs to another
--- epoch: it does not count as the offer of the refusal that follows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

--- The offers scheduled so far: the only timers armed without a delay.
local function offers(calls)
	local count = 0
	for _, timer in ipairs(calls.adapter_timers) do
		if timer.delay == 0 then count = count + 1 end
	end
	return count
end

--- Makes every deploy refuse the same legacy rule.
--- @param ports table Doubles of the scenario.
--- @param calls table Observations of the scenario.
--- @param before function|nil Runs inside each deploy.
local function refuse_deploys(ports, calls, before)
	ports.generator.REFUSAL_LEGACY_CONFLICTS = "legacy_conflicts"
	ports.generator.merge_and_deploy_config = function()
		if before then before() end
		calls.phase = "idle"
		return false, "legacy rules", nil, {
			kind = "legacy_conflicts", count = 1, descriptions = { "Old A" },
			conflicts = { { profile_index = 1, rule_index = 1, description = "Old A" } },
		}
	end
end

helpers.describe("a cleanup offer left by an ended bridge", function()
	helpers.it("does not stand for the next refusal after a shutdown", function()
		Fixture.with_remap({ initial_phase = "idle" }, function(remap, calls, ports)
			local ending = false
			refuse_deploys(ports, calls, function()
				if ending then helpers.assert_eq(remap.shutdown("quit"), true) end
			end)
			helpers.assert_eq(remap.regenerate(), false)
			helpers.assert_eq(offers(calls), 1)
			ending = true
			helpers.assert_eq(remap.regenerate(), false)
			helpers.assert_eq(offers(calls), 2)
		end)
	end)
end)
