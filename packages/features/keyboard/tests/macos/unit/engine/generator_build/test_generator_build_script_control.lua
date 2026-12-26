--- tests/unit/keyboard/engine/generator_build/test_generator_build_script_control.lua

--- ==============================================================================
--- MODULE: The Script Chords, Running and Paused
--- DESCRIPTION:
--- Right Option then Return, Backspace, Delete or Escape reach the driver as a
--- tagged function key: the rules of a running driver, those of a paused one,
--- and the ones the older releases deployed, which prove an old configuration.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local RETURN_RUNNING = { normal = { script_altgr_enter = true }, paused = {} }
local RETURN_PAUSED  = { normal = {}, paused = { script_altgr_enter = true } }

--- The lines of the older releases' graph whose description starts with a name.
--- @param name string
--- @return table lines
local function legacy_named(name)
	local named = {}
	World.with(function(world)
		for _, line in ipairs(World.lines(world.build({}).legacy, true)) do
			if line:sub(1, #name) == name then named[#named + 1] = line end
		end
	end)
	return named
end

helpers.describe("the script chords", function()
	helpers.it("run while right Option is held first, and only the next key counts", function()
		local lines = World.built({ keys = { World.key("right_command", "Right Option") },
			state = World.state({ script_chords = RETURN_RUNNING }) })
		World.expect({ lines[1], lines[2], (lines[3]:gsub("\n.*", "")) }, {
			"Script control: physical rcmd + return_or_enter → f13",
			"  return_or_enter [any?] if @right_command=1 & @right_command_sequence=1 -> @right_command_sequence=0, left_control+left_shift+f13",
			"Right Option: passthrough (variable tracked)",
			"  right_command [any?] -> @right_command=1, @right_command_sequence=1, right_command | up: @right_command=0, @right_command_sequence=0",
			"Script control: another key after physical rcmd ends the chord sequence",
		})
		helpers.assert_eq(#lines, 3)
	end)

	helpers.it("leave every key to the system when none runs", function()
		World.expect(World.built({ keys = { World.key("right_command", "Right Option") } }), {
			"Right Option: passthrough (variable tracked)",
			"  right_command [any?] -> @right_command=1, right_command | up: @right_command=0",
		})
	end)

	helpers.it("stand after the pairs and before the remaps", function()
		World.with(function(world)
			local built = world.build({ keys = { World.key("right_command", "Key") },
				pairs = { World.pair("Pair", "right_command", "tab") },
				state = World.state({ script_chords = RETURN_RUNNING, mod_combos_config = { Pair = { tap = "escape" } } }) })
			local names = {}
			for _, line in ipairs(World.lines(built.rules)) do names[#names + 1] = (line:gsub("\n.*", "")) end
			World.expect(names, {
				"Pair (right_command→tab): Escape (tap) / Nothing (hold) [var-based]",
				"CapsWord",
				"Script control: physical rcmd + return_or_enter → f13",
				"Remaps",
				"Key: passthrough (variable tracked)",
				"Script control: another key after physical rcmd ends the chord sequence",
			})
		end)
	end)
end)

helpers.describe("the script chords while paused", function()
	helpers.it("answer the real Option key while paused", function()
		World.expect(World.built({ state = World.state({ script_chords = RETURN_PAUSED }) }), {
			"paused / Paused script control: option + return_or_enter → f13",
			"  return_or_enter [option! any?] -> left_control+left_shift+f13",
		})
		World.with(function(world)
			World.expect(World.lines(world.Generator.build_paused_script_control_rules(World.TOKEN, RETURN_PAUSED)), {
				"paused / Paused script control: option + return_or_enter → f13",
				"  return_or_enter [option! any?] -> left_control+left_shift+f13",
			})
		end)
	end)

	helpers.it("add their paused rules behind all the others", function()
		World.with(function(world)
			local plan = { normal = {}, paused = { script_altgr_enter = true, script_altgr_escape = true } }
			local names = {}
			for _, line in ipairs(World.lines(world.build({ state = World.state({ script_chords = plan }) }).rules)) do
				names[#names + 1] = line:gsub("\n.*", "")
			end
			World.expect(names, {
				"CapsWord",
				"Remaps",
				"paused / Paused script control: option + return_or_enter → f13",
				"paused / Paused script control: option + escape → f15",
			})
		end)
	end)

	helpers.it("are refused while paused with a reason, not dropped", function()
		World.with(function(world)
			local rules, err = world.Generator.build_paused_script_control_rules("no", RETURN_PAUSED)
			helpers.assert_nil(rules)
			helpers.assert_eq(err, "lease token must be exactly 32 lowercase hexadecimal characters, got no")
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq(world.logs[1], "error karabiner: Cannot build paused script-control rules: " .. err .. ".")
			rules, err = world.Generator.build_paused_script_control_rules(World.TOKEN, { normal = {} })
			helpers.assert_nil(rules)
			helpers.assert_eq(err:sub(1, 15), "script chords: ")
			helpers.assert_contains(err, "need a plan with normal and paused slots")
			helpers.assert_eq(world.logs[2], "error karabiner: Cannot build paused script-control rules: " .. err .. ".")
			helpers.assert_eq(#world.logs, 2)
		end)
	end)

	helpers.it("are proven in an older configuration by the rules it had", function()
		World.expect(legacy_named("Script control"), {
			"Script control: physical rcmd + delete_or_backspace → f14",
			"  delete_or_backspace [any?] if BARE @right_command=1 -> left_control+left_shift+f14",
			"Script control: physical rcmd + return_or_enter → f13",
			"  return_or_enter [any?] if BARE @right_command=1 -> left_control+left_shift+f13",
			"Script control: physical rcmd + escape → f15",
			"  escape [any?] if BARE @right_command=1 -> left_control+left_shift+f15",
		})
		World.expect(legacy_named("Paused script control"), {
			"Paused script control: option + delete_or_backspace → f14",
			"  delete_or_backspace [option! any?] -> left_control+left_shift+f14",
			"Paused script control: option + return_or_enter → f13",
			"  return_or_enter [option! any?] -> left_control+left_shift+f13",
			"Paused script control: option + escape → f15",
			"  escape [option! any?] -> left_control+left_shift+f15",
		})
	end)
end)
