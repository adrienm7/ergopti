--- tests/unit/metrics/ui/typing/test_typing_pseudo_applications.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, Rows That Are No Applications
--- DESCRIPTION:
--- The history holds rows for the system and for typing whose application was
--- unknown. The page never preselects them, so the figures prepared for it must
--- leave them out as well, and no icon may be looked up for them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- Running applications which all have an icon, and the sizes asked for.
local function native(names)
	local sizes = {}
	_G.hs.application.runningApplications = function()
		local apps = {}
		for _, name in ipairs(names) do
			apps[#apps + 1] = {
				name = function() return name end,
				kind = function() return 1 end,
				bundleID = function() return name end,
			}
		end
		return apps
	end
	_G.hs.image.imageFromAppBundle = function(name)
		return {
			setSize = function(_, size) sizes[#sizes + 1] = { name = name, size = size } end,
			encodeAsURLString = function() return "data:" .. name end,
		}
	end
	return sizes
end

helpers.describe("typing dashboard: rows that are no applications", function()
	helpers.it("are not preselected and get no icon, though programs carry their names", function()
		Page.run(function(desk)
			local names = { "Code", "Unknown", "_sys", "_system" }
			local sizes, asked = native(names), nil
			local day = {}
			for _, name in ipairs(names) do day[name] = { chars = 1 } end
			desk.reader.read_manifest = function() return { ["2026-09-01"] = day }, true end
			desk.reader.read_ngrams = function(_, _, _, apps)
				asked = apps
				return {}, true
			end
			desk.open()
			helpers.assert_eq(asked, { "Code" })
			helpers.assert_eq(Page.publications(desk)[1].data.app_icons, { Code = "data:Code" })
			helpers.assert_eq(sizes, { { name = "Code", size = { w = 32, h = 32 } } },
				"one small icon is read, not one per row")
		end)
	end)

	helpers.it("do not hide typing in an application macOS gave no name", function()
		Page.run(function(desk)
			local asked
			desk.reader.read_manifest = function() return { ["2026-09-01"] = { [""] = { chars = 1 } } }, true end
			desk.reader.read_ngrams = function(_, _, _, apps)
				asked = apps
				return {}, true
			end
			desk.open()
			helpers.assert_eq(asked, { "" })
		end)
	end)
end)
