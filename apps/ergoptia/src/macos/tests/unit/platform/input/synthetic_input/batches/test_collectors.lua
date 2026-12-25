--- tests/unit/platform/input/synthetic_input/batches/test_collectors.lua

--- ==============================================================================
--- MODULE: Synthetic Output Collectors
--- DESCRIPTION:
--- Collects the output of an event-tap callback and of a private paced run, and
--- runs emitters under a transaction. Scopes are always restored, and a paced run
--- cannot be closed while any of its output has no committed owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local API = "adapters.synthetic_input."
local TERMINAL_PID = 4242


--- Emits one erase under a transaction inside the open paced run and prepares it.
--- @param world table Batches world.
--- @param record table Transaction record.
--- @return table owner
local function prepare_erase(world, record)
	world.input.emit_key_stroke({}, "delete", 0, record.tx)
	return world.input.prepare_collected_paced(record.tx, 1, 20000, { pid = function() return TERMINAL_PID end })
end


helpers.describe("synthetic input batches: private paced runs", function()
	helpers.it("opens one run at a time and never inside another collector", function()
		Batches.run(function(world)
			local input = world.input
			local nested = API .. "enter_paced_collection: nested collector is forbidden"
			local outside = API .. "leave_paced_collection: no private paced collector"
			helpers.assert_eq(input.is_collecting_callback(), false, "nothing is collected at rest")
			Batches.assert_refused(outside, "leaving a run that never started", input.leave_paced_collection)
			input.enter_callback()
			helpers.assert_eq(input.is_collecting_callback(), true, "an event-tap callback collects")
			Batches.assert_refused(nested, "a run inside a callback", input.enter_paced_collection)
			Batches.assert_refused(outside, "leaving a callback as a run", input.leave_paced_collection)
			input.leave_callback()
			helpers.assert_eq(input.is_collecting_callback(), false, "the callback is over")
			input.enter_paced_collection()
			helpers.assert_eq(input.is_collecting_callback(), true, "a paced run collects")
			Batches.assert_refused(nested, "a run inside a run", input.enter_paced_collection)
			helpers.assert_eq(input.leave_paced_collection(), true, "an empty run can be left")
			helpers.assert_eq(input.is_collecting_callback(), false, "the run is over")
		end)
	end)

	helpers.it("closes only when every batch is owned or over", function()
		Batches.run(function(world)
			local input = world.input
			local rule = API .. "leave_paced_collection: output lacks paced ownership"
			world.fixture.live_applications = { [TERMINAL_PID] = { pid = function() return TERMINAL_PID end } }
			local collector = input.enter_paced_collection()
			local dropped, failed = world.open("replacement"), world.open("replacement")
			input.emit_key_stroke({}, "a", 0, dropped.tx)
			input.cancel(dropped.tx)
			local record = world.open("replacement")
			local owner = prepare_erase(world, record)
			Batches.assert_refused(rule, "a prepared but uncommitted batch", input.leave_paced_collection)
			helpers.assert_eq(input.is_collecting_callback(), true, "a refused exit must keep the run open")
			input.seal(record.tx)
			input.authorize_collected_paced(owner)
			input.commit_collected_paced(owner)
			input.emit_key_stroke({}, "b", 0, failed.tx)
			Batches.assert_refused(rule, "a batch nobody owns", input.leave_paced_collection)
			input.cancel(failed.tx)
			helpers.assert_eq(#collector.batches, 3, "the run held three batches")
			helpers.assert_eq(input.leave_paced_collection(), true, "owned and ended batches let the run close")
			helpers.assert_eq(input.is_collecting_callback(), false, "the run is over")
			world.settle()
			helpers.assert_eq(record.completions[1], "complete", "the committed erase must be typed")
			helpers.assert_eq(world.fixture.targeted_key_posts, 2, "only the committed erase may be posted")
		end)
	end)

	helpers.it("refuses to close over loose events and over unnamed transactions", function()
		Batches.run(function(world)
			local input = world.input
			local collector = input.enter_paced_collection()
			collector.events[1] = {}
			Batches.assert_refused(API .. "leave_paced_collection: unowned events remain", "a loose event",
				input.leave_paced_collection)
			collector.events[1] = nil
			input.emit_key_stroke({}, "a", 0)
			local implicit = next(collector.implicit_transactions)
			input.cancel(implicit)
			Batches.assert_refused(API .. "leave_paced_collection: implicit transactions are forbidden",
				"an emitter without its transaction", input.leave_paced_collection)
		end)
	end)
end)


helpers.describe("synthetic input batches: running under a transaction", function()
	helpers.it("binds the innermost transaction and restores the outer one, even after an error", function()
		Batches.run(function(world)
			local input = world.input
			local outer, inner = world.open(), world.open()
			helpers.assert_nil(input.current_transaction(), "no transaction is bound at rest")
			input.with_transaction(outer.tx, function()
				helpers.assert_true(input.current_transaction() == outer.tx, "the outer transaction is bound")
				Batches.assert_refused("emitter broke", "a failing emitter", input.with_transaction, inner.tx, function()
					helpers.assert_true(input.current_transaction() == inner.tx, "the inner transaction is bound")
					error("emitter broke")
				end)
				helpers.assert_true(input.current_transaction() == outer.tx, "the outer transaction is bound again")
			end)
			helpers.assert_nil(input.current_transaction(), "no transaction stays bound")
		end)
	end)

	helpers.it("passes every argument and result through, holes included", function()
		Batches.run(function(world)
			local received
			local results = table.pack(world.input.with_transaction(world.open().tx, function(...)
				received = table.pack(...)
				return nil, "two", nil
			end, "one", nil, "three", nil))
			helpers.assert_eq(received.n, 4, "every argument is passed")
			helpers.assert_eq(received[1] .. received[3], "onethree", "arguments keep their place")
			helpers.assert_eq(results.n, 3, "every result is returned")
			helpers.assert_eq(results[2], "two", "results keep their place")
		end)
	end)

	helpers.it("refuses a transaction that takes no more output", function()
		Batches.run(function(world)
			local input = world.input
			local rule = API .. "with_transaction: "
			local record = world.open()
			local run = function() return "ran" end
			Batches.assert_refused(rule .. "fn must be a function", "a missing emitter", input.with_transaction, record.tx, nil)
			local token = input.retain(record.tx)
			input.seal(record.tx)
			helpers.assert_eq(input.with_transaction(record.tx, run), "ran", "a retained producer may still emit")
			input.release(record.tx, token)
			Batches.assert_refused(rule .. "transaction is inactive", "a completed transaction",
				input.with_transaction, record.tx, run)
			local cancelled = world.open()
			input.cancel(cancelled.tx)
			Batches.assert_refused(rule .. "transaction is inactive", "a cancelled transaction",
				input.with_transaction, cancelled.tx, run)
			local sealed = world.open()
			local batch = input.begin_batch(sealed.tx)
			input.seal(sealed.tx)
			Batches.assert_refused(rule .. "sealed transaction is not retained", "a sealed transaction without producer",
				input.with_transaction, sealed.tx, run)
			input.discard_batch(batch)
		end)
	end)
end)
