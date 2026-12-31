--- tests/unit/menu/structure/test_demo_extension_menu.lua

--- ==============================================================================
--- MODULE: The Demo Extension's Menu Entries
--- DESCRIPTION:
--- Runs extensions/ergopti-demo/shortcuts/menu.lua in the sandbox a driver gives
--- an extension (add_item, t, ext_name, hs) and clicks each entry it adds.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "Demo pack"

--- Runs the extension's menu and returns its entries and what the clicks did.
local function entries()
	local added, calls = {}, {}
	local sandbox = setmetatable({
		add_item = function(item) added[#added + 1] = item end,
		t = function(key) return "text:" .. key end,
		ext_name = NAME,
		hs = {
			dialog = { alert = function(...) calls[#calls + 1] = { "alert", ... } end },
			urlevent = { openURL = function(url) calls[#calls + 1] = { "open", url } end },
		},
	}, { __index = _G })
	local path = helpers.driver_root() .. "/../common/extensions/ergopti-demo/shortcuts/menu.lua"
	local chunk
	if setfenv then
		chunk = assert(loadfile(path))
		setfenv(chunk, sandbox)
	else
		chunk = assert(loadfile(path, "t", sandbox))
	end
	chunk()
	return added, calls
end

helpers.describe("the demo extension's shortcut menu", function()
	helpers.it("adds two windows, a separator, then the page, and nothing before a click", function()
		local added, calls = entries()
		local titles = {}
		for index, item in ipairs(added) do titles[index] = item.title end
		helpers.assert_eq(titles, {
			"text:ext.demo.open_demo_gui", "text:ext.demo.show_info", "-", "text:ext.demo.visit_docs",
		})
		helpers.assert_nil(added[3].fn, "the separator runs nothing")
		helpers.assert_eq(calls, {})
	end)

	helpers.it("opens the demo window under the extension's name", function()
		local added, calls = entries()
		added[1].fn()
		helpers.assert_eq(calls, { { "alert", NAME, "text:ext.demo.gui_message", "OK" } })
	end)

	helpers.it("shows the extension's name and version", function()
		local added, calls = entries()
		added[2].fn()
		helpers.assert_eq(calls, { { "alert", "Info", "Extension : Demo pack\nVersion : 1.0.0", "OK" } })
	end)

	helpers.it("opens the project page", function()
		local added, calls = entries()
		added[4].fn()
		helpers.assert_eq(calls, { { "open", "https://github.com/adrienm7/ergopti" } })
	end)
end)
