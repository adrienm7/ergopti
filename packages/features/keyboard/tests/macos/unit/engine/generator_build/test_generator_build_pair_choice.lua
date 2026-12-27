--- tests/unit/keyboard/engine/generator_build/test_generator_build_pair_choice.lua

--- ==============================================================================
--- MODULE: Which Pairs Deploy a Rule
--- DESCRIPTION:
--- A pair Hammerspoon runs, the second half of a symmetric pair, an action no
--- chord can run and a binding that names nothing known: what each still
--- deploys, and what the log keeps of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local ALL_SLOTS = { tap = "escape", hold = "open", combo = "tab" }

--- The descriptions deployed for the pair of A and B, and what the log says of it.
--- @param slots any The pair's binding.
--- @param change function|nil fn(options) changes the build.
--- @return table names
--- @return table logs
local function pair_built(slots, change)
	local names, logs = {}, {}
	World.with(function(world)
		local options = { pairs = { World.pair("Pair", "a", "b") },
			state = World.state({ mod_combos_config = { Pair = slots } }) }
		if change then change(options) end
		local built = world.build(options)
		for _, line in ipairs(World.lines(built.rules)) do
			if line:sub(1, 4) == "Pair" then names[#names + 1] = line:gsub("\n.*", "") end
		end
		for _, line in ipairs(world.logs) do
			if line:find("Combo '", 1, true) or line:find("→ rule:", 1, true) then logs[#logs + 1] = line end
		end
	end)
	return names, logs
end

helpers.describe("the pairs that deploy a rule", function()
	helpers.it("deploy the chord first, then the tap and hold, and log each", function()
		local names, logs = pair_built(ALL_SLOTS)
		World.expect(names, {
			"Pair: Tab [chord]",
			"Pair (a→b): Escape (tap) / Open (hold) [var-based]",
		})
		World.expect(logs, {
			"debug karabiner: Combo 'Pair': tap=escape, hold=open, combo=tab (non_canonical=false).",
			"debug karabiner:   → rule: Pair: Tab [chord]",
			"debug karabiner:   → rule: Pair (a→b): Escape (tap) / Open (hold) [var-based]",
		})
	end)

	helpers.it("name the action of each slot in the log, one slot at a time", function()
		for slot, line in pairs({
			tap = "debug karabiner: Combo 'Pair': tap=tab, hold=none, combo=none (non_canonical=false).",
			hold = "debug karabiner: Combo 'Pair': tap=none, hold=tab, combo=none (non_canonical=false).",
			combo = "debug karabiner: Combo 'Pair': tap=none, hold=none, combo=tab (non_canonical=false).",
		}) do
			local _, logs = pair_built({ [slot] = "tab" })
			helpers.assert_eq(logs[1], line)
			helpers.assert_eq(#logs, 2)
		end
	end)

	helpers.it("are silent for a pair with nothing", function()
		for _, slots in ipairs({ {}, { tap = "none", hold = "none", combo = "none" } }) do
			local names, logs = pair_built(slots)
			World.expect(names, {})
			World.expect(logs, {})
		end
	end)
end)

helpers.describe("the pairs that deploy only some of their rules", function()
	helpers.it("leave alone a pair Hammerspoon runs itself, and go on with the next", function()
		local names, logs = pair_built(ALL_SLOTS, function(options)
			options.pairs[1].menu_hidden = true
			options.pairs[2] = World.pair("Pair 2", "c", "d")
			options.state.mod_combos_config["Pair 2"] = { combo = "tab" }
		end)
		World.expect(names, { "Pair 2: Tab [chord]" })
		helpers.assert_eq(#logs, 2)
	end)

	helpers.it("give the second half of a symmetric pair its tap and hold only", function()
		local names, logs = pair_built(ALL_SLOTS, function(options)
			options.non_canonical, options.state.combo_symmetric = { Pair = true }, true
		end)
		World.expect(names, {
			"Pair (a→b): Escape (tap) / Open (hold) [var-based]",
		})
		helpers.assert_eq(logs[1], "debug karabiner: Combo 'Pair': tap=escape, hold=open, combo=none (non_canonical=true).")
	end)

	helpers.it("keep both halves' chords when the pairs are not symmetric", function()
		local names = pair_built(ALL_SLOTS, function(options) options.non_canonical = { Pair = true } end)
		helpers.assert_eq(names[1], "Pair: Tab [chord]")
		names = pair_built(ALL_SLOTS, function(options) options.state.combo_symmetric = true end)
		helpers.assert_eq(names[1], "Pair: Tab [chord]", "the first half carries the chord")
	end)

	helpers.it("refuse an action no chord can run, and say so", function()
		local names, logs = pair_built({ tap = "escape", combo = "sticky_shift" })
		World.expect(names, {
			"Pair (a→b): Escape (tap) / Nothing (hold) [var-based]",
		})
		helpers.assert_eq(logs[1], "warn karabiner: Combo 'Pair': the action 'sticky_shift' cannot run as a chord;"
			.. " that chord does nothing.")
		helpers.assert_eq(logs[2], "debug karabiner: Combo 'Pair': tap=escape, hold=none, combo=none (non_canonical=false).")
	end)

	helpers.it("do nothing for a slot naming an unknown action or a binding that is no table", function()
		for _, slots in ipairs({ { tap = "gone" }, { hold = "gone" }, { combo = "gone" }, "escape", 3 }) do
			World.expect((pair_built(slots)), {})
		end
	end)

	helpers.it("name the empty action of the catalogue for one that is gone", function()
		World.expect((pair_built({ tap = "escape", hold = "gone" })),
			{ "Pair (a→b): Escape (tap) / Nothing (hold) [var-based]" })
	end)

	helpers.it("say nothing of a chord while the chords are off", function()
		local names, logs = pair_built({ combo = "tab" }, function(options) options.state.mod_combos_enabled = false end)
		World.expect(names, {})
		World.expect(logs, {})
	end)

	helpers.it("answer the first key held first when two of them share the second", function()
		World.expect(World.rules_named({ pairs = { World.pair("Pair", "a", "c"), World.pair("Pair 2", "b", "c") },
			keys = { World.key("a", "Pair key") },
			state = World.state({ mod_combos_config = { Pair = { tap = "escape" }, ["Pair 2"] = { tap = "tab" } } }) }, "Pair"),
			{
				"Pair (a→c): Escape (tap) / Nothing (hold) [var-based]",
				"  c [any?] if @a=1 & not BARE ke_before_b_a=1 -> escape",
				"Pair 2 (b→c): Tab (tap) / Nothing (hold) [var-based]",
				"  c [any?] if @b=1 & not BARE ke_before_a_b=1 -> tab",
				"Pair key: passthrough (variable tracked)",
				"  a [any?] -> @a=1, BARE ke_before_b_a=0, BARE ke_before_b_a=1 if @b=1, a | up: @a=0, BARE ke_before_b_a=0, BARE ke_before_a_b=0",
			})
	end)

	helpers.it("still build a catalogue without its empty action", function()
		local names = pair_built({ tap = "escape" }, function(options)
			options.actions = { { id = "escape", label = "Escape", karabiner_to = { { key_code = "escape" } } } }
		end)
		World.expect(names, { "Pair (a→b): Escape (tap) / none (hold) [var-based]" })
	end)
end)
