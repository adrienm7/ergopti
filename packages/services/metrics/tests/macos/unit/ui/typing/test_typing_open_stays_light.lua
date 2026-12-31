--- tests/unit/metrics/ui/typing/test_typing_open_stays_light.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, An Opening That Never Holds The Keyboard
--- DESCRIPTION:
--- Reading an application icon takes macOS some milliseconds, on the thread that
--- also handles every key. The icons are read one turn at a time, and a missing
--- keyboard map leaves the heatmap without letters rather than the page without
--- figures.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

local ICON_MS = 20

helpers.describe("typing dashboard: slow icons", function()
	helpers.it("are read one per turn of the run loop", function()
		Page.run(function(desk)
			local now_ms, read, day, apps = 0, 0, {}, {}
			hs.timer.absoluteTime = function() return now_ms * 1000000 end
			for index = 1, 5 do
				local name = "App" .. index
				day[name] = { chars = 1 }
				apps[index] = { name = function() return name end, kind = function() return 1 end,
					bundleID = function() return name end }
			end
			hs.application.runningApplications = function() return apps end
			hs.image.imageFromAppBundle = function()
				read, now_ms = read + 1, now_ms + ICON_MS
				return { setSize = function() end, encodeAsURLString = function() return "data:icon" end }
			end
			desk.reader.read_manifest = function() return { ["2026-09-01"] = day }, true end
			desk.timers[1]()
			local turn, most = 2, 0
			while desk.timers[turn] do
				local before = read
				desk.timers[turn]()
				turn, most = turn + 1, math.max(most, read - before)
			end
			helpers.assert_eq({ read, most }, { 5, 1 })
		end)
	end)
end)

helpers.describe("typing dashboard: a keyboard map macOS cannot give", function()
	for label, break_map in pairs({
		["raises"] = function()
			hs.keycodes = setmetatable({}, { __index = function() error("no input source") end })
		end,
		["is missing"] = function() hs.keycodes.map = nil end,
	}) do
		helpers.it("leaves the figures without letters when it " .. label, function()
			Page.run(function(desk)
				break_map()
				desk.reader.read_manifest = function() return { ["2026-09-01"] = { Code = { chars = 3 } } }, true end
				desk.open()
				local published = Page.publications(desk)
				helpers.assert_eq(#published, 1)
				helpers.assert_eq(published[1].data.manifest["2026-09-01"].Code.chars, 3)
				helpers.assert_eq(next(published[1].data.kc_layout), nil)
			end)
		end)
	end
end)
