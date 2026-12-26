--- tests/unit/core/ui/engine/test_cursor_window_focus.lua

--- ==============================================================================
--- MODULE: Cursor Window Focus Ancestry (Linux)
--- DESCRIPTION:
--- The shortest focus ancestry a snapshot can carry: the focused window is the
--- named root itself, with no child between them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Policy = require("core.ui.engine.cursor_window_policy")

local PACKET = table.concat({
	"source", "ROOT=900",
	"pointer", "X=5", "Y=5", "SCREEN=0",
	"monitors", "Monitors: 1", " 0: L 100/1x100/1+0+0 L",
	"active", "101",
	"focus", "900", "end_focus",
	"desktop", "0",
	"stacking", "101",
	"window 101", "UNAVAILABLE=1", "end_window",
	"end_snapshot",
}, "\n") .. "\n"

helpers.describe("cursor window focus ancestry", function()
	helpers.it("admits an ancestry holding the root alone", function()
		local snapshot = Policy.parse_snapshot(PACKET)
		helpers.assert_eq(type(snapshot), "table", "the packet is accepted")
		helpers.assert_eq(snapshot.focus_chain, { 900 })
	end)
end)
