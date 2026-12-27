--- tests/unit/keyboard/engine/rule_modules/test_driver_signals_strip.lua

--- ==============================================================================
--- MODULE: The Signals Nobody Hears
--- DESCRIPTION:
--- What is taken out of the rules while no event tap deletes the driver's signal
--- keys: every output that is one, and nothing the user presses or sends.
--- ==============================================================================

local helpers = require("tests.helpers")
local DriverSignals = require("keyboard.engine.runtime.driver_signals")

--- Strips F19 from one manipulator and answers what is left of it.
local function stripped(manipulator)
	local rules = { { description = "rule", manipulators = { manipulator } } }
	DriverSignals.strip(rules, function(event) return event.key_code == "f19" end)
	return rules[1].manipulators[1]
end

local SIGNAL, KEY, OTHER = { key_code = "f19" }, { key_code = "a" }, { key_code = "b" }

helpers.describe("Driver signals", function()
	helpers.it("takes the signals out of every output, in depth, and keeps the rest in order", function()
		helpers.assert_eq(stripped({
			type = "basic", from = { key_code = "f19" },
			to = { KEY, SIGNAL, OTHER, SIGNAL },
			to_if_alone = { KEY },
			to_delayed_action = { to_if_invoked = { SIGNAL, KEY }, to_if_canceled = { KEY, OTHER } },
		}), {
			type = "basic", from = { key_code = "f19" },
			to = { KEY, OTHER },
			to_if_alone = { KEY },
			to_delayed_action = { to_if_invoked = { KEY }, to_if_canceled = { KEY, OTHER } },
		})
	end)

	helpers.it("leaves no empty output behind, which would be written as an object", function()
		helpers.assert_eq(stripped({ from = KEY, to = { SIGNAL }, to_after_key_up = { SIGNAL, SIGNAL } }), { from = KEY })
	end)

	helpers.it("takes them out of what a chord sends once released, not out of its keys", function()
		helpers.assert_eq(stripped({
			from = { simultaneous = { SIGNAL, KEY },
				simultaneous_options = { key_down_order = "strict", to_after_key_up = { SIGNAL, KEY } } },
			to = { OTHER },
		}), {
			from = { simultaneous = { SIGNAL, KEY },
				simultaneous_options = { key_down_order = "strict", to_after_key_up = { KEY } } },
			to = { OTHER },
		})
	end)

	helpers.it("keeps plain values among modifiers, and accepts a rule without manipulators", function()
		local event = { key_code = "a", modifiers = { "left_shift", "f19" } }
		helpers.assert_eq(stripped({ from = KEY, to = { event } }), { from = KEY, to = { event } })
		local rules = { { description = "bare" } }
		DriverSignals.strip(rules, function() return true end)
		helpers.assert_eq(rules, { { description = "bare", manipulators = {} } })
	end)

	helpers.it("changes a copy, never the tables the rules were built from", function()
		local shared = { SIGNAL, KEY }
		helpers.assert_eq(stripped({ from = KEY, to = shared }).to, { KEY })
		helpers.assert_eq(shared, { SIGNAL, KEY })
	end)
end)
