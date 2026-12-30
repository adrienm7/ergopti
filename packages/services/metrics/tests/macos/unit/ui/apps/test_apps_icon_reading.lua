--- tests/unit/metrics/ui/apps/test_apps_icon_reading.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, The Icons It Asks macOS For
--- DESCRIPTION:
--- Icons are sent to the page as text, so a full-size one would weigh megabytes
--- for each application. A program without an identity has no icon of its own,
--- and the generic one of macOS would pass for it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

--- Opens over one running program and returns the icons shown and the sizes asked.
local function open_with(bundle_id, image)
	local icons, sizes = nil, {}
	Desk.open(function(_, desk)
		hs.application.runningApplications = function()
			return { { name = function() return "Code" end, kind = function() return 1 end,
				bundleID = function() return bundle_id end } }
		end
		hs.image.imageFromAppBundle = image or function()
			return { setSize = function(_, size) sizes[#sizes + 1] = size end,
				encodeAsURLString = function() return "data:icon" end }
		end
		desk.settle()
		icons = Desk.publications(desk)[1].icons
	end)
	return icons, sizes
end

helpers.describe("apps dashboard: an application's icon", function()
	helpers.it("is reduced before it is sent", function()
		local icons, sizes = open_with("com.example.code")
		helpers.assert_eq(icons, { Code = "data:icon" })
		helpers.assert_eq(sizes, { { w = 64, h = 64 } })
	end)

	helpers.it("is not the generic one for a program without an identity", function()
		helpers.assert_eq((open_with(nil)), {})
	end)

	for label, image in pairs({ ["cannot be read"] = function() error("no bundle") end,
		["does not exist"] = function() return nil end }) do
		helpers.it("is left out, with the figures still shown, when it " .. label, function()
			helpers.assert_eq((open_with("com.example.code", image)), {})
		end)
	end
end)
