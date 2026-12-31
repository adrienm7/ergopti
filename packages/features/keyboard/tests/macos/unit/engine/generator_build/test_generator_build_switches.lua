--- tests/unit/keyboard/engine/generator_build/test_generator_build_switches.lua

--- ==============================================================================
--- MODULE: What the Tap-Holds, Pairs and Chords Switches Deploy
--- DESCRIPTION:
--- The switches are independent: the pairs keep working with the Tap-Holds off,
--- rebuilt for keys that are native again, and each position says in the log
--- how many rules it left out.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local KEYS = { World.key("left_command", "Command"), World.key("tab", "Tab key"),
	World.key("spacebar", "Space"), World.key("right_command", "Right Option") }

local PAIRS = { World.pair("One", "left_command", "tab"), World.pair("Two", "tab", "spacebar"),
	World.pair("Three", "spacebar", "right_command"), World.pair("Four", "right_command", "tab") }

-- One chord only; one tap, chord and hold; one with nothing; one on the key that stays.
local SLOTS = {
	One  = { combo = "escape" },
	Two  = { tap = "escape", hold = "open", combo = "escape" },
	Four = { tap = "escape" },
}

--- The settings of the pairs above, every key holding something.
--- @param switches table State fields.
--- @return table options
local function options(switches)
	local state = World.state({ mod_combos_config = SLOTS, tap_hold_config = {
		left_command = { tap = "escape", hold = "layer" }, tab = { tap = "none", hold = "shift" },
		spacebar = { hold = "cmd" }, right_command = { tap = "tab", hold = "altgr" },
	} })
	for field, value in pairs(switches) do state[field] = value end
	return { keys = KEYS, pairs = PAIRS, state = state }
end

