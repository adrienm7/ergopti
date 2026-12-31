--- tests/unit/platform/input/keyboard_hook/state/test_number_row_failures.lua

--- ==============================================================================
--- MODULE: A Reordered Digit That Fails Half-Way
--- DESCRIPTION:
--- Typing a digit takes up to three writes and two questions to the layout. When
--- one of them fails the hook cannot know what the application shows: it gives
--- the keyboard back, tells the hotstrings nothing, and leaves neither the key
--- nor a Shift pressed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_rows")

local SHIFT, CTRL, CAPS, KEY_1, KEY_2 = 42, 29, 58, 2, 3
local DOWN, REPEAT, UP = 1, 2, 0

local function edge(s, code, value, at_ms, id)
	s.edge(id or "a", code, value, at_ms)
	return Rows.wire(s)
end

--- Checks that the capture ended with nothing pressed and nothing typed.
local function assert_given_back(s, row, message)
	helpers.assert_eq(s.hook.isRunning(), false, message .. ": the keyboard is given back")
	helpers.assert_eq(s.hook.last_stop().deliberate, false, message)
	helpers.assert_eq(Rows.typed(row), "", message .. ": the hotstrings hear of nothing")
	helpers.assert_eq(next(s.broker.view().owners), nil, message .. ": no key stays owned")
end

local function none() return nil end
local function no() return false end
local function fails() error("the native port failed") end

-- { port, answer, what reaches the desktop, layout releases }
local REFUSED_PRESSES = {
	{ "desired", none, "", 0 },
	{ "desired", function(plain, plan) local wanted = plain(plan); return { code = KEY_2, shift = wanted.shift } end, "", 0 },
	{ "observe", none, "42:1 42:0", 0 },
	{ "observe", fails, "42:1 42:0", 0 },
	{ "commit", no, "42:1 2:1 42:0 2:0", 1 },
	{ "commit", fails, "42:1 2:1 42:0 2:0", 1 },
}

helpers.describe("keyboard hook: a digit the layout refuses half-way", function()

	helpers.it("is taken back key by key, and the capture ends", function()
		for index, case in ipairs(REFUSED_PRESSES) do
			Rows.with_rows(nil, function(s, row)
				row.answer[case[1]] = case[2]
				local message = case[1] .. " refusing, case " .. index
				helpers.assert_eq(edge(s, KEY_1, DOWN, 10), case[3], message)
				assert_given_back(s, row, message)
				helpers.assert_eq(Rows.count(row, "release"), case[4], message .. ": the layout hears of the key-up it saw go down")
				helpers.assert_eq(Rows.count(row, "close"), 1, message .. ": the native rows are closed")
			end)
		end
	end)

	helpers.it("ends the capture when the layout refuses the release", function()
		for _, answer in ipairs({ no, fails }) do
			Rows.with_rows(nil, function(s, row)
				edge(s, KEY_1, DOWN, 10)
				Rows.typed(row)
				row.answer.release = answer
				helpers.assert_eq(edge(s, KEY_1, UP, 20), "2:0", "the key itself went up")
				assert_given_back(s, row, "a refused release")
			end)
		end
	end)

	helpers.it("gives a digit back once however often the end asks for it", function()
		Rows.with_rows(nil, function(s, row)
			edge(s, KEY_1, DOWN, 10)
			local before = Rows.count(row, "retire")
			row.answer.release = no
			s.hook.stop()
			helpers.assert_eq(Rows.count(row, "retire") - before, 1, "a refused release is not retired again")
		end)
	end)

	helpers.it("needs no release from a layout session already gone", function()
		Rows.with_rows(nil, function(s, row)
			edge(s, KEY_1, DOWN, 10)
			row.answer.capture_current = no
			helpers.assert_eq(edge(s, KEY_1, UP, 20), "2:0")
			helpers.assert_eq(Rows.count(row, "release"), 0, "a stale native pointer is never called")
			helpers.assert_eq(s.hook.isRunning(), true)
		end)
	end)

end)

