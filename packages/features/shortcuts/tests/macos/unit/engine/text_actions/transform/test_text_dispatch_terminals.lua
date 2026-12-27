--- tests/unit/shortcuts/engine/text_actions/transform/test_text_dispatch_terminals.lua

--- ==============================================================================
--- MODULE: Text Native Dispatch Terminals
--- DESCRIPTION:
--- One synthetic transaction is owned until its terminal callback: a refused
--- admission or seal cancels it, a late or foreign completion is ignored, and a
--- pending payload refuses the next one.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A synthetic adapter whose completion the test delivers itself.
--- @param faults table Which boundary raises or refuses.
--- @return table input
local function input_double(faults)
	local input = { begun = {}, cancelled = 0, sealed = 0, dispatched = {}, complete = {} }
	function input.begin(owner, effect, publication)
		if faults.begin then error("begin exploded") end
		local tx = {}
		input.begun[#input.begun + 1] = { tx = tx, owner = owner, effect = effect, publication = publication }
		input.tx = tx
		return tx
	end
	function input.on_dispatched(_, callback)
		if faults.observe then error("observe exploded") end
		input.dispatched[#input.dispatched + 1] = callback
	end
	function input.on_complete(_, callback) input.complete[#input.complete + 1] = callback end
	function input.seal()
		input.sealed = input.sealed + 1
		return faults.seal ~= true
	end
	function input.cancel(tx)
		helpers.assert_true(tx == input.tx, "cancel names the exact transaction")
		input.cancelled = input.cancelled + 1
		if faults.cancel == "raise" then error("cancel exploded") end
		return faults.cancel ~= "false"
	end
	return input
end

--- Starts one transaction and records its terminal reports.
local function start(faults, options)
	options = options or {}
	local input = input_double(faults or {})
	local owner = options.owner or { mutations = 0 }
	local run = { input = input, owner = owner, reports = {}, publication = {} }
	local dispatch = require("shortcuts.engine.actions.text_dispatch")
	run.started, run.failure = dispatch.start(input, owner, run.publication,
		options.build or function() return true end,
		function(status, handed_off) run.reports[#run.reports + 1] = { status, handed_off } end,
		options.paste)
	return run
end

helpers.describe("text dispatch: one owned transaction", function()
	helpers.it("owns the sealed transaction until its completion", function()
		local seen
		local run = start({}, { build = function(tx) seen = tx; return true end })
		helpers.assert_eq(run.started, true)
		local begun = run.input.begun[1]
		helpers.assert_eq(begun.owner, "shortcuts.text.transform")
		helpers.assert_eq(begun.effect, "action")
		helpers.assert_true(begun.publication == run.publication)
		helpers.assert_true(seen == begun.tx, "the payload is built into the begun transaction")
		helpers.assert_true(run.owner.synthetic_tx == begun.tx)
		helpers.assert_eq(run.owner.synthetic_pending, true)
		helpers.assert_eq(run.owner.synthetic_completion_registered, true)
		helpers.assert_eq(run.owner.mutations, 0)
		helpers.assert_eq(run.input.sealed, 1)
		helpers.assert_eq(#run.input.dispatched, 0, "a key stage observes no handoff")

		run.input.complete[1](begun.tx, "complete")
		helpers.assert_eq(run.reports, { { "complete", false } })
		helpers.assert_eq(run.owner.synthetic_pending, false)
		helpers.assert_nil(run.owner.synthetic_tx)
	end)

	helpers.it("refuses a second payload while one is pending", function()
		local run = start({}, { owner = { mutations = 0, synthetic_pending = true } })
		helpers.assert_eq(run.started, false)
		helpers.assert_eq(run.failure, "a text payload is still pending")
		helpers.assert_eq(#run.input.begun, 0)
		helpers.assert_eq(run.owner.mutations, 0)
	end)

	helpers.it("ignores a foreign, late or repeated completion", function()
		local run = start()
		local own = run.input.begun[1].tx
		run.input.complete[1]({}, "complete")
		helpers.assert_eq(run.reports, {})
		helpers.assert_eq(run.owner.synthetic_pending, true)
		run.owner.synthetic_pending = false
		run.input.complete[1](own, "complete")
		helpers.assert_eq(run.reports, {}, "a settled payload reports nothing again")
		run.owner.synthetic_pending = true
		run.input.complete[1](own, "cancelled")
		run.input.complete[1](own, "cancelled")
		helpers.assert_eq(run.reports, { { "cancelled", false } })
	end)

	helpers.it("reports a paste handoff only for its own dispatched batch", function()
		local cases = {
			{ name = "handed off", own = true, status = "dispatched", expected = true },
			{ name = "failed batch", own = true, status = "failed", expected = false },
			{ name = "foreign batch", own = false, status = "dispatched", expected = false },
		}
		for _, case in ipairs(cases) do
			local run = start({}, { paste = true })
			local own = run.input.begun[1].tx
			run.input.dispatched[1](case.own and own or {}, {}, case.status)
			run.input.complete[1](own, "cancelled")
			helpers.assert_eq(run.reports[1], { "cancelled", case.expected }, case.name)
		end
	end)
end)

helpers.describe("text dispatch: one owned transaction, part 2", function()
	helpers.it("cancels and keeps waiting when the admission or seal is refused", function()
		local cases = {
			{ faults = {}, build = function() return false end, failure = "text native payload admission was refused" },
			{ faults = {}, build = function() return 1 end, failure = "text native payload admission was refused" },
			{ faults = { seal = true }, failure = "text native transaction seal was refused" },
		}
		for _, case in ipairs(cases) do
			local run = start(case.faults, { build = case.build })
			helpers.assert_eq(run.started, false)
			helpers.assert_contains(run.failure, case.failure)
			helpers.assert_eq(run.input.cancelled, 1)
			helpers.assert_eq(run.owner.mutations, 0)
			helpers.assert_eq(run.owner.synthetic_pending, true,
				"the installed completion observer stays the only release")
			run.input.complete[1](run.input.tx, "cancelled")
			helpers.assert_eq(run.owner.synthetic_pending, false)
		end
	end)

	helpers.it("releases by cancellation only before the observer exists", function()
		local cases = {
			{ cancel = nil, pending = false },
			{ cancel = "false", pending = true },
			{ cancel = "raise", pending = true },
		}
		for _, case in ipairs(cases) do
			-- A stale flag of the previous payload must not count as an observer.
			local owner = { mutations = 0, synthetic_completion_registered = true }
			local run = start({ observe = true, cancel = case.cancel }, { owner = owner, paste = true })
			helpers.assert_eq(run.started, false)
			helpers.assert_contains(run.failure, "observe exploded")
			helpers.assert_eq(run.input.cancelled, 1)
			helpers.assert_eq(owner.synthetic_pending, case.pending, tostring(case.cancel))
			helpers.assert_eq(owner.synthetic_tx == nil, not case.pending, tostring(case.cancel))
		end
	end)

	helpers.it("owes nothing when the transaction never began", function()
		local run = start({ begin = true })
		helpers.assert_eq(run.started, false)
		helpers.assert_contains(run.failure, "begin exploded")
		helpers.assert_eq(run.input.cancelled, 0)
		helpers.assert_eq(run.owner.synthetic_pending, false)
		helpers.assert_eq(run.owner.mutations, 0)
	end)
end)
