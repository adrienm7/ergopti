--- tests/unit/gestures/engine/actions/apple_shortcuts/test_native_custody.lua

--- ==============================================================================
--- MODULE: Custody of the Signed Query Helper (macOS)
--- DESCRIPTION:
--- The life of one helper process: its construction, its start, each way to stop
--- it, its exit, and what the consumer that revalidates a stored shortcut is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.apple_shortcuts_native_fixture")

local GOOD = "Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED 0\n"

helpers.describe("the construction and start of a query (macOS)", function()
	helpers.it("asks for one identifier when it revalidates, none when it discovers", function()
		Fixture.with(function(f)
			f.revalidate()
			helpers.assert_eq(f.tasks[1].args, { "--automation-query-worker", "revalidate", "1", Fixture.ID })
		end)
		Fixture.with(function(f)
			f.discover()
			helpers.assert_eq(f.tasks[1].args, { "--automation-query-worker", "discover", "1" })
		end)
	end)

	helpers.it("answers no handle when no process could be built", function()
		Fixture.with(function(f)
			f.refuse_construction = true
			helpers.assert_nil((f.revalidate()))
		end)
	end)

	helpers.it("does not start a helper that failed while it was built", function()
		Fixture.with(function(f)
			f.on_construct = function(task) task.emit("", "warning") end
			local handle = f.revalidate()
			helpers.assert_eq(handle.start(), false)
			helpers.assert_eq(f.tasks[1].starts, 0)
		end)
	end)

	helpers.it("starts once: a second start stops the query", function()
		Fixture.with(function(f)
			local handle = f.revalidate()
			helpers.assert_eq(handle.start(), true)
			helpers.assert_eq(handle.start(), false)
			helpers.assert_eq({ f.tasks[1].starts, f.tasks[1].closes }, { 1, 1 })
		end)
	end)

	helpers.it("activates nothing before the start is acknowledged", function()
		Fixture.with(function(f)
			local during
			f.on_start = function(task) task.emit("Q1 HELD\n", ""); during = #task.inputs end
			helpers.assert_eq(f.revalidate().start(), true)
			helpers.assert_eq({ during, #f.tasks[1].inputs }, { 0, 1 })
		end)
	end)

	helpers.it("is refused when the start is, and closes the helper", function()
		Fixture.with(function(f)
			f.on_construct = function(task) task.accepts_start = false end
			local handle = f.revalidate()
			helpers.assert_eq(handle.start(), false)
			helpers.assert_eq(f.tasks[1].closes, 1)
			helpers.assert_eq(f.native.available(), false, "an attempted helper still owes its retirement")
		end)
	end)

	helpers.it("is refused when the helper already failed or is retiring at the start", function()
		for label, during in pairs({ pending = function(task) task.emit("Q1 HELD\nQ1 PENDING 9\n", "") end,
			["exit code"] = function(task) task.emit("Q1 REFUSED 1\n", ""); task.exit(70) end }) do
			Fixture.with(function(f)
				f.on_start = during
				helpers.assert_eq(f.revalidate().start(), false, label)
			end)
		end
	end)

	helpers.it("closes the helper when it refuses the activation", function()
		Fixture.with(function(f)
			f.on_construct = function(task) task.accepts_input = false end
			local handle = f.revalidate()
			handle.start()
			f.tasks[1].emit("Q1 HELD\n", "")
			helpers.assert_eq({ #f.tasks[1].inputs, f.tasks[1].closes }, { 1, 1 })
			helpers.assert_eq(handle.hasCleanupDebt(), true)
		end)
	end)
end)

helpers.describe("stopping a query (macOS)", function()
	helpers.it("before its start stops the process and settles without a protocol", function()
		Fixture.with(function(f)
			local handle, outcome = f.revalidate()
			helpers.assert_eq(handle.hasCleanupDebt(), false)
			local task = f.tasks[1]
			task.terminate = function() task.stops = task.stops + 1; task.physical = true; return true end
			helpers.assert_eq({ handle.terminate() }, { true, "settled" })
			helpers.assert_eq({ outcome.calls, outcome.success, outcome.reason }, { 1, false, "query_refused" })
			helpers.assert_eq({ handle.terminate() }, { true, "settled" })
			helpers.assert_eq(task.stops, 1, "a settled query has nothing left to stop")
			helpers.assert_eq(handle.start(), false)
			helpers.assert_eq(task.starts, 0)
			local stops = task.stops
			task.emit("Q1 HELD\n", "")
			helpers.assert_eq({ task.stops, handle.isSettled(), handle.hasCleanupDebt() }, { stops, true, false },
				"late output of a stopped helper changes nothing")
			helpers.assert_eq(f.native.available(), true)
		end)
	end)

	helpers.it("before its start waits for the process that is not gone yet", function()
		for _, accepted in ipairs({ true, false }) do
			Fixture.with(function(f)
				local handle, outcome = f.revalidate()
				f.tasks[1].accepts_stop = accepted
				helpers.assert_eq({ handle.terminate() }, { accepted, accepted and "pending" or "refused" })
				helpers.assert_eq({ outcome.calls, handle.hasCleanupDebt(), f.native.available() }, { 0, true, false })
				f.tasks[1].settle()
				helpers.assert_eq({ outcome.calls, handle.isSettled(), f.native.available() }, { 1, true, true })
			end)
		end
	end)

	helpers.it("once started only closes its input, and answers whether it could", function()
		for _, accepted in ipairs({ true, false }) do
			Fixture.with(function(f)
				local handle = f.revalidate()
				handle.start()
				f.tasks[1].accepts_close = accepted
				helpers.assert_eq({ handle.terminate() }, { accepted, accepted and "pending" or "refused" })
				helpers.assert_eq({ f.tasks[1].closes, f.tasks[1].stops }, { 1, 0 })
			end)
		end
	end)

	helpers.it("whose helper left without a receipt is refused, and stays owed", function()
		Fixture.with(function(f)
			local handle = f.revalidate()
			handle.start()
			helpers.assert_eq(handle.hasCleanupDebt(), false)
			f.tasks[1].exit(0)
			helpers.assert_eq(handle.hasCleanupDebt(), true)
			helpers.assert_eq({ handle.terminate() }, { false, "refused" })
			helpers.assert_eq(f.tasks[1].closes, 0, "a helper that left has no input to close")
			helpers.assert_eq(f.native.available(), false)
		end)
	end)
end)

helpers.describe("the settlement of a query (macOS)", function()
	helpers.it("comes from the exit or from the process owner, whichever is last", function()
		for label, finish in pairs({
			["exit alone"] = function(task) task.emit(GOOD, ""); task.exit(0) end,
			["owner alone"] = function(task) task.emit(GOOD, ""); task.settle() end,
			["stream last"] = function(task) task.settle(); task.emit(GOOD, "") end,
			["in the exit itself"] = function(task) task.exit(0, GOOD) end,
			["both"] = function(task) task.emit(GOOD, ""); task.exit(0); task.settle() end,
		}) do
			Fixture.with(function(f)
				f.wires.WIRE = f.packet()
				local handle, outcome = f.revalidate()
				handle.start()
				finish(f.tasks[1])
				helpers.assert_eq({ outcome.calls, outcome.reason }, { 1, "service_retirement_unqualified" }, label)
				helpers.assert_eq({ handle.isSettled(), f.native.available() }, { true, true }, label)
				helpers.assert_eq({ handle.terminate() }, { true, "settled" }, label)
			end)
		end
	end)

	helpers.it("never comes after a failed exit", function()
		Fixture.with(function(f)
			f.wires.WIRE = f.packet()
			local handle, outcome = f.revalidate()
			handle.start()
			f.tasks[1].emit(GOOD, "")
			f.tasks[1].exit(1)
			helpers.assert_eq({ outcome.calls, handle.isSettled() }, { 0, false })
		end)
	end)

	helpers.it("is told to every observer once, one that raises included, and at once when it is over", function()
		Fixture.with(function(f)
			local told = {}
			local handle = f.revalidate()
			helpers.assert_eq(handle.onSettled("not a function"), false)
			helpers.assert_eq(handle.onSettled(function() told[#told + 1] = "first"; error("observer") end), true)
			helpers.assert_eq(handle.onSettled(function() told[#told + 1] = "second" end), true)
			handle.start()
			f.tasks[1].emit("Q1 REFUSED 1\n", "")
			helpers.assert_eq(told, {})
			f.tasks[1].exit(0)
			f.tasks[1].settle()
			helpers.assert_eq(told, { "first", "second" })
			helpers.assert_eq(handle.onSettled(function() told[#told + 1] = "late" end), true)
			helpers.assert_eq(told, { "first", "second", "late" })
		end)
	end)

	helpers.it("drops the reply when the helper or the tool is gone at the end", function()
		for _, path in ipairs({ Fixture.HELPER, Fixture.CLI }) do
			Fixture.with(function(f)
				f.wires.WIRE = f.packet()
				local handle, outcome = f.revalidate()
				handle.start()
				f.tasks[1].emit(GOOD, "")
				f.files[path] = nil
				f.tasks[1].exit(0)
				helpers.assert_eq({ outcome.calls, outcome.reason }, { 1, "query_refused" }, path)
			end)
		end
	end)
end)

helpers.describe("the consumer of a stored shortcut (macOS)", function()
	--- Runs a revalidation whose consumer answers differently from one call on.
	local function outcome_when(answer, from)
		local result, task
		Fixture.with(function(f)
			f.wires.WIRE = f.packet()
			local calls = 0
			local handle, outcome = f.revalidate(function()
				calls = calls + 1
				if calls >= from then return answer(f) end
				return true
			end)
			task = f.tasks[1]
			result = { started = handle.start(), outcome = outcome }
			if result.started then task.emit(GOOD, ""); task.exit(0) end
		end)
		return result, task
	end

	helpers.it("must admit the start, the activation and the end, with a plain yes", function()
		for label, answer in pairs({ no = function() return false end, number = function() return 1 end,
			failure = function() error("consumer gone") end,
			["tool gone"] = function(f) f.files[Fixture.CLI] = nil; return true end }) do
			local start, start_task = outcome_when(answer, 1)
			helpers.assert_eq({ start.started, start_task.starts }, { false, 0 }, label)
			local held, held_task = outcome_when(answer, 2)
			helpers.assert_eq({ held.started, #held_task.inputs, held_task.closes }, { true, 0, 1 }, label)
			local final, final_task = outcome_when(answer, 3)
			helpers.assert_eq({ #final_task.inputs, final.outcome.calls, final.outcome.reason },
				{ 1, 1, "query_refused" }, label)
		end
	end)

	helpers.it("is refused before the start when the tool or the helper is gone", function()
		for _, path in ipairs({ Fixture.CLI, Fixture.HELPER }) do
			Fixture.with(function(f)
				local handle = f.revalidate()
				f.files[path] = nil
				helpers.assert_eq(handle.start(), false, path)
				helpers.assert_eq(f.tasks[1].starts, 0, path)
			end)
		end
	end)

	helpers.it("is refused for a replaced tool, even one put back while it is asked", function()
		Fixture.with(function(f)
			local tool = f.files[Fixture.CLI]
			local handle = f.revalidate(function() f.files[Fixture.CLI] = tool; return true end)
			f.files[Fixture.CLI] = Fixture.file({ ino = 99 })
			helpers.assert_eq(handle.start(), false)
			helpers.assert_eq(f.tasks[1].starts, 0)
		end)
	end)

	helpers.it("is told of a changed library as of any refusal", function()
		for label, changes in pairs({ nonce = { nonce = 2 }, operation = { operation = "discover" },
			truncated = { truncated = true } }) do
			Fixture.with(function(f)
				f.wires.WIRE = f.packet("revalidate", changes)
				local handle, outcome = f.revalidate()
				handle.start()
				f.tasks[1].emit(GOOD, "")
				f.tasks[1].exit(0)
				helpers.assert_eq({ outcome.success, outcome.reason }, { false, "query_refused" }, label)
				helpers.assert_nil(outcome.value, label)
			end)
		end
	end)
end)
