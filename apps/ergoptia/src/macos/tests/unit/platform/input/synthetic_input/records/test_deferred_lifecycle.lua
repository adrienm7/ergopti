--- tests/unit/platform/input/synthetic_input/records/test_deferred_lifecycle.lua

--- ==============================================================================
--- MODULE: Synthetic Input Deferred Lifecycle Tests
--- DESCRIPTION:
--- Work accepted inside an eventtap callback runs once, in order, after the
--- callback has returned, whichever native timer agrees to wake it; work that no
--- timer accepted is refused and never runs later.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- How a native timer start can refuse.
local REFUSALS = {
	raises = function() error("run loop is gone") end,
	["answers nil"] = function() return nil end,
	["answers false"] = function() return false end,
}

--- Counts the starts of one retained delayed handle, refusing them on demand.
--- @param handle table Delayed handle of the fixture.
--- @return table control { starts, delays, refuse }.
local function control(handle)
	local state = { starts = 0, delays = {} }
	local start = handle.start
	function handle:start(delay)
		state.starts = state.starts + 1
		state.delays[state.starts] = delay
		if state.refuse then return state.refuse() end
		return start(self, delay)
	end
	return state
end

--- Runs a body with both retained dispatchers under control.
--- @param body function function(synthetic, fixture, primary, backup, record, runs).
local function with_dispatchers(body)
	World.run(nil, function(synthetic, fixture)
		local runs = {}
		local function record(name) runs[#runs + 1] = name end
		body(synthetic, fixture, control(fixture.delayed_handles[1]),
			control(fixture.delayed_handles[2]), record, runs)
	end)
end

helpers.describe("synthetic input: deferred work runs after the callback", function()
	helpers.it("runs in order, once, with its exact arguments", function()
		with_dispatchers(function(synthetic, fixture, primary, backup)
			local seen = {}
			for _, name in ipairs({ "first", "second" }) do
				assert_eq(synthetic.defer_after_callback(name, function(...)
					seen[#seen + 1] = table.pack(name, ...)
				end, name .. "-value", nil, false, nil), true, name .. " accepted")
			end
			assert_eq(#seen, 0, "nothing runs inside the eventtap callback")
			assert_eq(synthetic.stats().pending_lifecycle_callbacks, 2, "two waiting calls")
			assert_eq(synthetic.stats().pending_post_callback_actions, 2, "both are accepted user work")
			World.settle(fixture)
			assert_eq(seen, {
				{ n = 5, "first", "first-value", nil, false, nil },
				{ n = 5, "second", "second-value", nil, false, nil },
			}, "order and arguments, trailing nil included")
			assert_eq(synthetic.stats().pending_lifecycle_callbacks, 0, "nothing waits any more")
			assert_eq(synthetic.stats().pending_post_callback_actions, 0, "no debt left")
			assert_eq(primary.delays, { 0, 0 }, "the wake is immediate")
			assert_eq(backup.starts, 0, "the backup is spared while the primary works")
		end)
	end)

	helpers.it("runs work that deferred work adds, in the same turn", function()
		with_dispatchers(function(synthetic, fixture, _, _, record, runs)
			synthetic.defer_after_callback("outer", function()
				record("outer")
				synthetic.defer_after_callback("inner", record, "inner")
			end)
			synthetic.defer_after_callback("sibling", record, "sibling")
			World.settle(fixture)
			assert_eq(runs, { "outer", "sibling", "inner" }, "first in, first out")
			synthetic.defer_after_callback("next", record, "next")
			World.settle(fixture)
			assert_eq(runs[4], "next", "the emptied queue starts again")
			assert_eq(#runs, 4, "nothing ran twice")
		end)
	end)

	helpers.it("logs a failing callback and still runs the next one", function()
		with_dispatchers(function(synthetic, fixture, _, _, record, runs)
			synthetic.defer_after_callback("broken", function() error("feature exploded") end)
			synthetic.defer_after_callback("healthy", record, "healthy")
			World.settle(fixture)
			assert_eq(runs, { "healthy" }, "the sibling is not lost")
			assert_eq(World.logged(fixture, "error"), 1, "the failure is visible")
			assert_eq(synthetic.stats().pending_post_callback_actions, 0, "the failed work is settled")
		end)
	end)

	helpers.it("refuses a call without a name or without a function", function()
		with_dispatchers(function(synthetic)
			for _, method in ipairs({ "defer_after_callback", "defer_consumed_input_action" }) do
				for _, case in ipairs({
					{ nil, function() end, "label must be non-empty" },
					{ 5, function() end, "label must be non-empty" },
					{ "", function() end, "label must be non-empty" },
					{ "unit", nil, "fn must be a function" },
					{ "unit", "text", "fn must be a function" },
				}) do
					local ok, err = pcall(synthetic[method], case[1], case[2])
					assert_eq(ok, false, method .. ": " .. case[3])
					helpers.assert_true(tostring(err):find(method .. ": " .. case[3], 1, true) ~= nil,
						"the refusal names the call and the argument, got: " .. tostring(err))
				end
			end
			assert_eq(synthetic.stats().pending_lifecycle_callbacks, 0, "nothing was queued")
		end)
	end)
end)

helpers.describe("synthetic input: a refused wake is replaced", function()
	helpers.it("falls back on the backup handle, however the primary refuses", function()
		for label, refuse in pairs(REFUSALS) do
			with_dispatchers(function(synthetic, fixture, primary, backup, record, runs)
				primary.refuse = refuse
				local timers = fixture.do_after_calls
				assert_eq(synthetic.defer_after_callback("unit", record, "ran"), true, label)
				assert_eq(backup.delays, { 0 }, label .. ": the backup wakes at once")
				assert_eq(fixture.do_after_calls, timers, label .. ": no further timer is needed")
				World.settle(fixture)
				assert_eq(runs, { "ran" }, label .. ": ran once")
			end)
		end
	end)

	helpers.it("falls back on a one-shot timer when both handles refuse", function()
		for label, refuse in pairs(REFUSALS) do
			with_dispatchers(function(synthetic, fixture, primary, backup, record, runs)
				primary.refuse, backup.refuse = refuse, refuse
				for round = 1, 2 do
					assert_eq(synthetic.defer_after_callback("unit", record, round), true, label)
					assert_eq(fixture.timers[#fixture.timers].delay, 0, label .. ": it fires at once")
					assert_eq(#runs, round - 1, label .. ": and after the callback")
					World.settle(fixture)
					assert_eq(runs[round], round, label .. ": round " .. round .. " ran")
				end
				assert_eq(World.logged(fixture, "error"), 0, label .. ": nothing was lost, nothing is logged")
			end)
		end
	end)

	helpers.it("does not hold on to a one-shot timer that already fired", function()
		with_dispatchers(function(synthetic, fixture, primary, backup, record, runs)
			primary.refuse, backup.refuse = REFUSALS["answers nil"], REFUSALS["answers nil"]
			fixture.options.do_after_synchronous = true
			assert_eq(synthetic.defer_after_callback("unit", record, "first"), true, "first")
			assert_eq(synthetic.defer_after_callback("unit", record, "second"), true, "second")
			assert_eq(runs, { "first", "second" }, "each found its own timer")
		end)
	end)

	helpers.it("refuses new work, without losing the old, while its only timer is pending", function()
		with_dispatchers(function(synthetic, fixture, primary, backup, record, runs)
			primary.refuse, backup.refuse = REFUSALS["answers false"], REFUSALS["answers false"]
			assert_eq(synthetic.defer_after_callback("unit", record, "accepted"), true, "accepted")
			assert_eq(synthetic.defer_after_callback("unit", record, "refused"), false, "refused")
			assert_eq(synthetic.stats().pending_post_callback_actions, 1, "one accepted call")
			World.settle(fixture)
			assert_eq(runs, { "accepted" }, "a refused call never runs")
		end)
	end)
end)

helpers.describe("synthetic input: work nobody can wake is refused", function()
	helpers.it("never runs a refused call later, and says why it was refused", function()
		for _, case in ipairs({
			{ primary = "raises", backup = "answers nil", detail = "run loop is gone" },
			{ primary = "raises", backup = "answers false", detail = "run loop is gone" },
			{ primary = "answers nil", backup = "raises", detail = "run loop is gone" },
			{ primary = "answers nil", backup = "answers nil", raising = true, detail = "doAfter exploded" },
		}) do
			with_dispatchers(function(synthetic, fixture, primary, backup, record, runs)
				local label = case.primary .. " / " .. case.backup
				primary.refuse, backup.refuse = REFUSALS[case.primary], REFUSALS[case.backup]
				if case.raising then
					fixture.options.throw_on_do_after_call = fixture.do_after_calls + 1
				else
					fixture.fail_next_do_after = true
				end
				for _, method in ipairs({ "defer_after_callback", "defer_consumed_input_action" }) do
					if method == "defer_consumed_input_action" then
						fixture.options.throw_on_do_after_call = nil
						fixture.fail_next_do_after = true
					end
					assert_eq(synthetic[method]("unit", record, "refused"), false, label .. " " .. method)
					assert_eq(#fixture.logs, method == "defer_after_callback" and 0 or 1,
						label .. ": the log file is not written inside the callback")
					for _, name in ipairs({ "pending_lifecycle_callbacks", "pending_post_callback_actions",
						"pending_ordered_input_actions" }) do
						assert_eq(synthetic.stats()[name], 0, label .. " " .. method .. ": " .. name)
					end
					World.settle(fixture)
				end
				assert_eq(World.logged(fixture, "error"), 2, label .. ": each refusal is logged")
				helpers.assert_true(fixture.logs[1]:find(case.detail, 1, true) ~= nil,
					label .. ": the native reason is kept, got: " .. fixture.logs[1]:sub(1, 200))
				primary.refuse = nil
				synthetic.defer_after_callback("unit", record, "accepted")
				World.settle(fixture)
				assert_eq(runs, { "accepted" }, label .. ": only accepted work runs")
			end)
		end
	end)

	helpers.it("keeps a transaction's own callback for the next wake", function()
		with_dispatchers(function(synthetic, fixture, primary, backup, record, runs)
			primary.refuse, backup.refuse = REFUSALS["answers nil"], REFUSALS["answers nil"]
			fixture.fail_next_do_after = true
			local tx = synthetic.begin("unit.settled", "action")
			synthetic.on_complete(tx, function(_, status) record(status) end)
			synthetic.seal(tx)
			assert_eq(synthetic.stats().pending_lifecycle_callbacks, 1, "the owner's callback stays queued")
			assert_eq(synthetic.stats().pending_post_callback_actions, 0, "without counting as user work")
			primary.refuse = nil
			synthetic.defer_after_callback("unit", record, "next")
			World.settle(fixture)
			assert_eq(runs, { "complete", "next" }, "it runs first with the next wake")
		end)
	end)
end)
