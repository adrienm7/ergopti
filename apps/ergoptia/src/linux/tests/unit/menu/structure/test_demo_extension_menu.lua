--- tests/unit/menu/structure/test_demo_extension_menu.lua

--- ==============================================================================
--- MODULE: The Demo Extension's Menu Entries
--- DESCRIPTION:
--- Runs extensions/ergopti-demo/shortcuts/menu.lua in the sandbox a driver gives
--- an extension (add_item, ext_name and, on macOS, hs) and clicks each entry.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "Demo pack"

--- Runs the extension's menu and returns its entries and what the clicks did.
--- @param system string "macos" or "linux", whose own windows and browser answer.
local function entries(system)
	local added, calls = {}, {}
	local function record(name)
		return function(...) calls[#calls + 1] = { name, (...), select(2, ...) } end
	end
	local sandbox = setmetatable({
		add_item = function(item) added[#added + 1] = item end,
		ext_name = NAME,
		hs = system == "macos" and {
			dialog = { blockAlert = record("alert") },
			urlevent = { openURL = record("open") },
		} or false,
		require = function(name)
			assert(system == "linux", "only Linux loads the driver's modules")
			if name == "core.ui.ui.async_dialog" then return { message = record("message") } end
			assert(name == "apps.adapters.desktop_opener", name)
			return { open = function(address) calls[#calls + 1] = { "open", address } end }
		end,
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
	helpers.it("adds a message, a separator, then the website, and nothing before a click", function()
		for _, system in ipairs({ "macos", "linux" }) do
			local added, calls = entries(system)
			local titles = {}
			for index, item in ipairs(added) do titles[index] = item.title end
			helpers.assert_eq(titles, { "Say hello", "-", "Open the website" })
			helpers.assert_nil(added[2].fn, "the separator runs nothing")
			helpers.assert_eq(calls, {})
		end
	end)

	helpers.it("says hello under the extension's name", function()
		local added, calls = entries("macos")
		added[1].fn()
		helpers.assert_eq(calls, { { "alert", NAME, "Hello from Demo pack!", "OK" } })
		added, calls = entries("linux")
		added[1].fn()
		helpers.assert_eq(calls, { { "message", "info", NAME, "Hello from Demo pack!" } })
	end)

	helpers.it("opens the website", function()
		for _, system in ipairs({ "macos", "linux" }) do
			local added, calls = entries(system)
			added[3].fn()
			helpers.assert_eq(calls, { { "open", "https://ergopti.fr" } })
		end
	end)
end)
