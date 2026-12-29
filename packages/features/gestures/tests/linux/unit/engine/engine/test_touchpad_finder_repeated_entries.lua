--- tests/unit/gestures/engine/engine/test_touchpad_finder_repeated_entries.lua

--- ==============================================================================
--- MODULE: Touchpad Ranking Over Entries That Tie on Everything
--- DESCRIPTION:
--- Entries with the same finger count, event node and name are equal to the
--- ranking, which must still order them: a comparison that answers "before" for
--- two equal entries makes table.sort raise, and no touchpad would be found.
--- ==============================================================================

local helpers = require("tests.helpers")

local Finder = require("gestures.adapters.touchpad_finder")

-- One record of a three-finger touchpad, as /proc/bus/input/devices prints it.
local RECORD = table.concat({
	"I: Bus=0018 Vendor=06cb Product=7a13 Version=0100",
	'N: Name="Pad"',
	"H: Handlers=mouse1 event7",
	"B: PROP=5",
	"B: EV=b",
	"B: KEY=6520 10000 0 0 0 0",
	"B: ABS=661800011000003",
}, "\n") .. "\n\n"

local REPEATS = 6

helpers.describe("touchpad ranking: entries that tie", function()
	helpers.it("lists every one of them", function()
		local found = Finder.list(RECORD:rep(REPEATS))
		helpers.assert_eq(#found, REPEATS)
		helpers.assert_eq(found[REPEATS].path, "/dev/input/event7")
	end)
end)
