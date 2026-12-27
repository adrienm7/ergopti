--- tests/unit/keyboard/test_waiting_first_key_alone.lua

--- ==============================================================================
--- MODULE: A First Key Whose Partner Never Came
--- DESCRIPTION:
--- The key kept waiting for its partner is typed on its own once the delay is
--- over or another key is struck, exactly as if it had never waited: its hold, its
--- tap, its place in the order. When its window, the settings or the keyboard
--- changed meanwhile, it is dropped and only the new key is typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.combination_engine_desk")

local assert_eq = helpers.assert_eq
local CAPS, TAB, RCTRL, A = Desk.CAPS, Desk.TAB, Desk.RCTRL, Desk.A
local LATE = Desk.THRESHOLD + 1

-- Right Ctrl on one-shot Shift holds Shift only past its own threshold, which
-- the clock decides: here before the pair's delay is over.
local SLOW_HOLD = { options = { chords = { right_ctrl_then_tab = "copy" } }, engine = {
	keys = { right_ctrl = { tap_action = "one_shot_shift", time_activation_seconds = 0.05 } },
	key_text = function() end, plan_text = function() end, one_shot_result = function() end,
} }

local function clock_cases()
	helpers.it("types it when the delay is over, and not before", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 1000)
			assert_eq(desk.pairs:tick(1000 + Desk.THRESHOLD), {})
			local due = desk.pairs:tick(1000 + LATE)
			assert_eq({ #due, Desk.spell(due[1].owned_rows), due[1].tap, due[1].binding }, { 1, "29:1", nil, nil })
			assert_eq(rawequal(due[1].frame.buffered, desk.tokens[1]), true)
			assert_eq({ due[1].frame.replay, due[1].frame.ack(true) }, { nil, true }, "there is no other key to type")
			assert_eq(desk.pairs:tick(1000 + LATE + 1), {})
			assert_eq(desk.key(CAPS, 0, 1000 + LATE + 2).text, "29:0 28:1 28:0", "a tap is counted from the press itself")
		end)
	end)

	helpers.it("types a key without a tap-hold as itself", function()
		Desk.with({ options = { chords = { tab_then_caps_lock = "copy" } } }, function(desk)
			desk.key(TAB, 1, 0)
			local due = desk.pairs:tick(LATE)
			assert_eq(due[1].owned_rows, { { code = TAB, value = 1, physical = true } })
			assert_eq(due[1].frame.ack(true), true)
			assert_eq(desk.key(TAB, 0, 150).text, "pass")
		end)
	end)

	helpers.it("counts the hold of the key from its press", function()
		Desk.with(SLOW_HOLD, function(desk)
			desk.key(RCTRL, 1, 0)
			assert_eq(Desk.spell(desk.pairs:tick(LATE)[1].owned_rows), "42:1")
		end)
		Desk.with(SLOW_HOLD, function(desk)
			desk.key(RCTRL, 1, 0)
			assert_eq(desk.key(A, 1, 20).text, "", "too soon for the hold")
		end)
	end)
end

