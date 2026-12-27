--- tests/unit/keyboard/engine/rule_modules/test_tap_dance_rules_press.lua

--- ==============================================================================
--- MODULE: One Press Of A Tap Dance, Whole
--- DESCRIPTION:
--- Each kind of press is compared whole with the manipulator it must become:
--- what it counts at its key-down, what ends the dance, what its release settles.
--- How those events play out is the corpus's, in generator/test_tap_dance_rules.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rules = require("keyboard.engine.runtime.tap_dance_rules")

local NAMES = Rules.names("ke_held_k")
local TERM = 200
local TAP, HOLD, UP, EARLIER = { key_code = "t" }, { key_code = "h" }, { key_code = "u" }, { key_code = "e" }

local function set(name, value) return { set_variable = { name = NAMES[name], value = value } } end
local function is(name, value) return { type = "variable_if", name = NAMES[name], value = value } end
local function computed(text) return { type = "expression_if", expression = text } end

--- An event with its conditions.
local function when(event, ...)
	local out = {}
	for key, value in pairs(event) do out[key] = value end
	out.conditions = { ... }
	return out
end

local NO_BRUSH = computed("system.now.milliseconds >= ke_held_k_dance_tap_from")
local IN_GAP = computed("system.now.milliseconds <= ke_held_k_dance_gap_end")
local OPEN_GAP = { set_variable = { name = "ke_held_k_dance_gap_end", expression = "system.now.milliseconds + 200" } }
local TAPPED = { type = "variable_unless", name = "ke_held_k_dance_pending", value = 0 }

--- The events that forget press `count`, while it is the one counted.
local function forget(count) return when(set("count", 0), is("count", count)), when(set("pending", 0), is("count", count)) end

--- One press rewritten from an ordinary manipulator.
local function pressed(press, fields)
	local manipulator = { type = "basic", from = { key_code = "k" }, to = { HOLD }, to_if_alone = { TAP }, to_after_key_up = { UP } }
	for field, value in pairs(fields or {}) do manipulator[field] = value end
	press.names, press.term_ms = NAMES, TERM
	helpers.assert_true(Rules.press(manipulator, press) == manipulator)
	return manipulator
end

--- The delayed action of a press, the same on the timer and on another key.
local function ending(...) return { to_if_invoked = { ... }, to_if_canceled = { ... } } end

local function first_cases()
	helpers.it("holds at key-down and taps at a lone release, the next press counted", function()
		local reset, settle = forget(1)
		helpers.assert_eq(pressed({ count = 1, waits = true, has_hold = true, first_tap_from_ms = 50 }), {
			type = "basic", from = { key_code = "k" },
			parameters = { ["basic.to_delayed_action_delay_milliseconds"] = 400 },
			to = { set("count", 1), set("pending", 0),
				{ set_variable = { name = "ke_held_k_dance_tap_from", expression = "system.now.milliseconds + 50" } }, HOLD },
			to_if_alone = { when(set("pending", 1), is("count", 1), NO_BRUSH), when(TAP, is("count", 0), NO_BRUSH) },
			to_delayed_action = ending(when(TAP, is("count", 1), is("pending", 1)), reset, settle),
			to_after_key_up = { UP, when(OPEN_GAP, is("count", 1), TAPPED), when(set("count", 0), is("count", 1), is("pending", 0)) } })
	end)

	helpers.it("runs an early tap at its release and still counts it", function()
		local press = pressed({ count = 1, waits = true, has_hold = true, early = true, first_tap_from_ms = 50 })
		helpers.assert_eq(press.to_if_alone, { when(TAP, is("count", 1), NO_BRUSH), when(set("pending", 2), is("count", 1), NO_BRUSH),
			when(TAP, is("count", 0), NO_BRUSH) })
		helpers.assert_eq(press.to_after_key_up, { UP, when(TAP, is("count", 1), is("pending", 1)),
			when(set("pending", 2), is("count", 1), is("pending", 1)), when(OPEN_GAP, is("count", 1), TAPPED),
			when(set("count", 0), is("count", 1), is("pending", 0)) })
	end)

	helpers.it("waits with its tap pending when it has no hold", function()
		local reset, settle = forget(1)
		local press = pressed({ count = 1, waits = true, has_hold = false }, { to = {} })
		helpers.assert_eq({ press.to, press.to_if_alone }, { { set("count", 1), set("pending", 1) }, nil })
		helpers.assert_eq(press.to_delayed_action, ending(when(TAP, is("count", 1), is("pending", 1)), reset, settle))
		helpers.assert_eq(press.parameters, { ["basic.to_delayed_action_delay_milliseconds"] = 400 })
	end)

	helpers.it("takes a typing key's hold at the term", function()
		local press = pressed({ count = 1, waits = true, has_hold = true, holds_at_term = true },
			{ to = {}, to_if_held_down = { HOLD }, parameters = { other = 1 } })
		helpers.assert_eq(press.to, { set("count", 1), set("pending", 1) })
		helpers.assert_eq(press.to_if_held_down, { set("count", 0), set("pending", 0), HOLD })
		helpers.assert_nil(press.to_if_alone)
		helpers.assert_eq(press.parameters, { other = 1, ["basic.to_if_held_down_threshold_milliseconds"] = 200,
			["basic.to_delayed_action_delay_milliseconds"] = 400 })
	end)

	helpers.it("runs a deletion key's tap when pressed, and counts from its release", function()
		local press = pressed({ count = 1, waits = true, has_hold = false, at_once = true }, { to = { TAP }, to_if_alone = false })
		helpers.assert_eq(press.to, { set("count", 1), set("pending", 0), TAP })
		helpers.assert_eq(press.to_after_key_up, { UP, when(OPEN_GAP, is("count", 1)), set("pending", 0) })
	end)
