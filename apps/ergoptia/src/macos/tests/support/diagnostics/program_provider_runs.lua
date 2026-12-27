--- tests/support/diagnostics/program_provider_runs.lua

--- ==============================================================================
--- MODULE: Program Provider Fixture Verdicts
--- DESCRIPTION:
--- What the fixture tests require of one run: its published packets, its exit
--- code, and the one case and check a broken answer must fail.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.program_provider_world")

local M = {}

--- Returns the published receipt and facts of a run.
function M.outcome(script, faults)
	local world = World.run(script, faults)
	return World.published(world, "/own/receipt.json"), World.published(world, "/own/facts.json"), world
end

--- Runs the scheduled exit and returns its code.
function M.exit_code(world)
	helpers.assert_eq(world.later.delay, 0.01)
	helpers.assert_nil(world.exit, "the fixture must not exit before its timer")
	world.later.callback()
	return world.exit
end

--- Finds the diagnostic fact of one case.
local function fact(facts, id)
	for index, entry in ipairs(facts.case_facts) do
		if entry.case == id then return entry, index end
	end
end

--- Requires one case to fail at one check, and the run to be refused.
function M.fails(script, id, ordinal, faults, kind)
	local receipt, facts, world = M.outcome(script, faults)
	local found, index = fact(facts, id)
	helpers.assert_eq(receipt.cases[index].status, "failed", id .. " was reported as passed")
	helpers.assert_eq(found.kind, kind or (ordinal == 0 and "raised" or "check"), id)
	helpers.assert_eq(found.ordinal, ordinal, id)
	helpers.assert_true(receipt.counts.failed >= 1)
	helpers.assert_eq(receipt.counts.passed, #receipt.cases - receipt.counts.failed)
	helpers.assert_eq(M.exit_code(world), 1)
	return receipt, facts, world
end

--- Changes the supervisor input before the fixture reads it.
function M.input(change) return { input = function(_, value) change(value) end } end

--- Answers differently on one numbered request for the same path.
function M.nth(number, wanted, value)
	local seen = 0
	return function(_, path)
		if path ~= wanted then return nil end
		seen = seen + 1
		if seen == number then return value end
	end
end

return M
