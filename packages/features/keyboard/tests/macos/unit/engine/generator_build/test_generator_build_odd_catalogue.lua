--- tests/unit/keyboard/engine/generator_build/test_generator_build_odd_catalogue.lua

--- ==============================================================================
--- MODULE: An Odd Action Catalogue
--- DESCRIPTION:
--- An unbound slot takes the action « none ». A catalogue where it sends
--- something changes no rule about lone modifier taps, and one where it cannot be
--- read is refused with its reason, wherever it is first needed. An entry that is
--- no event does not stop the rest of a hold from being built.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

--- The made-up actions, « none » sending the given events.
--- @param events any Karabiner to-events, or whatever a damaged catalogue holds.
--- @return table actions
local function with_none(events)
	local actions = World.actions()
	for _, action in ipairs(actions) do
		if action.id == "none" then action.karabiner_to = events end
	end
	return actions
end

helpers.describe("the empty action of a catalogue", function()
	helpers.it("gets no lone modifier window, even when it sends a key", function()
		for _, tap in ipairs({ "none", "escape" }) do
			local lines = World.rules_named({ actions = with_none({ { key_code = "vk_none" } }),
				keys = { World.key("left_control", "Control") },
				state = World.state({ lone_modifier_tap_max_ms = 1000,
					tap_hold_config = { left_control = { tap = tap, hold = "cmd" } } }) }, "Control")
			helpers.assert_contains(lines[1], tap == "none" and "| tap=200" or "| tap=1000")
		end
	end)

	helpers.it("is refused by name when only the pairs without Tap-Holds need it", function()
		World.with(function(world)
			local options = { actions = with_none(5), keys = { World.key("tab", "Tab key") },
				state = World.state({ tap_hold_config = { tab = { tap = "escape", hold = "shift" } } }) }
			helpers.assert_not_nil(world.build(options).rules, "nothing needs it while every slot is bound")
			options.state.tap_holds_enabled = false
			local built = world.build(options)
			helpers.assert_nil(built.config)
			helpers.assert_true(built.err:find("key combinations without Tap-Holds: ", 1, true) == 1, built.err)
			local last = world.logs[#world.logs]
			helpers.assert_contains(last, "Cannot build Karabiner config: " .. built.err)
			helpers.assert_true(last:find("error ", 1, true) == 1, last)
		end)
	end)
end)

helpers.describe("a hold with an entry that is no event", function()
	helpers.it("still holds its modifier on a keyboard set apart", function()
		World.with(function(world)
			local actions = World.actions()
			actions[#actions + 1] = { id = "odd", label = "Odd", karabiner_to = { 5, { key_code = "left_command" } } }
			local apart = { ["1_2"] = { keys = { tab = { tap = "escape", hold = "odd" } }, definitions = {}, chords = {} } }
			local built = world.build({ actions = actions, keys = { World.key("tab", "Tab key") },
				state = World.state({ keyboards_apart = apart }) })
			helpers.assert_nil(built.err)
			local found = 0
			for _, rule in ipairs(built.rules) do
				if rule.description:find("Escape (tap) / Odd (hold) [1_2]", 1, true) then
					local to = rule.manipulators[1].to
					helpers.assert_eq(to[#to], { key_code = "left_command" })
					found = found + 1
				end
			end
			helpers.assert_eq(found, 1)
		end)
	end)
end)
