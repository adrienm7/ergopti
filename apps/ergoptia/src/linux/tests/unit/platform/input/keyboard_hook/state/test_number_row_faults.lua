--- tests/unit/platform/input/keyboard_hook/state/test_number_row_faults.lua

--- ==============================================================================
--- MODULE: Each Write Of A Reordered Digit Going Wrong In Turn
--- DESCRIPTION:
--- A digit is Shift, key, Shift up; under a held Shift it is Shift up, key, Shift
--- down; then comes the key's own release. Each of these writes is refused, is
--- acknowledged with something that proves nothing, loses its source or ends the
--- capture. Whatever happens the desktop keeps no key down, the hotstrings hear
--- of no digit that was not proved, and what cannot be settled stays a debt that
--- refuses the next capture until
--- the virtual keyboard is closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_rows")
local Broker = require("platform.input.modifier_broker")

local SHIFT, KEY_1 = 42, 2
local DOWN, REPEAT, UP = 1, 2, 0

--- A fault that writes, then answers `acknowledgement(receipt)`.
local function answering(acknowledgement)
	return function(write) return acknowledgement(write()) end
end

-- Acknowledgements that prove nothing: all of them must be read the same way.
local UNPROVED = {
	["two writes"] = answering(function() return { ok = true, native_writes = 2 } end),
	["half a write"] = answering(function() return { ok = true, native_writes = 0.5 } end),
	["less than no write"] = answering(function() return { ok = true, native_writes = -1 } end),
	["a count in text"] = answering(function() return { ok = true, native_writes = "1" } end),
	["no plain yes"] = answering(function(receipt) return { ok = 1, native_writes = receipt.native_writes } end),
	["no receipt"] = answering(function() return true end),
	["a failure"] = answering(function() error("the native port failed") end),
}

