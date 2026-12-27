--- tests/unit/keyboard/engine/rule_modules/test_release_partner_signals.lua

--- ==============================================================================
--- MODULE: Presses Under A Partner, And Signals Taken Out
--- DESCRIPTION:
--- Two last steps on a finished rule: release_partner.lua adds the press a key
--- takes while its partner is held, which only holds; driver_signals.lua removes
--- the keys that only tell the driver something, from the outputs alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Partner = require("keyboard.engine.runtime.release_partner")
local Signals = require("keyboard.engine.runtime.driver_signals")

local function held(code) return "ke_held_" .. code end

helpers.describe("Release partner: who partners whom (release-partner-signals)", function()
	helpers.it("lists the partners of each key by its Karabiner name", function()
		helpers.assert_eq({ Partner.partners(nil), Partner.partners({}) }, { {}, {} })
		helpers.assert_eq(Partner.partners({ { "left_ctrl", "left_shift" }, { "left_shift", "right_shift" } }), {
			left_control = { "left_shift" }, left_shift = { "left_control", "right_shift" }, right_shift = { "left_shift" } })
	end)

	helpers.it("stops on a key it has no code for", function()
		local ok, err = pcall(Partner.partners, { { "left_shift", "nose" } })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "release partner: no key code for nose")
	end)
end)

helpers.describe("Release partner: the press added (release-partner-signals)", function()
	local KEY = { from = { key_code = "left_shift", modifiers = { optional = { "any" } } } }

	--- The press of a danced left Shift, the last of its rule.
	local function press(fields)
		local out = { type = "basic", from = { key_code = "left_shift" }, parameters = { x = 1 },
			to = { { set_variable = { name = "ke_held_left_shift_dance", value = 1 } }, { set_variable = { name = "ke_held_left_shift", value = 1 } },
				{ key_code = "left_shift" } },
			to_after_key_up = { { set_variable = { name = "ke_held_left_shift", value = 0 } } } }
		for field, value in pairs(fields) do out[field] = value end
		return out
	end

	--- What the key presses while this partner is held.
	local function under(partner, conditions)
		conditions = conditions or {}
		conditions[#conditions + 1] = { type = "variable_if", name = held(partner), value = 1 }
		return { type = "basic", from = KEY.from, conditions = conditions,
			to = { { set_variable = { name = "ke_held_left_shift_dance", value = 0 } },
				{ set_variable = { name = "ke_held_left_shift_dance_pending", value = 0 } },
				{ set_variable = { name = "ke_held_left_shift", value = 1 } }, { key_code = "left_shift" } },
			to_after_key_up = { { set_variable = { name = "ke_held_left_shift", value = 0 } } } }
	end

	for name, fields in pairs({ ["a tap at the release"] = { to_if_alone = { { key_code = "a" } }, to_if_held_down = {} },
		["a tap on the timer"] = { to_delayed_action = { to_if_invoked = {} } } }) do
		helpers.it("only holds, first in the rule and one for each partner, with " .. name, function()
			local before, last = press({ first = true }), press(fields)
			last.conditions = { { type = "own" } }
			local rule = { manipulators = { before, last } }
			Partner.apply(rule, KEY, { left_shift = { "left_control", "right_shift" } }, held)
			helpers.assert_eq(rule.manipulators, { under("right_shift", { { type = "own" } }), under("left_control", { { type = "own" } }), before, last })
			helpers.assert_eq(last.conditions, { { type = "own" } }, "the key's own press stays as it was")
			helpers.assert_true(rule.manipulators[1].from ~= KEY.from)
		end)
	end

	helpers.it("needs no condition of its own on the key's press", function()
		local rule = { manipulators = { press({ to_if_alone = {} }) } }
		Partner.apply(rule, KEY, { left_shift = { "left_control" } }, held)
		helpers.assert_eq(rule.manipulators[1], under("left_control"))
	end)

	helpers.it("adds nothing to a key that only holds, or that has no partner", function()
		local rule = { manipulators = { press({}) } }
		Partner.apply(rule, KEY, { left_shift = { "left_control" } }, held)
		helpers.assert_eq(rule, { manipulators = { press({}) } })
		rule = { manipulators = { press({ to_if_alone = {} }) } }
		Partner.apply(rule, KEY, { right_shift = { "left_control" } }, held)
		helpers.assert_eq(#rule.manipulators, 1)
	end)
end)

helpers.describe("Driver signals taken out of a rule (release-partner-signals)", function()
	local function is_signal(event) return event.key_code == "f18" end
	local SIGNAL, KEY = { key_code = "f18" }, { key_code = "a" }

	--- What is left of one manipulator.
	local function stripped(manipulator)
		local rule = { description = "x", manipulators = { manipulator } }
		Signals.strip({ rule }, is_signal)
		return rule.manipulators[1]
	end

	helpers.it("removes each signal of each output, at any depth, and keeps the order", function()
		helpers.assert_eq(stripped({ from = { simultaneous = { SIGNAL, KEY } }, to = { SIGNAL, KEY, SIGNAL, { set_variable = {} } },
			to_delayed_action = { to_if_invoked = { KEY, SIGNAL }, to_if_canceled = { SIGNAL } }, to_if_alone = { SIGNAL, SIGNAL },
			to_after_key_up = { { key_code = "b", modifiers = { "left_shift" } } } }),
			{ from = { simultaneous = { SIGNAL, KEY } }, to = { KEY, { set_variable = {} } },
				to_delayed_action = { to_if_invoked = { KEY } }, to_after_key_up = { { key_code = "b", modifiers = { "left_shift" } } } })
	end)

	helpers.it("looks inside what a cleaned list still holds", function()
		helpers.assert_eq(stripped({ to = { SIGNAL, { key_code = "b", to = { SIGNAL, KEY } } } }), { to = { { key_code = "b", to = { KEY } } } })
	end)

	helpers.it("edits copies, in every rule", function()
		local source = { to = { SIGNAL, KEY } }
		local rules = { { manipulators = { source } }, { description = "none" }, { manipulators = { source } } }
		Signals.strip(rules, is_signal)
		helpers.assert_eq(rules, { { manipulators = { { to = { KEY } } } }, { description = "none", manipulators = {} }, { manipulators = { { to = { KEY } } } } })
		helpers.assert_eq(source, { to = { SIGNAL, KEY } })
	end)
end)