helpers.describe("keyboard hook: a digit the desktop refuses half-way", function()

	helpers.it("ends the capture and retires the output it can no longer trust", function()
		for _, refused in ipairs({ { SHIFT, DOWN, "42:1" }, { KEY_1, DOWN, "42:1 2:1" }, { SHIFT, UP, "42:1 2:1 42:0" } }) do
			local armed = false
			Rows.with_rows({ session = { fail_sync = function(_, code, value)
				return armed and code == refused[1] and value == refused[2]
			end } }, function(s, row)
				armed = true
				local message = "refused at " .. refused[3]
				helpers.assert_eq(edge(s, KEY_1, DOWN, 10), refused[3], message .. ": nothing is written after it")
				helpers.assert_eq(s.hook.isRunning(), false, message)
				helpers.assert_true(s.broker.has_debt(), message .. ": what the desktop holds is unknown")
				helpers.assert_eq(s.writer.output_view(s.output), nil, message .. ": so the virtual keyboard is destroyed")
				helpers.assert_eq(Rows.typed(row), "", message)
				helpers.assert_eq(Rows.count(row, "commit"), 0, message)
				helpers.assert_eq({ s.hook.set_remapper(nil), Rows.count(row, "close") }, { true, 1 }, message .. ": the rows owe it nothing more")
			end)
		end
	end)

end)

helpers.describe("keyboard hook: a held digit while the modifiers change", function()

	helpers.it("goes on repeating when Shift goes down on another keyboard", function()
		Rows.with_rows(nil, function(s, row)
			edge(s, KEY_1, DOWN, 10)
			helpers.assert_eq(edge(s, SHIFT, DOWN, 20, "b"), "42:1")
			Rows.typed(row)
			helpers.assert_eq(edge(s, KEY_1, REPEAT, 300), "42:0 2:2 42:1")
			helpers.assert_eq(Rows.typed(row), "&")
			helpers.assert_eq(edge(s, KEY_1, UP, 310), "2:0")
			helpers.assert_true(s.hook.isRunning())
		end)
	end)

	helpers.it("(number-row-held-chord) survives a shortcut modifier pressed on another keyboard", function()
		for _, modifier in ipairs({ CTRL, 56, 125, 100 }) do
			local heard = {}
			Rows.with_rows({ prepare = function(_, s)
				s.start_options.onKey = function(name) heard[#heard + 1] = name end
			end }, function(s, row)
				edge(s, KEY_1, DOWN, 10)
				edge(s, modifier, DOWN, 20, "b")
				Rows.typed(row)
				helpers.assert_eq(edge(s, KEY_1, REPEAT, 300), "", "a digit is no chord: its repeats stop")
				helpers.assert_eq({ #heard, Rows.typed(row) }, { 0, "" }, "and nobody hears of a key that was not sent")
				helpers.assert_true(s.hook.isRunning(), "a repeat under modifier " .. modifier .. " must not end the capture")
				helpers.assert_eq(edge(s, KEY_1, UP, 310), "2:0", "the key still goes up")
			end)
		end
	end)

	helpers.it("(number-row-held-chord) survives a layout that has no plan for the repeat", function()
		Rows.with_rows(nil, function(s, row)
			edge(s, KEY_1, DOWN, 10)
			row.answer.prepare = none
			helpers.assert_eq(edge(s, KEY_1, REPEAT, 300), "")
			helpers.assert_true(s.hook.isRunning())
			helpers.assert_eq(edge(s, KEY_1, UP, 310), "2:0")
		end)
	end)

	helpers.it("(number-row-tap-hold-shift) types a digit key under a Shift a tap-hold holds", function()
		Rows.with_rows({ session = { keys = { caps_lock = { tap_action = "enter", hold_modifier = "shift",
			time_activation_seconds = 0.3 } } } }, function(s)
			assert(s.hook.set_remapper(s.engine, function() end))
			helpers.assert_eq(edge(s, CAPS, DOWN, 10), "42:1", "CapsLock is Shift")
			helpers.assert_eq(edge(s, KEY_1, DOWN, 400), "2:1", "the layout's own shifted key: that Shift cannot be lifted")
			helpers.assert_true(s.hook.isRunning(), "the digit must not end the capture")
			edge(s, KEY_1, UP, 410)
			helpers.assert_eq(edge(s, CAPS, UP, 420), "42:0")
		end)
	end)

end)
