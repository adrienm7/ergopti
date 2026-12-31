--- tests/unit/hotstrings/engine/expander/keymap_utils/test_paste_debts_and_answers.lua

--- ==============================================================================
--- MODULE: Keymap Paste Debts And Answers Tests
--- DESCRIPTION:
--- A settled timer debt is forgotten, a restore that cannot prove ownership says
--- why, a slow handoff never lets a later token overtake its own tick, and
--- an unknown window still answers with its context generation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_output_fixture")
local Window = require("tests.support.keymap_window_fixture")

local function cancels_of(world, handle)
	local count = 0
	for _, cancelled in ipairs(world.cancels) do
		if cancelled == handle then count = count + 1 end
	end
	return count
end

helpers.describe("keymap paste: debts once settled", function()
	helpers.it("forgets a restore timer once its refused stop has settled", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		local first = world.timers[1]
		world.refuse.cancel = "false"
		helpers.assert_eq((pcall(utils.emit_text, Fixture.LONG)), false)
		world.refuse.cancel = nil
		utils.emit_text(Fixture.LONG)
		local settled = cancels_of(world, first)
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(cancels_of(world, first), settled, "a settled timer is not stopped again")
	end)

	helpers.it("says why an unprovable clipboard is kept", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		world.refuse.changeCount = function() return nil end
		Fixture.tick(world)
		helpers.assert_true(Fixture.logged(world, "error: ", "ownership retained for retry",
			"builtin clipboard ownership unproven"))
	end)
end)

helpers.describe("keymap output: the clock of the ordered emission", function()
	helpers.it("keeps a token for its own tick after a slow paste handoff", function()
		local utils, world = Fixture.new()
		utils.emit_tokens({ Fixture.paste("one"), Fixture.paste("two"), { kind = "key", value = "tab" } })
		local tx = world.transactions[1]
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		world.refuse.stroke = function(modifiers, key)
			local batch = { key = key }
			world.output[#world.output + 1] = (#modifiers > 0 and "cmd+" or "") .. "<" .. key .. ">"
			Fixture.dispatch(tx, batch, "dispatched")
			-- The handoff settles before the emission returns.
			world.clock = world.clock + 1
			return true, batch
		end
		Fixture.tick(world, 0.081)
		helpers.assert_eq(world.output, { "cmd+<v>", "cmd+<v>" }, "the key is one tick later")
		Fixture.tick(world, 0.081)
		helpers.assert_eq(world.output, { "cmd+<v>", "cmd+<v>", "<tab>" })
	end)
end)

helpers.describe("keymap window: the context generation of an unknown answer", function()
	helpers.it("comes with the selftest answer for a window not yet classified", function()
		local utils = Window.new()
		local generation = utils.start_ignored_win_tracking({}, {})
		helpers.assert_eq(table.pack(utils.selftest_window_context()), { nil, generation, n = 2 })
	end)

	helpers.it("answers unknown with the context generation it stopped at", function()
		local utils = Window.classified()
		utils.stop()
		local verdict, generation = utils.is_ignored_window({}, {})
		helpers.assert_nil(verdict)
		helpers.assert_eq(type(generation), "number")
		helpers.assert_true(generation > 0)
		local selftest, selftest_generation = utils.selftest_window_context()
		helpers.assert_nil(selftest)
		helpers.assert_eq(selftest_generation, generation)
	end)
end)