--- Runs `body(s, row, arm)`: after `arm({ [n] = fault })` the nth write from
--- then on goes through its fault.
local function with_faults(body)
	local faults, writes = {}, 0
	Rows.with_rows({ prepare = function(_, s)
		local broker = assert(Broker.attach(s.writer))
		for _, port in ipairs({ "edge", "handoff" }) do
			local base = broker[port]
			broker[port] = function(...)
				local arguments = { n = select("#", ...), ... }
				local function write() return base(unpack(arguments, 1, arguments.n)) end
				writes = writes + 1
				if faults[writes] then return faults[writes](write, s) end
				return write()
			end
		end
	end }, function(s, row)
		local plans = {}
		row.answer.prepare = function(plain, ...)
			local plan = plain(...)
			plans[#plans + 1] = plan
			return plan
		end
		body(s, row, function(chosen) faults, writes = chosen, 0 end)
		s.edge("a", KEY_1, UP, 900)
		for index, plan in ipairs(plans) do helpers.assert_eq(row.retired[plan], true, "native plan " .. index .. " is given back") end
	end)
end

--- Types a digit whose nth write is faulty, then releases everything. `nth` may
--- also be a table of faults by write.
--- @return table seen { press, release, typed, commits, releases, restarted }
---   `restarted` is what the same digit types in the next capture.
local function typed_with(held, nth, fault)
	local seen
	with_faults(function(s, row, arm)
		if held then s.edge("a", SHIFT, DOWN, 5) end
		Rows.wire(s)
		arm(type(nth) == "table" and nth or { [nth] = fault })
		s.edge("a", KEY_1, DOWN, 10)
		seen = { press = Rows.wire(s), typed = Rows.typed(row) }
		helpers.assert_eq(s.hook.isRunning(), seen.typed ~= "", "the press itself ends the capture unless it was proved")
		s.edge("a", KEY_1, UP, 20)
		seen.release = Rows.wire(s)
		seen.commits, seen.releases = Rows.count(row, "commit"), Rows.count(row, "release")
		helpers.assert_eq(next(s.broker.view().owners), nil, "no key stays owned")
		helpers.assert_eq(s.broker.has_debt(), false, "the desktop's state is known")
		helpers.assert_eq(s.hook.isRunning(), false, "the keyboard was given back")
		arm({})
		if held then s.edge("a", SHIFT, UP, 30) end
		Rows.start(s, "digits")
		Rows.wire(s)
		s.edge("a", KEY_1, DOWN, 100)
		s.edge("a", KEY_1, UP, 110)
		seen.restarted = s.hook.isRunning() and Rows.wire(s) or "not captured"
	end)
	return seen
end

local REORDERED, OWED = "42:1 2:1 42:0 2:0", "not captured"

--- Checks one case: { press, release, typed, commits, releases, restarted }.
local function assert_seen(seen, expected, message)
	helpers.assert_eq({ seen.press, seen.release, seen.typed, seen.commits, seen.releases, seen.restarted }, expected, message)
end

helpers.describe("keyboard hook: a digit held without any fault", function()
	helpers.it("gives back the plan of each repeat before its release", function()
		with_faults(function(s, row)
			s.edge("a", KEY_1, DOWN, 10)
			for at = 300, 360, 30 do s.edge("a", KEY_1, REPEAT, at) end
			local given = 0
			for _, call in ipairs(row.calls) do if call.name == "retire" then given = given + 1 end end
			helpers.assert_eq(given, 3, "only the plan of the last repeat is still in use")
		end)
	end)
end)

helpers.describe("keyboard hook: a digit whose write is not proved", function()
	local PLAIN = {
		{ "42:1 42:0", "", "", 0, 0, REORDERED },
		{ "42:1 2:1 2:0 42:0", "", "", 0, 1, REORDERED },
		{ "42:1 2:1 42:0 2:0", "", "", 0, 1, REORDERED },
		{ "42:1 2:1 42:0", "2:0", "1", 1, 0, REORDERED },
	}
	local SHIFTED = {
		{ "42:0", "", "", 0, 0, OWED },
		{ "42:0 2:1 2:0 42:1 42:0", "", "", 0, 1, REORDERED },
		{ "42:0 2:1 42:1 2:0 42:0", "", "", 0, 0, OWED },
		{ "42:0 2:1 42:1", "2:0 42:0", "&", 1, 0, REORDERED },
	}

	helpers.it("is taken back from the write that proved nothing", function()
		for name, fault in pairs(UNPROVED) do
			for nth, expected in ipairs(PLAIN) do
				assert_seen(typed_with(false, nth, fault), expected, name .. " at write " .. nth)
			end
		end
	end)

	helpers.it("is taken back under a held Shift, which no doubt presses again", function()
		for name, fault in pairs(UNPROVED) do
			for nth, expected in ipairs(SHIFTED) do
				assert_seen(typed_with(true, nth, fault), expected, name .. " at write " .. nth .. " under Shift")
			end
		end
	end)
end)

helpers.describe("keyboard hook: a digit whose write is refused or ends the capture", function()
	local function refused() return { ok = false, native_writes = 0 } end
	local function ending(write, s)
		local receipt = write()
		s.hook.stop()
		return receipt
	end

	helpers.it("leaves out only the refused write", function()
		assert_seen(typed_with(false, 1, refused), { "", "", "", 0, 0, REORDERED }, "the Shift")
		assert_seen(typed_with(false, 2, refused), { "42:1 42:0", "", "", 0, 0, REORDERED }, "the key")
		assert_seen(typed_with(false, 3, refused), { "42:1 2:1 2:0 42:0", "", "", 0, 1, REORDERED }, "the Shift's end")
		assert_seen(typed_with(false, 4, refused), { "42:1 2:1 42:0", "2:0", "1", 1, 1, REORDERED }, "the key's end")
	end)

	helpers.it("is taken back once when a write stops the capture", function()
		assert_seen(typed_with(false, 1, ending), { "42:1 42:0", "", "", 0, 0, REORDERED }, "in the Shift")
		assert_seen(typed_with(false, 2, ending), { "42:1 2:1 2:0 42:0", "", "", 0, 1, REORDERED }, "in the key")
		assert_seen(typed_with(false, 3, ending), { "42:1 2:1 42:0 2:0", "", "", 0, 1, REORDERED }, "in the Shift's end")
		assert_seen(typed_with(false, 4, ending), { "42:1 2:1 42:0", "2:0", "1", 1, 1, REORDERED }, "in the key's end")
	end)
end)

helpers.describe("keyboard hook: a digit whose taking back goes wrong too", function()
	local unproved = UNPROVED["no receipt"]
	local function refused() return { ok = false, native_writes = 0 } end

	helpers.it("tries a refused release again", function()
		assert_seen(typed_with(false, { [2] = unproved, [3] = refused }), { "42:1 2:1 42:0 2:0", "", "", 0, 1, REORDERED }, "the key")
		assert_seen(typed_with(false, { [2] = unproved, [4] = refused }), { "42:1 2:1 2:0 42:0", "", "", 0, 1, REORDERED }, "the Shift")
		assert_seen(typed_with(true, { [2] = unproved, [3] = refused }), { "42:0 2:1 42:1 2:0 42:0", "", "", 0, 1, REORDERED },
			"the key, once the held Shift is back")
	end)

	helpers.it("never presses a held Shift again after an unproved try", function()
		assert_seen(typed_with(true, { [2] = unproved, [4] = unproved }), { "42:0 2:1 2:0 42:1 42:0", "", "", 0, 0, OWED }, "the Shift")
	end)

	helpers.it("leaves a held Shift up when its keyboard cannot be read any more", function()
		local function losing(write, s)
			local receipt = write()
			local current = s.reader.source_current
			s.reader.source_current = function(...) return current(...) end
			return receipt
		end
		assert_seen(typed_with(true, 2, losing), { "42:0 2:1 2:0", "", "", 0, 0, OWED }, "the Shift")
	end)
end)

helpers.describe("keyboard hook: a lifted Shift nobody can vouch for", function()
	helpers.it("is owed until the virtual keyboard it was lifted on is closed", function()
		with_faults(function(s, row, arm)
			s.edge("a", SHIFT, DOWN, 5)
			arm({ UNPROVED["no receipt"] })
			s.edge("a", KEY_1, DOWN, 10)
			arm({})
			helpers.assert_eq({ s.hook.release_remapped(), Rows.count(row, "close") }, { false, 0 }, "the native rows stay open")
			assert(s.writer.close_owned(s.output))
			helpers.assert_eq({ s.hook.release_remapped(), Rows.count(row, "close") }, { true, 1 }, "nothing is owed to a closed keyboard")
			helpers.assert_eq({ s.hook.release_remapped(), Rows.count(row, "close") }, { true, 1 }, "and they are closed once")
		end)
	end)
end)

helpers.describe("keyboard hook: a digit whose repeat goes wrong", function()
	helpers.it("goes up at once, is heard once and leaves the row usable", function()
		for name, fault in pairs(UNPROVED) do
			for nth = 1, 3 do
				with_faults(function(s, row, arm)
					s.edge("a", KEY_1, DOWN, 10)
					Rows.wire(s)
					arm({ [nth] = fault })
					s.edge("a", KEY_1, REPEAT, 300)
					arm({})
					local message = name .. " at write " .. nth
					local ends = { "42:1 2:0 42:0", "42:1 2:2 2:0 42:0", "42:1 2:2 42:0 2:0" }
					helpers.assert_eq({ Rows.wire(s), Rows.typed(row), s.hook.isRunning() }, { ends[nth], "1", false }, message)
					helpers.assert_eq({ Rows.count(row, "commit"), Rows.count(row, "release") }, { 1, 1 }, message)
				end)
			end
		end
	end)
end)
