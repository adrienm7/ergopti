--- tests/support/updater/macos_release_assets.lua

--- ==============================================================================
--- MODULE: macOS Release Asset Fixture
--- DESCRIPTION:
--- The "assets" member of a release-list fixture that carries the macOS
--- archive, its name read from the shared updater defaults so no test spells
--- it. The update checks offer only a release that carries a macOS archive
--- (updater.engine release_carries_platform).
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

--- The macOS zip archive's name, from the shared release asset declaration.
--- @return string name
function M.archive_name()
	local handle = assert(io.open(helpers.shared("updater/data/defaults.json"), "rb"))
	local decoded = assert(Json.decode(handle:read("*a")), "the shared updater defaults must decode")
	handle:close()
	local name = decoded.release_assets.macos_bundle
	assert(type(name) == "string" and name ~= "", "the shared defaults declare the macOS archive")
	return name
end

--- The JSON "assets" member of a release that carries the macOS archive.
--- @return string member '"assets":[...]'
function M.member()
	local name = M.archive_name()
	return '"assets":[{"name":"' .. name .. '","browser_download_url":"https://example.invalid/' .. name .. '"}]'
end

return M
