--- _shared/tests/lua/shortcuts/sequence_listing_adapter_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Listing Of An Adapter
--- DESCRIPTION:
--- What a Lua driver's own M.list() answers while its shortcuts run, while a
--- pause holds them, and once they are stopped.
--- ==============================================================================

local BODY = '[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n"release-left_ctrl-left_shift" = "none"\n'

--- @param helpers table The driver's assertion helpers.
--- @param fixture function (body, world) -> the started adapter over that config.toml.
--- @param restore function () Ends the fixture.
return function(helpers, fixture, restore)
	helpers.describe("shortcut sequences: the listing of a running adapter", function()
		helpers.it("(sequence-listing-adapter) lists what runs, what a pause stops, and what a stop leaves", function()
			for _, active in ipairs({ true, false }) do
				local Sequences = fixture(BODY, { active = active })
				local rows = Sequences.list()
				helpers.assert_eq(#rows, 1, "a trigger switched off is no shortcut")
				helpers.assert_eq({ rows[1].id, rows[1].action, rows[1].enabled }, { "seq-primary_k-s", "select_line", active })
				Sequences.stop()
				rows = Sequences.list()
				helpers.assert_eq({ rows[1].id, rows[1].enabled }, { "seq-primary_k-s", false }, "read from the file once stopped")
				restore()
			end
		end)
	end)
end
