--- tests/unit/platform/input/uinput_writer/test_transaction_roster.lua

--- ==============================================================================
--- MODULE: uinput Writer Transaction Roster
--- DESCRIPTION:
--- A reservation knows exactly which keys the kernel acknowledged as down. It
--- closes only on that roster restored, or on the very roster its owner declares,
--- and an observer proves the same roster without touching the channel.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")

-- Far enough apart that no table order happens to sort them.
local UNSORTED = { 100, 29, 42, 54, 200, 56, 97, 125, 1 }
local SORTED = { 1, 29, 42, 54, 56, 97, 100, 125, 200 }

--- Opens a captured channel holding the given keys.
local function holding(codes)
	local session = Channel.new()
	local capability, keyboard = session.own()
	for _, code in ipairs(codes) do helpers.assert_eq(session.writer.emit(code, 1), true) end
	keyboard.frames = {}
	session.log.take()
	return session, capability, keyboard
end

--- Four places of which the second is empty: the length still counts four.
local function holed(first, extra)
	local list = {}
	for _, code in ipairs({ first, 1, 42, 54 }) do list[#list + 1] = code end
	list[2] = nil
	for index, code in pairs(extra or {}) do list[index] = code end
	helpers.assert_eq(#list, 4, "the hole is inside the list")
	return list
end

--- Reserves the output, then sends the given transitions.
local function reserve(session, capability, transitions)
	local token = session.writer.acquire_transaction(capability)
	helpers.assert_type(token, "table")
	for _, row in ipairs(transitions or {}) do
		helpers.assert_eq(session.writer.transaction_emit(token, row[1], row[2]), true)
	end
	return token
end





-- =============================================
-- =============================================
-- ======= 1/ Holding and restoring keys =======
-- =============================================
-- =============================================

helpers.describe("uinput_writer: transaction restoration", function()
	helpers.it("lists the held and the original keys in ascending order", function()
		local session, capability = holding(UNSORTED)
		helpers.assert_eq(session.writer.output_view(capability).down, SORTED)
		local token = reserve(session, capability)
		helpers.assert_eq(session.writer.transaction_view(token),
			{ generation = 1, write_epoch = 9, down = SORTED, baseline = SORTED, restored = true })
	end)

	helpers.it("releases the added keys, then presses the lifted ones, each in ascending order", function()
		local session, capability, keyboard = holding({ 97, 29, 125, 42, 56 })
		local transitions = {}
		for _, code in ipairs({ 125, 42, 97, 29, 56 }) do transitions[#transitions + 1] = { code, 0 } end
		for _, code in ipairs({ 200, 1, 100, 30, 54 }) do transitions[#transitions + 1] = { code, 1 } end
		local token = reserve(session, capability, transitions)
		keyboard.frames = {}
		helpers.assert_eq(session.writer.restore_transaction(token), true)
		helpers.assert_eq(Channel.trace(keyboard),
			"1:1:0 1:30:0 1:54:0 1:100:0 1:200:0 1:29:1 1:42:1 1:56:1 1:97:1 1:125:1")
		helpers.assert_eq(session.writer.release_transaction(token), true)
		helpers.assert_eq(session.writer.output_view(capability).down, { 29, 42, 56, 97, 125 })
	end)

	for name, transition in pairs({ ["an added key"] = { 30, 1 }, ["a lifted key"] = { 29, 0 } }) do
		helpers.it("does not release over " .. name .. ", and restores it", function()
			local session, capability = holding({ 29 })
			local token = reserve(session, capability, { transition })
			helpers.assert_eq(session.writer.transaction_view(token).restored, false)
			helpers.assert_eq(session.writer.release_transaction(token), false)
			helpers.assert_eq(session.writer.transaction_current(token), true, "the reservation stays")
			helpers.assert_eq(session.writer.restore_transaction(token), true)
			helpers.assert_eq(session.writer.transaction_view(token).restored, true)
			helpers.assert_eq(session.writer.release_transaction(token), true)
		end)

		helpers.it("stops restoring " .. name .. " at a refused write", function()
			local session, capability, keyboard = holding({ 29 })
			local token = reserve(session, capability, { transition })
			keyboard.frames = {}
			session.on("write", function() return false end, 2)
			helpers.assert_eq(session.writer.restore_transaction(token), false)
			helpers.assert_eq(#keyboard.frames, 2)
			helpers.assert_eq(session.writer.has_output_debt(), true)
			helpers.assert_eq(session.writer.transaction_view(token), nil)
			helpers.assert_eq(session.writer.retire_transaction(token), true, "only a retirement ends the debt")
			helpers.assert_eq(session.writer.has_output_debt(), false)
		end)
	end

	helpers.it("ends a reservation once, and leaves the next one alone", function()
		local session, capability = holding({})
		local writer = session.writer
		helpers.assert_eq(writer.retire_transaction({}), false, "nothing is reserved")
		helpers.assert_eq(writer.transaction_current({}), false)
		local first = reserve(session, capability)
		helpers.assert_eq(writer.release_transaction(first), true)
		local second = reserve(session, capability)
		for _, name in ipairs({ "transaction_current", "release_transaction", "restore_transaction",
			"retire_transaction" }) do
			helpers.assert_eq(writer[name](first), false, name .. " refuses an ended reservation")
		end
		helpers.assert_eq(writer.transaction_view(first), nil)
		helpers.assert_eq(writer.transaction_emit(first, 30, 1), false)
		helpers.assert_eq(writer.commit_transaction(first, {}), false)
		helpers.assert_eq(writer.transaction_current(second), true)
		helpers.assert_eq(writer.transaction_emit(second, 30, 1), true)
		helpers.assert_eq(writer.restore_transaction(first), false)
		helpers.assert_eq(writer.transaction_view(second).down, { 30 }, "an ended reservation releases no key of the next one")
		helpers.assert_eq(writer.retire_transaction(second), true)
		helpers.assert_eq(writer.is_open(), false)
		helpers.assert_eq(writer.acquire_transaction(capability), nil, "its output is gone")
		reserve(session, (session.own()))
		session.check()
	end)
end)

helpers.describe("uinput_writer: transaction restoration, part 2", function()
	helpers.it("keeps movements and the pointer out of a reservation", function()
		local session, capability = holding({})
		local early = reserve(session, capability)
		helpers.assert_eq(session.writer.release_pointer(), true, "no pointer exists yet")
		helpers.assert_eq(session.writer.release_transaction(early), true)
		helpers.assert_eq(session.writer.emit_relative(0, 1), true)
		helpers.assert_eq(session.writer.output_view(capability).write_epoch, 1, "a movement counts as one write")
		local token = reserve(session, capability)
		helpers.assert_eq(session.writer.emit_relative(0, 1), false)
		helpers.assert_eq(session.writer.release_pointer(), false)
		helpers.assert_eq(session.writer.has_pointer(), true)
		helpers.assert_eq(session.writer.release_transaction(token), true)
		helpers.assert_eq(session.writer.emit_relative(0, 1), true)
		helpers.assert_eq(session.writer.release_pointer(), true)
	end)
end)

helpers.describe("uinput_writer: the pointer of a captured output", function()
	helpers.it("is kept by a held button and not by a held key", function()
		local session = holding({ 30, 0x110 })
		helpers.assert_eq(session.writer.release_pointer(), false, "a button is down on it")
		helpers.assert_eq(session.writer.has_pointer(), true)
		helpers.assert_eq(session.writer.emit(0x110, 0), true)
		helpers.assert_eq(session.writer.release_pointer(), true, "a key is down on the keyboard only")
	end)
end)




-- ============================================
-- ============================================
-- ======= 2/ Persistent commits ==============
-- ============================================
-- ============================================

helpers.describe("uinput_writer: committing a persistent roster", function()
	local refused = {
		{ "a missing roster", { 29 }, nil },
		{ "a text", { 29 }, "29" },
		{ "a table with a metatable", { 29 }, setmetatable({ 29 }, {}) },
		{ "a key left out", { 29, 42 }, { 29 } },
		{ "a key that is not down", { 29 }, { 29, 42 } },
		{ "another key", { 29 }, { 42 } },
		{ "a descending order", { 29, 42 }, { 42, 29 } },
		{ "a repeated key", { 29, 42 }, { 29, 29, 42 } },
		{ "a repeated single key", { 42 }, { 42, 42 } },
		{ "a named field beside the list", { 29 }, { 29, name = 42 } },
		{ "a hole", { 29 }, { 29, nil, 42 } },
		{ "a hole hidden by a named field", { 29 }, { 29, nil, 42, name = 42 } },
		{ "a hole hidden by a fraction", { 29 }, { 29, nil, 42, [1.5] = 42 } },
		{ "a hole hidden by index 0", { 29 }, { 29, nil, 42, [0] = 42 } },
		{ "a hole inside its length", { 29 }, holed(29) },
		{ "a hole inside its length hidden by a named field", { 29 }, holed(29, { name = 42 }) },
		{ "a hole inside its length hidden by a fraction", { 29 }, holed(29, { [1.5] = 42 }) },
		{ "a hole inside its length hidden by index 0", { 29 }, holed(29, { [0] = 42 }) },
		{ "a hole inside its length hidden by an index past the end", { 29 }, holed(29, { [9] = 42 }) },
		{ "a hole hidden by an index past the end", { 29 }, { 29, nil, 42, [9] = 42 } },
	}
	for _, case in ipairs(refused) do
		helpers.it("refuses " .. case[1], function()
			local session, capability = holding(case[2])
			local token = reserve(session, capability)
			helpers.assert_eq(session.writer.commit_transaction(token, case[3]), false)
			helpers.assert_eq(session.writer.transaction_current(token), true, "the reservation stays")
			helpers.assert_eq(session.writer.commit_transaction(token, case[2]), true)
			helpers.assert_eq(session.writer.transaction_current(token), false)
			helpers.assert_eq(session.writer.output_current(capability), true)
		end)
	end

	helpers.it("accepts the exact ascending roster, empty or not", function()
		local session, capability = holding({})
		helpers.assert_eq(session.writer.commit_transaction(reserve(session, capability), {}), true)
		local token = reserve(session, capability, { { 42, 1 }, { 29, 1 }, { 97, 1 } })
		helpers.assert_eq(session.writer.commit_transaction(token, { 29, 42, 97 }), true)
		helpers.assert_eq(session.writer.output_view(capability).down, { 29, 42, 97 })
	end)
end)




-- ============================================
-- ============================================
-- ======= 3/ Pure observers ==================
-- ============================================
-- ============================================

helpers.describe("uinput_writer: observing the captured roster", function()
	helpers.it("proves the exact cursor and roster, in any order", function()
		local session, capability, keyboard = holding({ 29, 42 })
		local observer = session.writer.capture_output_observer(capability, session.writer.capture_output)
		helpers.assert_eq(observer(capability, 2, { 29, 42 }), true)
		helpers.assert_eq(observer(capability, 2, { 42, 29 }), true)
		helpers.assert_eq(session.writer.emit(42, 0), true)
		helpers.assert_eq(observer(capability, 3, { 29 }), true)
		helpers.assert_eq(#keyboard.frames, 2, "an observation writes nothing")
	end)

	helpers.it("refuses any other cursor or roster", function()
		local session, capability = holding({ 29, 42, 30 })
		local observer = session.writer.capture_output_observer(capability)
		local down = { 29, 42, 30 }
		local cases = {
			{ "an older cursor", 2, down }, { "a later cursor", 4, down }, { "no cursor", nil, down },
			{ "no roster", 3, nil }, { "a metatable", 3, setmetatable({ 29, 42, 30 }, {}) },
			{ "a key left out", 3, { 29, 42 } }, { "a key that is not down", 3, { 29, 42, 30, 31 } },
			{ "a repeated key", 3, { 29, 42, 30, 30 } }, { "a repetition instead of a key", 3, { 29, 42, 42 } },
			{ "a text code", 3, { 29, 42, "30" } }, { "a named field", 3, { 29, 42, name = 30 } },
			{ "a hole", 3, { 29, 42, nil, 30 } },
			{ "a hole hidden by a named field", 3, { 29, nil, 42, name = 30 } },
			{ "a hole hidden by a fraction", 3, { 29, nil, 42, [1.5] = 30 } },
			{ "a hole hidden by index 0", 3, { 29, nil, 42, [0] = 30 } },
			{ "a hole hidden by an index past the end", 3, { 29, nil, 42, [9] = 30 } },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(observer(capability, case[2], case[3]), false, case[1])
		end
		helpers.assert_eq(observer({}, 3, down), false, "a forged capability")
		helpers.assert_eq(observer(capability, 3, down), true)
	end)

	helpers.it("refuses a hole of an otherwise complete roster", function()
		local session, capability = holding({ 29, 42 })
		local observer = session.writer.capture_output_observer(capability)
		helpers.assert_eq(observer(capability, 2, { 29, nil, 42 }), false)
		helpers.assert_eq(session.writer.emit(54, 1), true)
		helpers.assert_eq(observer(capability, 3, holed(29)), false, "inside its length")
	end)

	helpers.it("refuses a complete roster whose last key has no place", function()
		local session, capability = holding({ 29, 42, 54, 30 })
		local observer = session.writer.capture_output_observer(capability)
		for name, extra in pairs({ ["a name"] = { name = 30 }, ["a fraction"] = { [1.5] = 30 }, ["index 0"] = { [0] = 30 },
			["an index past the end"] = { [9] = 30 } }) do
			helpers.assert_eq(observer(capability, 4, holed(29, extra)), false, name)
		end
		helpers.assert_eq(observer(capability, 4, { 29, 42, 54, 30 }), true)
	end)

	helpers.it("refuses a key named twice where one is held", function()
		local session, capability = holding({ 29 })
		local observer = session.writer.capture_output_observer(capability)
		helpers.assert_eq(observer(capability, 1, { 29, 29 }), false)
	end)
end)

helpers.describe("uinput_writer: observing the captured roster, part 2", function()
	helpers.it("refuses while the channel cannot vouch for its roster", function()
		local session, capability = holding({ 29 })
		local writer, observer = session.writer, session.writer.capture_output_observer(capability)
		for _, name in ipairs({ "capture_output_observer", "output_view" }) do
			local original = writer[name]
			writer[name] = function() end
			helpers.assert_eq(observer(capability, 1, { 29 }), false, name .. " was replaced")
			writer[name] = original
		end
		local token = reserve(session, capability)
		helpers.assert_eq(observer(capability, 1, { 29 }), false, "a reservation is running")
		writer.release_transaction(token)
		helpers.assert_eq(observer(capability, 1, { 29 }), true)
		helpers.assert_eq(writer.emit(30, 2), true)
		helpers.assert_eq(observer(capability, 2, { 29 }), false, "a repeat without a press leaves it unknown")

		session, capability = holding({ 29 })
		observer = session.writer.capture_output_observer(capability)
		session.on("write", function() return false end)
		session.writer.emit(30, 1)
		helpers.assert_eq(observer(capability, 2, { 29 }), false, "a lost write is a debt")
	end)
end)

helpers.describe("uinput_writer: observing the captured roster, part 2", function()
	helpers.it("belongs to one output and outlives it only to say it was retired", function()
		local session, capability = holding({})
		local writer = session.writer
		local observer, retired = writer.capture_output_observer(capability)
		local again, same = writer.capture_output_observer(capability)
		helpers.assert_true(rawequal(again, observer) and rawequal(same, retired), "one pair of observers per output")
		helpers.assert_eq(writer.capture_output_observer({}), nil)
		helpers.assert_eq(writer.capture_output_observer(capability, function() end), nil, "a foreign getter")
		helpers.assert_eq(retired(capability), false)
		helpers.assert_eq(writer.close_owned(capability), true)
		helpers.assert_eq(retired(capability), true)
		helpers.assert_eq(retired({}), false)
		local successor = session.own()
		helpers.assert_eq(observer(capability, 0, {}), false)
		helpers.assert_eq(observer(successor, 0, {}), false, "an observer never follows the channel")
		helpers.assert_eq(retired(successor), false)
		local fresh, unretired = writer.capture_output_observer(successor)
		helpers.assert_eq(fresh(successor, 0, {}), true)
		helpers.assert_eq(unretired(successor), false)
	end)
end)
