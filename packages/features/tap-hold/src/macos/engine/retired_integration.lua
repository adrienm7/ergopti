--- tap_hold/engine/retired_integration.lua

--- ==============================================================================
--- MODULE: Retired Karabiner Switch (macOS)
--- DESCRIPTION:
--- Owns `[karabiner] enabled` of tap_hold.toml, which builds before 2026-09-22
--- wrote on first launch and no build reads since: `integration_enabled` is the
--- switch. Its reader warns through report(); the cleanup window offers it
--- through collect(). Those builds wrote it under its `[karabiner]` header,
--- the one spelling the cleanup engine addresses.
---
--- FEATURES & RATIONALE:
--- 1. Never an answer. The old value was a default, not the user's choice, so it
---    is only named, and only an explicit cleanup removes it (issue 122).
--- 2. Nothing else is offered. The file is shared by the three drivers, so an
---    entry macOS does not read may belong to Windows or Linux: collect() marks
---    every other entry as used.
--- 3. A file saved by a newer build, or with an unusable version stamp, is never
---    written, as in tap_hold/engine/file.lua: the cleanup offers nothing there.
--- ==============================================================================

local M = {}

local Migrate = require("tap_hold.engine.migrate")
local Outdated = require("settings.engine.migration.outdated")
local TapHoldFile = require("tap_hold.engine.file")

local SECTION = require("tap_hold.engine.shared_file").KARABINER
local LEGACY_INTEGRATION_KEY = "enabled"
local DETAIL = "the retired integration key is ignored; integration_enabled owns consent"





-- ==============================
-- ==============================
-- ======= 1/ The Warning =======
-- ==============================
-- ==============================

--- Names the retired key when a file holds it, without reading its value.
--- @param integration any The decoded `[karabiner]` section.
--- @param path string The tap_hold.toml holding it.
--- @param sink table|nil The reporting owner's logger.
function M.report(integration, path, sink)
	if type(integration) == "table" and integration[LEGACY_INTEGRATION_KEY] ~= nil then
		Outdated.report_cleanable(path, { SECTION, LEGACY_INTEGRATION_KEY }, DETAIL, sink)
	end
end





-- ==============================
-- ==============================
-- ======= 2/ The Cleanup =======
-- ==============================
-- ==============================

--- Whether this build may write a tap_hold.toml.
--- @param document table Decoded file, not edited.
--- @param shapes table|nil Its shape receipt.
--- @return boolean writable
local function is_writable(document, shapes)
	local registry = TapHoldFile.registry()
	local version = Migrate.version(document, registry, function(value)
		return type(value) == "table" and not (shapes and shapes.arrays[value])
	end)
	return version ~= nil and version <= registry.current
end

--- The collector of tap_hold.toml for the cleanup engine (unused_keys.lua):
--- marks every entry as used but the retired key.
--- @param decoded table Decoded file, not edited.
--- @param mark function mark(...segments).
--- @param shapes table|nil Its shape receipt.
function M.collect(decoded, mark, shapes)
	local integration = decoded[SECTION]
	local offers = type(integration) == "table" and integration[LEGACY_INTEGRATION_KEY] ~= nil and is_writable(decoded, shapes)
	-- An empty quoted name has no line the cleanup can cut, and no mark.
	for section in pairs(decoded) do
		if section ~= "" and not (offers and section == SECTION) then mark(section) end
	end
	if not offers then return end
	for key in pairs(integration) do
		if key ~= "" and key ~= LEGACY_INTEGRATION_KEY then mark(SECTION, key) end
	end
end

return M