local function clock_more_cases()
	helpers.it("types it at once after a click, and no tap then", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 1000)
			desk.pairs:activity()
			local due = desk.pairs:tick(1000)
			assert_eq(Desk.spell(due[1].owned_rows), "29:1")
			assert_eq(due[1].frame.ack(true), true)
			assert_eq(desk.key(CAPS, 0, 1050).text, "29:0")
		end)
		Desk.with({ options = { chords = { tab_then_caps_lock = "copy" } } }, function(desk)
			desk.key(TAB, 1, 1000)
			desk.pairs:activity()
			assert_eq(Desk.spell(desk.pairs:tick(1000)[1].owned_rows), "15:1", "a plain key has no tap to lose")
		end)
	end)

	helpers.it("uses the key's own setting on the keyboard that sets it apart", function()
		local apart = { keyboard_of = function(source) return source == "laptop" and "laptop" or nil end,
			keyboards = { laptop = { keys = { caps_lock = { evdev = CAPS, binding = "laptop_caps",
				config = { tap_action = "enter", hold_modifier = "alt", time_activation_seconds = 0.3 } } } } } }
		Desk.with({ engine = apart }, function(desk)
			desk.key(CAPS, 1, 0)
			desk.pairs:activity()
			local due = desk.pairs:tick(1)
			assert_eq(Desk.spell(due[1].owned_rows), "56:1")
			assert_eq(due[1].frame.ack(true), true)
			assert_eq(desk.key(CAPS, 0, 50).text, "56:0", "the click took its tap there too")
		end)
	end)

	helpers.it("lets the clock run the tap-hold engine when nothing waits", function()
		local over = { options = { chords = false }, engine = SLOW_HOLD.engine }
		Desk.with(over, function(desk)
			desk.key(RCTRL, 1, 0)
			assert_eq(desk.pairs:tick(20), {})
			assert_eq(Desk.spell(desk.pairs:tick(60)), "42:1")
		end)
		Desk.with(over, function(desk)
			desk.key(RCTRL, 1, 0)
			desk.runtime = false
			local due = desk.pairs:tick(60)
			assert_eq({ #due, Desk.spell(due[1].owned_rows), due[1].frame.owned, due[1].frame.replay }, { 1, "", true, false },
				"changed settings let go of everything")
			assert_eq(desk.pairs:tick(70), {}, "nothing more until that is acknowledged")
			assert_eq(due[1].frame.ack(true), true)
			assert_eq({ desk.pairs:tick(80), desk.key(A, 1, 90).text }, { {}, "pass" })
		end)
	end)
end

--- The rows the clock brings with the key, and the action.
local function late(brings, during)
	local answer = {}
	Desk.with({ altered = true }, function(desk)
		desk.key(CAPS, 1, 0)
		desk.due = function(due)
			if during then during(desk) end
			return brings or due
		end
		local due = desk.pairs:tick(LATE)
		answer = { rows = Desk.spell(due[1].owned_rows), tap = due[1].tap, binding = due[1].binding,
			buffered = due[1].frame.buffered ~= nil }
	end)
	return answer
end

local function order_cases()
	helpers.it("sends its own rows, then what the clock brings, and one action", function()
		assert_eq(late({ { code = 42, value = 1 }, { tap = "copy", binding = "tap_hold__win" }, { code = 42, value = 0 } }),
			{ rows = "29:1 42:1 42:0", tap = "copy", binding = "tap_hold__win", buffered = true })
	end)

	helpers.it("runs neither of two actions: it lets go of everything", function()
		assert_eq(late({ { tap = "copy", binding = "tap_hold__win" }, { tap = "paste", binding = "tap_hold__left_alt" } }),
			{ rows = "29:0", buffered = false })
	end)

	helpers.it("lets go of it when its window goes while it is typed", function()
		for name, change in pairs({
			window = function(desk) desk.window = "terminal" end,
			settings = function(desk) desk.settings = false end,
		}) do
			assert_eq(late(nil, change), { rows = "29:0", buffered = false }, name)
		end
	end)

	helpers.it("delivers it only while its window is in front", function()
		for name, change in pairs({
			none = function() end,
			window = function(desk) desk.window = "terminal" end,
			settings = function(desk) desk.settings = false end,
			configuration = function(desk) desk.runtime = false end,
			["the key is up"] = function(desk) desk.up[CAPS] = true end,
		}) do
			Desk.with({}, function(desk)
				desk.key(CAPS, 1, 0)
				local frame = desk.key(A, 1, 40).frame
				change(desk)
				assert_eq(frame.delivery_current(), name == "none" or name == "the key is up", name)
			end)
		end
	end)

	helpers.it("reports the tap-hold engine's own error, and is usable after", function()
		Desk.with({ altered = true }, function(desk)
			desk.key(CAPS, 1, 0)
			desk.during = function() error("the engine failed", 0) end
			local ok, message = pcall(desk.key, A, 1, 40)
			assert_eq({ ok, message }, { false, "the engine failed" })
			desk.during = nil
			assert_eq(desk.key(A, 1, 50).text, "pass")
		end)
	end)
end

--- What becomes of a waiting CapsLock when `change` comes before an event.
local function dropped(change, code, value, receipt)
	local answer
	Desk.with({}, function(desk)
		desk.key(CAPS, 1, 0)
		change(desk)
		answer = desk.key(code, value, 40, receipt)
		assert_eq({ #answer.frame.orphans, answer.frame.buffered }, { 1, nil })
		assert_eq(rawequal(answer.frame.orphans[1], desk.tokens[1]), true)
		assert_eq(answer.frame.ack(true), true)
	end)
	return { answer.text, answer.action, answer.frame.replay }
end

local function nothing() end

local function drop_cases()
	helpers.it("drops it and types only the new key when its window, its settings or its keyboard changed", function()
		for name, change in pairs({
			window = function(desk) desk.window = "terminal" end,
			settings = function(desk) desk.settings = false end,
			configuration = function(desk) desk.runtime = false end,
		}) do
			assert_eq(dropped(change, TAB, 1), { "", nil, true }, name)
			assert_eq(dropped(change, CAPS, 0), { "", nil, false }, name .. ": the dropped key's own release types nothing")
			assert_eq(dropped(change, CAPS, 1, Desk.receipt({ source = "usb" })), { "", nil, true }, name .. ": another keyboard's")
		end
		assert_eq(dropped(nothing, TAB, 1, Desk.receipt({ generation = 8 })), { "", nil, true }, "generation")
		assert_eq(dropped(nothing, TAB, 1, Desk.receipt({ physical = false })), { "", nil, true }, "a virtual key")
		assert_eq(dropped(nothing, CAPS, 0, Desk.receipt({ physical = false })), { "", nil, false })
	end)

	helpers.it("drops it for an event the hook knows nothing of", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			local rows, action, _, frame = desk.pairs:process(TAB, 1, 40, nil)
			assert_eq({ Desk.spell(rows), action, frame.replay }, { "", nil, true })
		end)
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			local _, _, _, frame = desk.pairs:process(CAPS, 0, 40, nil)
			assert_eq(frame.replay, true)
		end)
	end)

	helpers.it("drops it on the clock too", function()
		for name, change in pairs({
			window = function(desk) desk.window = "terminal" end,
			settings = function(desk) desk.settings = false end,
			configuration = function(desk) desk.runtime = false end,
		}) do
			for _, at_ms in ipairs({ 10, LATE }) do
				Desk.with({}, function(desk)
					desk.key(CAPS, 1, 0)
					change(desk)
					local due = desk.pairs:tick(at_ms)
					assert_eq({ #due, Desk.spell(due[1].owned_rows), #due[1].frame.orphans, due[1].frame.replay }, { 1, "", 1, false }, name)
				end)
			end
		end
	end)

	helpers.it("keeps it waiting on the clock once its key is up", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			desk.up[CAPS] = true
			assert_eq(desk.pairs:tick(10), {})
			assert_eq(Desk.spell(desk.pairs:tick(LATE)[1].owned_rows), "29:1")
		end)
	end)
end

helpers.describe("first key alone: the clock", clock_cases)
helpers.describe("first key alone: the clock and the engine", clock_more_cases)
helpers.describe("first key alone: what leaves", order_cases)
helpers.describe("first key alone: dropped", drop_cases)
