--- tests/unit/gestures/engine/actions/apple_shortcuts/test_native_protocol.lua

--- ==============================================================================
--- MODULE: Lines of the Signed Query Protocol (macOS)
--- DESCRIPTION:
--- One line at a time of the protocol the signed helper speaks: held, data,
--- pending, retired or refused. A line out of its place leaves the query
--- unsettled, since nothing proves then that the native query is over.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.apple_shortcuts_native_fixture")

local LIMIT = 90000

--- Starts a revalidation and feeds it one stream, then lets the helper exit.
--- @return table observed { settled, closes, calls, reason, inputs }
local function replay(stream, configure)
	local observed = {}
	Fixture.with(function(f)
		f.wires.WIRE = f.packet()
		local handle, outcome = f.revalidate()
		local task = f.tasks[1]
		if configure then configure(f, task) end
		helpers.assert_eq(handle.start(), true)
		for _, chunk in ipairs(type(stream) == "table" and stream or { stream }) do task.emit(chunk, "") end
		observed.closes = task.closes
		task.exit(0)
		observed.settled, observed.inputs = handle.isSettled(), task.inputs
		observed.calls, observed.reason = outcome.calls, outcome.reason
		helpers.assert_eq(handle.hasCleanupDebt(), not observed.settled)
	end)
	return observed
end

--- Asserts that a stream proves nothing: the query stays owed and is closed.
local function assert_owed(stream, label)
	local observed = replay(stream)
	helpers.assert_eq(observed.settled, false, label)
	helpers.assert_eq(observed.calls, 0, label)
	helpers.assert_true(observed.closes > 0, label .. ": the helper is told to stop")
end

--- Asserts that a stream settles the query with one answer.
local function assert_settled(stream, reason, label)
	local observed = replay(stream)
	helpers.assert_eq({ observed.settled, observed.calls, observed.reason }, { true, 1, reason }, label)
end

helpers.describe("a complete protocol stream (macOS)", function()
	helpers.it("is activated once held, and settles the query", function()
		local observed = replay("Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED 0\n")
		helpers.assert_eq(observed.inputs, { "ACTIVATE\n" })
		helpers.assert_eq({ observed.settled, observed.calls, observed.reason, observed.closes },
			{ true, 1, "service_retirement_unqualified", 0 })
	end)

	helpers.it("may be cut anywhere", function()
		assert_settled({ "Q1 HE", "LD\nQ1 DA", "TA WIRE", "\n", "", "Q1 RETIRED 0", "\n" },
			"service_retirement_unqualified", "cut")
	end)

	helpers.it("may retire with a failure or be refused before it is held", function()
		assert_settled("Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED 3\n", "query_refused", "status 3")
		assert_settled("Q1 HELD\nQ1 RETIRED 255\n", "query_refused", "status 255")
		assert_settled("Q1 HELD\nQ1 RETIRED 0\n", "query_refused", "no data")
		assert_settled("Q1 REFUSED 0\n", "query_refused", "refused")
		assert_settled("Q1 REFUSED 2147483647\n", "query_refused", "the largest refusal")
	end)

	helpers.it("may announce that it is still retiring, at most three times", function()
		local held, pending, retired = "Q1 HELD\n", "Q1 PENDING 12\n", "Q1 RETIRED 0\n"
		local observed = replay(held .. pending .. pending .. pending .. retired)
		helpers.assert_eq({ observed.settled, observed.calls, observed.reason, observed.closes },
			{ true, 1, "query_refused", 3 })
		assert_owed(held .. pending .. pending .. pending .. pending .. retired, "a sixth line")
		helpers.assert_eq(replay(held .. "Q1 DATA WIRE\n" .. pending .. retired).reason, "query_refused",
			"data of a query that had to be stopped is dropped")
	end)
end)

