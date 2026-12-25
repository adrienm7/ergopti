--- _shared/tests/lua/layouts/keylayout/emulation_level_cells_contract.lua

--- ==============================================================================
--- MODULE: Emulation Level Cells Contract
--- DESCRIPTION:
--- What `layouts.engine.composer.emulation_levels` gives the keyboard map: the
--- character of every key on each level the emulation types. The map must show
--- what typing gives under the same switches, or it teaches a wrong layout.
--- ==============================================================================

local M = {}

local Emulation = require("layouts.engine.composer.keylayout_emulation")
local Levels = require("layouts.engine.composer.emulation_levels")
local Fixture = require("tests.lua.layouts.keylayout.keylayout_emulation_fixture")

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("emulation level cells (shared contract)", function()
		helpers.it("gives each level's texts and dead keys, and nothing for a key that types nothing", function()
			local levels = Levels.of(Fixture.session(Emulation))
			helpers.assert_eq(levels.base, {
				KeyA = "a0", KeyS = { dead = "´" }, KeyD = "e", KeyF = "à", KeyQ = "q0", Space = " ", Digit1 = "!", Digit2 = "@", Digit3 = "#",
				Digit4 = "$", Digit5 = "%", Digit6 = { dead = "circ" }, Digit7 = "&", Digit8 = "*", Digit9 = "(", Digit0 = ")",
				Backquote = "`", Minus = "-", Equal = "=",
			})
			helpers.assert_eq({ levels.shift.KeyA, levels.shift.KeyS, levels.shift.Digit1 }, { "a1", { dead = "\16" }, "1" })
			helpers.assert_eq(levels.altgr, { KeyA = "a4", KeyS = { dead = "circ" }, Digit1 = "¹" })
			helpers.assert_eq(levels.shift_altgr, { KeyA = "a5" })
		end)

		helpers.it("follows the number-row order on the levels without AltGr", function()
			local levels = Levels.of(Fixture.session(Emulation, { number_row = "digits" }))
			helpers.assert_eq({ levels.base.Digit1, levels.shift.Digit1, levels.altgr.Digit1 }, { "1", "!", "¹" })
			helpers.assert_eq({ levels.base.Minus, levels.base.KeyA, levels.shift.KeyA }, { "-", "a0", "a1" }, "the other keys stay")
			-- With CapsLock the row is already in the asked order: its own swaps are not read.
			levels = Levels.of(Fixture.session(Emulation, { number_row = "symbols" }))
			helpers.assert_eq({ levels.base.Digit1, levels.shift.Digit1 }, { "!", "1" })
		end)

		helpers.it("omits the rows and the layers left to the OS", function()
			local levels = Levels.of(Fixture.session(Emulation, { emulate_home_row = false, emulate_number_row = false, alt_gr = false }))
			helpers.assert_eq(levels, { base = { KeyQ = "q0", Space = " " }, shift = {} })
			helpers.assert_eq(Levels.of(Fixture.session(Emulation, { base = false })), {})
		end)

		helpers.it("reads a session without dropping its dead key and refuses an unconfigured one", function()
			local live = Fixture.session(Emulation)
			Emulation.decide(live, "KeyS")
			Levels.of(live)
			helpers.assert_eq(live.state, "s1")
			local model = Emulation.compile(Fixture.canonical(), Fixture.KEYCODES, "iso")
			Fixture.assert_raises(helpers, "The emulation session is not configured.", Levels.of, Emulation.new_session(model, Fixture.ROWS))
		end)
	end)
end

return M
