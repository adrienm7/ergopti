--- tests/unit/core/lifecycle/engine/test_engine_managed_python_locator.lua

--- ==============================================================================
--- MODULE: Managed Python Locator Matches Its Release Record
--- DESCRIPTION:
--- The generated locator names, per macOS architecture, the interpreter inside
--- the release the JSON record pins.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Locator = require("core.lifecycle.engine.core.managed_python_locator")

helpers.describe("managed Python locator (engine-python-locator)", function()
	helpers.it("names one interpreter per architecture of the pinned release", function()
		local source = debug.getinfo(1, "S").source:gsub("^@", "")
		local root = source:match("^(.*)/macos/tests/unit/") or ".."
		local file = assert(io.open(root .. "/_shared/ai/data/managed_python_release.json", "r"))
		local record = Json.decode(file:read("*a"))
		file:close()
		local expected, families = {}, { aarch64 = "arm64", x86_64 = "x86_64" }
		for _, download in pairs(record.downloads) do
			local family = download.arch.family
			expected[families[family]] = string.format("cpython-%d.%d.%d-macos-%s-none/bin/python%d.%d",
				download.major, download.minor, download.patch, family, download.major, download.minor)
		end
		helpers.assert_not_nil(expected.arm64)
		helpers.assert_not_nil(expected.x86_64)
		helpers.assert_eq(Locator, expected)
	end)
end)
