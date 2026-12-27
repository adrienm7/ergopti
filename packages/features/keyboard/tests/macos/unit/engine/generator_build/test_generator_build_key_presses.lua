--- tests/unit/keyboard/engine/generator_build/test_generator_build_key_presses.lua

--- ==============================================================================
--- MODULE: What Another Key Changes in a Key's Own Rule
--- DESCRIPTION:
--- The thumb Backspace deletes forward beside a right Option that taps the
--- one-shot Shift, and a modifier key whose partner is held gives up its tap: the
--- build is where each key's rule learns what the other keys are set to.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local SECOND = require("keyboard.engine.runtime.defaults").tap_dance_fields.taps[2]

--- How many presses of the thumb Backspace read the one-shot key.
--- @param thumb table The binding of left Command.
--- @param right_option any The binding of right Option.
--- @return integer count
local function one_shot_presses(thumb, right_option)
	local rule = World.rules_named({ keys = { World.key("left_command", "Thumb") },
		state = World.state({ tap_hold_config = { left_command = thumb, right_option = right_option } }) }, "Thumb")[1]
	local count = 0
	for line in rule:gmatch("[^\n]+") do
		if line:match("^(.-) %->") and line:match("^(.-) %->"):find("@right_option=1", 1, true) then count = count + 1 end
	end
	return count
end

helpers.describe("the thumb Backspace", function()
	for name, thumb in pairs({ ["with one tap"] = { tap = "backspace", hold = "layer" },
		["with two taps"] = { tap = "backspace", hold = "layer", [SECOND] = "tab" } }) do
		helpers.it("reads the one-shot Shift of right Option only when it is there, " .. name, function()
			helpers.assert_true(one_shot_presses(thumb, { tap = "sticky_shift" }) > 0)
			helpers.assert_eq(one_shot_presses(thumb, { tap = "escape" }), 0)
			helpers.assert_eq(one_shot_presses(thumb, nil), 0)
			helpers.assert_eq(one_shot_presses(thumb, "sticky_shift"), 0)
		end)
	end

	helpers.it("is stated whole", function()
		World.expect(World.rules_named({ keys = { World.key("left_command", "Thumb") }, state = World.state({
			tap_hold_config = { left_command = { tap = "backspace", hold = "layer" }, right_option = { tap = "sticky_shift" } },
		}) }, "Thumb"), {
			"Thumb: Backspace (tap) / Layer (hold)",
			"  left_command [any?] if layer_active=1 -> log(left_command) | up: log(U:left_command)",
			"  left_command [control! shift! any?] if not layer_active=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: option+delete_forward if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
			"  left_command [control! any?] if not layer_active=1 & @right_option=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: option+delete_forward if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
			"  left_command [shift! any?] if not layer_active=1 & @right_option=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: delete_forward if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
			"  left_command [any?] if not layer_active=1 & @right_option=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: delete_forward if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
			"  left_command [shift! any?] if not layer_active=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: delete_forward if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
			"  left_command [control! any?] if not layer_active=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: option+delete_or_backspace if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
			"  left_command [any?] if not layer_active=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: delete_or_backspace if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
		})
	end)
end)

helpers.describe("a modifier key with a partner", function()
	helpers.it("gives up its tap while the partner is held", function()
		World.expect(World.rules_named({ keys = { World.key("left_shift", "Shift key") }, state = World.state({
			tap_hold_config = { left_shift = { tap = "escape", hold = "shift" } },
			release_pairs = { { "left_ctrl", "left_shift" } },
		}) }, "Shift key"), {
			"Shift key: Escape (tap) / Shift (hold)",
			"  left_shift [any?] if @left_control=1 -> @left_shift_tap_min=0, @left_shift=1, log(left_shift), left_shift | up: @left_shift=0, log(U:left_shift)",
			"  left_shift [any?] -> @left_shift_tap_min=0, @left_shift=1, log(left_shift), left_shift | alone: escape if @left_shift_tap_min=1 | up: @left_shift=0, log(U:left_shift) | later: @left_shift_tap_min=1 | delay=50 | tap=200",
		})
	end)

	helpers.it("keeps it without one", function()
		local line = World.rules_named({ keys = { World.key("left_shift", "Shift key") }, state = World.state({
			tap_hold_config = { left_shift = { tap = "escape", hold = "shift" } } }) }, "Shift key")[1]
		helpers.assert_eq(select(2, line:gsub("\n", "")), 1)
	end)
end)
