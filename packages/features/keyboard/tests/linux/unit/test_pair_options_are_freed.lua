--- tests/unit/keyboard/test_pair_options_are_freed.lua

--- ==============================================================================
--- MODULE: Replaced Engine Options Are Freed (Linux)
--- DESCRIPTION:
--- Every reload of the pair settings issues new engine options with a proof.
--- The proof of options nobody uses any more goes with them, and the proof of
--- options still in use stays.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.key_combinations_owner_fixture")

local RELOADS = 5

--- Frees everything unreachable; one pass may leave what a weak table held.
local function collect()
	for _ = 1, 3 do collectgarbage("collect") end
end

--- How many of the options a weak set still holds.
local function count(watched)
	local kept = 0
	for _ in pairs(watched) do kept = kept + 1 end
	return kept
end

helpers.describe("the engine options of an earlier configuration", function()
	helpers.it("are freed once the engine drops them", function()
		Fixture.with_issued(function(state)
			local watched = setmetatable({}, { __mode = "k" })
			for _ = 1, RELOADS do
				local options = state.owner.engine_options({ tab = 300 })
				helpers.assert_eq(state.module.buffered_settings_current(options), true, "issued with its proof")
				watched[options] = true
			end
			-- The controlled manager remembers the last options it was asked about.
			state.asked = nil
			collect()
			helpers.assert_eq(count(watched), 0, "options nobody holds")
		end)
	end)
	helpers.it("keep their proof while the engine holds them", function()
		Fixture.with_issued(function(state)
			collect()
			helpers.assert_eq(state.current(), true)
			state.bytes = ""
			helpers.assert_eq(state.current(), false, "and the proof still reads the file")
		end)
	end)
end)