--- The log lines that say what a switch left out.
--- @param switches table
--- @return table lines
local function left_out(switches)
	local found = {}
	World.with(function(world)
		world.build(options(switches))
		for _, line in ipairs(world.logs) do
			if line:find("Switched off", 1, true) then found[#found + 1] = line end
		end
	end)
	return found
end

helpers.describe("the Tap-Holds and key-combinations switches", function()
	helpers.it("deploy the pairs and the keys while both are on", function()
		World.expect(World.built(options({})), {
			"One: Escape [chord]",
			"  left_command+tab [any?] strict after: @left_command=0, layer_active=0 -> @left_command=1, layer_active=1, escape | together=100",
			"Two (tab→spacebar): Escape (tap) / Open (hold) [var-based]",
			"  spacebar [left_shift! any?] if @tab=1 -> @spacebar_tap_min=0, run(open) | alone: escape if @tab=1 & @spacebar_tap_min=1 | up: run(close) | later: @spacebar_tap_min=1 | delay=50 | tap=200",
			"  spacebar [any?] if @tab=1 -> @spacebar_tap_min=0, run(open) | alone: escape if @tab=1 & @spacebar_tap_min=1 | up: run(close) | later: @spacebar_tap_min=1 | delay=50 | tap=200",
			"Four (right_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [right_option! any?] if @right_command=1 -> escape",
			"  tab [any?] if @right_command=1 -> escape",
			"Command: Escape (tap) / Layer (hold)",
			"  left_command [any?] if not layer_active=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: escape if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
			"Tab key: Nothing (tap) / Shift (hold)",
			"  tab [any?] -> @tab=1, log(tab), @tab_rollover_hold=0 | alone: tab | up: @tab=0, log(U:tab), @tab_rollover_hold=0 | interrupted: tab if @tab=1 | held: @tab_rollover_hold=1, left_shift | delay=200 | tap=200 | hold=200",
			"Space: Nothing (tap) / Cmd (hold)",
			"  spacebar [any?] -> @spacebar=1, log(spacebar), @spacebar_rollover_hold=0 | alone: spacebar | up: @spacebar=0, log(U:spacebar), @spacebar_rollover_hold=0 | interrupted: spacebar if @spacebar=1 | held: @spacebar_rollover_hold=1, left_command | delay=200 | tap=200 | hold=200",
			"Right Option: Tab (tap) / AltGr (hold)",
			"  right_command [any?] -> @right_command_tap_min=0, @right_command=1, log(right_command), right_option | alone: tab if @right_command_tap_min=1 | up: @right_command=0, log(U:right_command) | later: @right_command_tap_min=1 | delay=50 | tap=200",
		})
		World.expect(World.built(options({ tap_holds_enabled = true, key_combinations_enabled = true })),
			World.built(options({})))
		World.expect(left_out({}), {})
	end)

	helpers.it("rebuild the pairs for native keys with the Tap-Holds off", function()
		World.expect(World.built(options({ tap_holds_enabled = false })), {
			"One: Escape [chord]",
			"  left_command+tab [any?] strict/all after: @left_command=0 -> @left_command=1, escape, left_command | together=100",
			"Two: Escape [chord]",
			"  tab+spacebar [any?] strict after: @tab=0 -> @tab=1, escape | together=100",
			"Two (tab→spacebar): Escape (tap) / Open (hold) [var-based]",
			"  spacebar [any?] if @tab=1 -> @spacebar_tap_min=0, run(open) | alone: escape if @tab=1 & @spacebar_tap_min=1 | up: run(close) | later: @spacebar_tap_min=1 | delay=50 | tap=200",
			"Four (right_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [right_option! any?] if @right_command=1 -> escape",
			"  tab [any?] if @right_command=1 -> escape",
			"Tab key: passthrough (variable tracked)",
			"  tab [any?] -> @tab=1, tab | up: @tab=0",
			"Right Option: Tab (tap) / AltGr (hold)",
			"  right_command [any?] -> @right_command_tap_min=0, @right_command=1, log(right_command), right_option | alone: tab if @right_command_tap_min=1 | up: @right_command=0, log(U:right_command) | later: @right_command_tap_min=1 | delay=50 | tap=200",
		})
		World.expect(left_out({ tap_holds_enabled = false }), {
			"info karabiner: Switched off (tap-holds off, key combinations on): 1 feature rule(s) not generated.",
		})
	end)
end)

helpers.describe("the switches that leave rules out", function()
	helpers.it("drop the pairs and keep the keys with the combinations off", function()
		World.expect(World.built(options({ key_combinations_enabled = false })), {
			"Command: Escape (tap) / Layer (hold)",
			"  left_command [any?] if not layer_active=1 -> @left_command_tap_min=0, @left_command=1, log(left_command), layer_active=1 | alone: escape if @left_command_tap_min=1 | up: @left_command=0, log(U:left_command), layer_active=0 | later: @left_command_tap_min=1 | delay=50 | tap=200",
			"Tab key: Nothing (tap) / Shift (hold)",
			"  tab [any?] -> @tab=1, log(tab), @tab_rollover_hold=0 | alone: tab | up: @tab=0, log(U:tab), @tab_rollover_hold=0 | interrupted: tab if @tab=1 | held: @tab_rollover_hold=1, left_shift | delay=200 | tap=200 | hold=200",
			"Space: Nothing (tap) / Cmd (hold)",
			"  spacebar [any?] -> @spacebar=1, log(spacebar), @spacebar_rollover_hold=0 | alone: spacebar | up: @spacebar=0, log(U:spacebar), @spacebar_rollover_hold=0 | interrupted: spacebar if @spacebar=1 | held: @spacebar_rollover_hold=1, left_command | delay=200 | tap=200 | hold=200",
			"Right Option: Tab (tap) / AltGr (hold)",
			"  right_command [any?] -> @right_command_tap_min=0, @right_command=1, log(right_command), right_option | alone: tab if @right_command_tap_min=1 | up: @right_command=0, log(U:right_command) | later: @right_command_tap_min=1 | delay=50 | tap=200",
		})
		World.expect(left_out({ key_combinations_enabled = false }), {
			"info karabiner: Switched off (tap-holds on, key combinations off): 3 feature rule(s) not generated.",
		})
	end)

	helpers.it("leave only right Option with both off", function()
		local both = { tap_holds_enabled = false, key_combinations_enabled = false }
		World.expect(World.built(options(both)), {
			"Right Option: Tab (tap) / AltGr (hold)",
			"  right_command [any?] -> @right_command_tap_min=0, @right_command=1, log(right_command), right_option | alone: tab if @right_command_tap_min=1 | up: @right_command=0, log(U:right_command) | later: @right_command_tap_min=1 | delay=50 | tap=200",
		})
		World.expect(left_out(both), {
			"info karabiner: Switched off (tap-holds off, key combinations off): 6 feature rule(s) not generated.",
		})
	end)

	helpers.it("keep the pairs' tap and hold with only the chords off", function()
		local names = {}
		for _, line in ipairs(World.built(options({ mod_combos_enabled = false }))) do
			names[#names + 1] = line:gsub("\n.*", "")
		end
		World.expect(names, {
			"Two (tab→spacebar): Escape (tap) / Open (hold) [var-based]",
			"Four (right_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"Command: Escape (tap) / Layer (hold)",
			"Tab key: Nothing (tap) / Shift (hold)",
			"Space: Nothing (tap) / Cmd (hold)",
			"Right Option: Tab (tap) / AltGr (hold)",
		})
	end)
end)

helpers.describe("the pairs of keys that are native again", function()
	helpers.it("track a native first key only for the pairs that read it", function()
		for _, case in ipairs({ { { tap = "escape" }, 1 }, { { hold = "escape" }, 1 }, { { combo = "escape" }, 0 } }) do
			local asked = options({ tap_holds_enabled = false })
			asked.pairs, asked.state.mod_combos_config = { PAIRS[2] }, { Two = case[1] }
			helpers.assert_eq(#World.rules_named(asked, "Tab key: passthrough"), case[2])
		end
	end)

	helpers.it("rebuild a symmetric pair in both orders for native keys", function()
		local asked = options({ tap_holds_enabled = false, combo_symmetric = true })
		asked.pairs = { PAIRS[2] }
		asked.state.mod_combos_config = { Two = { combo = "tab" } }
		World.expect(World.rules_named(asked, "Two"), {
			"Two: Tab [chord]",
			"  tab+spacebar [any?] strict after: @tab=0 -> @tab=1, tab | together=100",
			"  tab+spacebar [any?] strict_inverse after: @spacebar=0 -> @spacebar=1, tab | together=100",
		})
	end)

	helpers.it("keep the short tap of a rebuilt pair from counting as a bounce", function()
		local asked = options({ tap_holds_enabled = false })
		asked.pairs = { PAIRS[2] }
		helpers.assert_contains(World.rules_named(asked, "Two (")[1], "later: @spacebar_tap_min=1 | delay=50")
	end)
end)
