--- tests/unit/gestures/engine/desktop_actions/test_window_actions.lua

--- ==============================================================================
--- MODULE: Window Placement Actions (macOS)
--- DESCRIPTION:
--- Replays the shared zone vectors, then runs each window action through the
--- real registry on a recording focused window.
---
--- ROOT CAUSE ENCODED:
--- Only the left and right halves and « maximize » existed: a window could not
--- be minimized alone, centered, put in a quarter or sent to another screen.
--- ==============================================================================

local helpers = require("tests.helpers")

package.loaded["gestures.engine.actions"] = nil
local Actions = helpers.load_with_stubs("gestures.engine.actions")
local Zones = require("shortcuts.engine.actions.window_zones")

--- Runs one action on a recording focused window.
--- @param action string
--- @return table calls
local function run(action)
	local calls = {}
	local window
	local function record(name)
		return function(_, ...)
			calls[#calls + 1] = { name, ... }
			return window
		end
	end
	window = {
		screen = function() return { frame = function() return { x = 0, y = 30, w = 1920, h = 1050 } end } end,
		size = function() return { w = 800, h = 650 } end,
		setFrame = record("setFrame"), setTopLeft = record("setTopLeft"), minimize = record("minimize"),
		moveOneScreenWest = record("moveOneScreenWest"), moveOneScreenEast = record("moveOneScreenEast"),
	}
	local previous = _G.hs.window
	_G.hs.window = { focusedWindow = function() return window end }
	local ok, err = pcall(Actions.execute_single, action, "tap_3")
	_G.hs.window = previous
	if not ok then error(err, 0) end
	return calls
end

helpers.describe("macOS window zones (window-zone-vectors)", function()
	helpers.it("every zone and center matches the shared vectors (window-zone-vectors)", function()
		local file = assert(io.open(helpers.shared("tests/corpus/window_zones/vectors.json"), "r"))
		local corpus = assert(require("core.fs.adapters.json_codec").decode(file:read("*a")))
		file:close()
		for _, vector in ipairs(corpus.zones) do
			for action, expected in pairs(vector.expected) do
				local rect = Zones.place(vector.area, Zones.ZONES[action])
				helpers.assert_eq({ rect.x, rect.y, rect.w, rect.h }, expected, vector.id .. " " .. action)
			end
		end
		for _, vector in ipairs(corpus.center) do
			helpers.assert_eq({ Zones.center(vector.area, vector.size[1], vector.size[2]) }, vector.expected, vector.id)
		end
	end)
end)

helpers.describe("macOS window actions (window-placement)", function()
	helpers.it("a quarter sets the frame inside the free part of the screen (window-placement)", function()
		helpers.assert_eq(run("snap_bottom_right"), { { "setFrame", { x = 960, y = 555, w = 960, h = 525 } } })
		helpers.assert_eq(run("snap_top"), { { "setFrame", { x = 0, y = 30, w = 1920, h = 525 } } })
	end)

	helpers.it("center_window moves the corner and keeps the size (window-placement)", function()
		helpers.assert_eq(run("center_window"), { { "setTopLeft", { x = 560, y = 230 } } })
	end)

	helpers.it("minimize and the two screens call their own window method (window-placement)", function()
		helpers.assert_eq(run("minimize_window"), { { "minimize" } })
		helpers.assert_eq(run("window_screen_left"), { { "moveOneScreenWest", true, true } })
		helpers.assert_eq(run("window_screen_right"), { { "moveOneScreenEast", true, true } })
	end)
end)