helpers.describe("a protocol line out of its place (macOS)", function()
	helpers.it("proves nothing", function()
		for label, stream in pairs({
			["unknown"] = "Q2 HELD\nQ1 RETIRED 0\n", ["blank"] = "\nQ1 RETIRED 0\n",
			["held twice"] = "Q1 HELD\nQ1 HELD\nQ1 RETIRED 0\n",
			["data before held"] = "Q1 DATA WIRE\nQ1 RETIRED 0\n",
			["data twice"] = "Q1 HELD\nQ1 DATA WIRE\nQ1 DATA WIRE\nQ1 RETIRED 0\n",
			["unreadable data"] = "Q1 HELD\nQ1 DATA OTHER\nQ1 RETIRED 0\n",
			["retired twice"] = "Q1 HELD\nQ1 RETIRED 0\nQ1 RETIRED 0\n",
			["status above 255"] = "Q1 HELD\nQ1 RETIRED 256\n", ["padded status"] = "Q1 HELD\nQ1 RETIRED 007\n",
			["negative status"] = "Q1 HELD\nQ1 RETIRED -1\n", ["no status"] = "Q1 HELD\nQ1 RETIRED \n",
			["endless status"] = "Q1 HELD\nQ1 RETIRED " .. string.rep("9", 40) .. "\n",
			["refusal too large"] = "Q1 REFUSED 2147483648\n", ["refused once held"] = "Q1 HELD\nQ1 REFUSED 1\n",
			["pending without its number"] = "Q1 HELD\nQ1 PENDING\nQ1 RETIRED 0\n",
		}) do assert_owed(stream, label) end
	end)

	helpers.it("drops the rest of its chunk, and closes the helper at once", function()
		helpers.assert_eq(replay("Q1 BAD\nQ1 HELD\nQ1 RETIRED 0\n").closes, 1)
		helpers.assert_eq(replay("\n").closes, 1)
	end)

	helpers.it("is also an unfinished line after the retirement", function()
		local observed = replay("Q1 HELD\nQ1 RETIRED 0\nQ1")
		helpers.assert_eq({ observed.settled, observed.calls }, { false, 0 })
	end)

	helpers.it("is also a failed decoding", function()
		local observed = replay("Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED 0\n", function(f) f.decode_error = true end)
		helpers.assert_eq({ observed.settled, observed.closes }, { false, 1 })
	end)
end)

helpers.describe("the bounds of the protocol (macOS)", function()
	helpers.it("a payload may fill the reply limit, and no more", function()
		for extra, settled in pairs({ [0] = true, [1] = false }) do
			local observed = replay("Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED 0\n", function(f)
				f.wires.WIRE = f.packet() .. string.rep(" ", 65536 + extra - #f.packet())
			end)
			helpers.assert_eq(observed.settled, settled, extra .. " byte(s) more")
			helpers.assert_eq(observed.reason, settled and "service_retirement_unqualified" or nil)
		end
	end)

	--- A complete stream of exactly `size` bytes, its data under one long wire name.
	local function stream_of(size)
		local wire = string.rep("W", size - #"Q1 HELD\nQ1 DATA \nQ1 RETIRED 0\n")
		return { "Q1 HELD\n", "Q1 DATA " .. wire .. "\n", "Q1 RETIRED 0\n" }, wire
	end

	helpers.it("the whole stream may fill the protocol limit, and no more", function()
		for extra, settled in pairs({ [0] = true, [1] = false }) do
			local stream, wire = stream_of(LIMIT + extra)
			local observed = replay(stream, function(f) f.wires[wire] = f.packet() end)
			helpers.assert_eq(observed.settled, settled, extra .. " byte(s) more")
		end
	end)

	helpers.it("counts what came during the start once", function()
		Fixture.with(function(f)
			local stream, wire = stream_of(LIMIT)
			f.wires[wire] = f.packet()
			f.on_start = function(task) for _, chunk in ipairs(stream) do task.emit(chunk, "") end end
			local handle, outcome = f.revalidate()
			helpers.assert_eq(handle.start(), true)
			f.tasks[1].exit(0)
			helpers.assert_eq({ outcome.calls, outcome.reason }, { 1, "service_retirement_unqualified" })
		end)
	end)

	helpers.it("closes the helper once when the stream is too long", function()
		Fixture.with(function(f)
			local handle, outcome = f.revalidate()
			handle.start()
			f.tasks[1].emit(string.rep("x", LIMIT + 1), "")
			f.tasks[1].exit(0)
			helpers.assert_eq({ f.tasks[1].closes, outcome.calls }, { 1, 0 })
		end)
	end)

	helpers.it("asks the picker's owner for its reply through the same lines", function()
		for status, reason in pairs({ ["0"] = "none", ["1"] = "query_refused" }) do
			Fixture.with(function(f)
				local outcome, task = f.discover()
				f.wires.WIRE = f.packet("discover")
				task.emit("Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED " .. status .. "\n", "")
				task.exit(0)
				helpers.assert_eq({ outcome.calls, outcome.reason or "none" }, { 1, reason })
			end)
		end
	end)

	helpers.it("reads any text on its error stream, or no text at all, as a fault", function()
		local GOOD = "Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED 0\n"
		for index, case in ipairs({ { GOOD, "warning", false }, { 5, "", false }, { GOOD, nil, true } }) do
			Fixture.with(function(f)
				f.wires.WIRE = f.packet()
				local handle = f.revalidate()
				handle.start()
				helpers.assert_eq(f.tasks[1].emit(case[1], case[2]), true, "the stream stays open")
				f.tasks[1].emit(nil, nil)
				if case[3] == false then f.tasks[1].emit(GOOD, "") end
				f.tasks[1].exit(0)
				helpers.assert_eq(handle.isSettled(), case[3], "case " .. index)
			end)
		end
	end)
end)