end

local function later_cases()
	helpers.it("counts only while the gap of the press before is open", function()
		local own = { type = "own" }
		local press = pressed({ count = 2, waits = true, has_hold = true }, { conditions = { own } })
		helpers.assert_eq(press.conditions, { own, is("count", 1), IN_GAP })
		helpers.assert_eq(press.to, { set("count", 2), set("pending", 0), HOLD }, "only the first press can be a brush")
		helpers.assert_eq(press.to_if_alone, { when(set("pending", 1), is("count", 2)), when(TAP, is("count", 0)) })
		helpers.assert_eq(pressed({ count = 3, waits = true, has_hold = true }).conditions, { is("count", 2), IN_GAP })
		helpers.assert_nil(pressed({ count = 1, waits = true, has_hold = true, first_tap_from_ms = 5 }).conditions)
	end)

	helpers.it("ends the dance at the key-down of a last press with no hold", function()
		helpers.assert_eq(pressed({ count = 2, waits = false, has_hold = false }, { to = { TAP }, to_if_alone = false }), {
			type = "basic", from = { key_code = "k" }, parameters = {}, conditions = { is("count", 1), IN_GAP },
			to = { set("count", 0), set("pending", 0), TAP }, to_if_alone = false, to_after_key_up = { UP } })
	end)

	helpers.it("taps at the release of a last press unless its hold was taken", function()
		local reset, settle = forget(2)
		local press = pressed({ count = 2, waits = false, has_hold = true })
		helpers.assert_eq(press.to_if_alone, { TAP, set("count", 0), set("pending", 0) })
		helpers.assert_eq(press.to_after_key_up, { UP, when(TAP, is("count", 2), is("pending", 1)), reset, settle })
		helpers.assert_eq(press.parameters, { ["basic.to_delayed_action_delay_milliseconds"] = 200 }, "past the term it is its hold")
		press = pressed({ count = 2, waits = false, has_hold = true, holds_at_term = true }, { to_if_held_down = { HOLD } })
		helpers.assert_eq(press.parameters["basic.to_delayed_action_delay_milliseconds"], 400, "later than the hold's own timer")
	end)

	helpers.it("types the taps before a hold that is the key's ordinary one", function()
		local reset, settle = forget(2)
		local press = pressed({ count = 2, waits = true, has_hold = true, earlier_tap = { EARLIER } })
		local lost = when(EARLIER, is("count", 2), is("pending", 0))
		helpers.assert_eq(press.to_delayed_action, ending(lost, when(TAP, is("count", 2), is("pending", 1)), reset, settle))
		helpers.assert_eq({ press.to_after_key_up[2], #press.to_after_key_up }, { lost, 4 })
		press = pressed({ count = 2, waits = false, has_hold = true, holds_at_term = true, earlier_tap = { EARLIER } }, { to_if_held_down = { HOLD } })
		helpers.assert_eq(press.to_if_held_down, { when(EARLIER, is("count", 2)), set("count", 0), set("pending", 0), HOLD })
		helpers.assert_eq({ press.to_after_key_up[2], #press.to_after_key_up }, { lost, 5 })
	end)

	helpers.it("ends a deletion key's dance on the release of its last press", function()
		local press = pressed({ count = 2, waits = false, has_hold = true, at_once = true }, { to_if_alone = false })
		helpers.assert_eq(press.to, { set("count", 2), set("pending", 0), HOLD })
		helpers.assert_eq(press.to_after_key_up, { UP, when(OPEN_GAP, is("count", 2)), set("pending", 0), when(set("count", 0), is("count", 2)) })
		press = pressed({ count = 2, waits = false, has_hold = true, at_once = true, holds_at_term = true }, { to_if_held_down = { HOLD } })
		helpers.assert_eq({ press.to[2], press.to_after_key_up[2] }, { set("pending", 1), when(TAP, is("count", 2), is("pending", 1)) })
	end)
end

local function part_cases()
	helpers.it("keeps the conditions an event already has, and never shares a table", function()
		local own = { type = "own" }
		local tap = { key_code = "t", conditions = { own } }
		local press = pressed({ count = 2, waits = false, has_hold = true }, { to_if_alone = { tap }, to_after_key_up = false })
		helpers.assert_eq(press.to_after_key_up[1], { key_code = "t", conditions = { own, is("count", 2), is("pending", 1) } })
		helpers.assert_eq(tap, { key_code = "t", conditions = { own } })
		local seen = {}
		local function walk(value)
			for _, nested in pairs(value) do
				if type(nested) == "table" and nested ~= tap and nested ~= own then
					helpers.assert_nil(seen[nested], helpers.inspect(nested))
					seen[nested] = true
					walk(nested)
				end
			end
		end
		walk({ press.to_delayed_action, press.to_after_key_up })
	end)

	helpers.it("needs its term in whole milliseconds", function()
		for _, term in ipairs({ 0, -1, 0.5, "200", false }) do
			local ok, err = pcall(Rules.press, { to = {} }, { names = NAMES, count = 1, term_ms = term })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "a tap dance needs its term in whole ms")
		end
		helpers.assert_eq(Rules.press({ to = {} }, { names = NAMES, count = 1, term_ms = 1 }).to, { set("count", 0), set("pending", 0) })
	end)

	helpers.it("takes the count out of a press that counts for no dance", function()
		helpers.assert_eq(Rules.uncounted({ set("count", 2), HOLD, set("pending", 1), set("tap_from", 3), set("gap_end", 4) }, NAMES),
			{ set("count", 0), set("pending", 0), HOLD, set("gap_end", 4) })
		for _, name in ipairs({ "count", "pending", "tap_from" }) do
			helpers.assert_eq(Rules.uncounted({ set(name, 2) }, NAMES), { set("count", 0), set("pending", 0) })
		end
		helpers.assert_eq({ Rules.uncounted({ HOLD }, NAMES), Rules.uncounted(nil, NAMES) }, { { HOLD }, {} })
	end)

	helpers.it("knows a later press by the count it needs, bare or under its lease", function()
		local function later(...) return Rules.is_later_press({ conditions = { ... } }) end
		local leased = "ergopti_ke_held_k_dance_" .. ("0a"):rep(16)
		helpers.assert_eq({ later(is("count", 1)), later({ type = "variable_if", name = leased }), later({ type = "own" }, is("count", 1)) },
			{ true, true, true })
		helpers.assert_eq({ later(is("pending", 1)), later({ type = "variable_unless", name = NAMES.count }), later({ type = "variable_if", name = 3 }),
			later({ type = "variable_if", name = "ke_held_k" }), later(), Rules.is_later_press({}) }, { false, false, false, false, false, false })
	end)

	helpers.it("sets the tap timeout beside the other parameters", function()
		local with, without = { parameters = { x = 1 } }, {}
		Rules.set_tap_timeout(with, 300)
		Rules.set_tap_timeout(without, 300)
		helpers.assert_eq({ with, without }, { { parameters = { x = 1, ["basic.to_if_alone_timeout_milliseconds"] = 300 } },
			{ parameters = { ["basic.to_if_alone_timeout_milliseconds"] = 300 } } })
		helpers.assert_eq(Rules.wait_ms(150), 300)
	end)
end

helpers.describe("Tap dance press: the first (tap-dance-rules-press)", first_cases)
helpers.describe("Tap dance press: the later ones (tap-dance-rules-press)", later_cases)
helpers.describe("Tap dance press: its parts (tap-dance-rules-press)", part_cases)
