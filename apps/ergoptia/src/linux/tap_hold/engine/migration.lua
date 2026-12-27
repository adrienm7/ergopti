--- tap_hold/engine/migration.lua

--- ==============================================================================
--- MODULE: Tap-Hold File Migration (Linux)
--- DESCRIPTION:
--- Binds the shared tap-hold migrator (_shared/tap_hold/engine/migrate.lua) to this
--- driver: the registry is _shared/tap_hold/data/migrations.toml, the table dialect
--- is tap_hold_shapes, and the retired delays are the Linux column of
--- ``[tap_hold.retired_delays]`` in the shared defaults.
---
--- FEATURES & RATIONALE:
--- 1. One migration for the loader, the writer and the first-run wizard. The
---    writer migrates the file on disk (boot, and before any change it
---    publishes); the loader applies the same step to the document it was
---    given, so a file the boot has not touched yet (the folder the wizard
---    inspects) is never read differently from one that was migrated.
--- 2. The registry is read once and validated; a defect raises, because a driver
---    that guessed a version would rewrite a user's file wrongly.
--- ==============================================================================

local M = {}

local FileHead = require("core.fs.engine.file_head")
local Migrate = require("tap_hold.engine.migrate")
local Shapes = require("tap_hold.engine.shapes")
local Paths = require("core.fs.engine.paths")

M.META_SECTION = Migrate.META_SECTION
M.VERSION_KEY = Migrate.VERSION_KEY

local _registry = nil

--- The validated shared registry, read once.
--- @return table registry See migrate.parse_registry.
function M.registry()
	if _registry == nil then _registry = Migrate.load_registry(Paths.shared("tap_hold/data/migrations.toml"), FileHead.read) end
	return _registry
end

--- Migrates a decoded user document in place and stamps it.
--- @param document table Decoded user document, edited in place.
--- @param shapes table|nil Canonical shape receipt of the document.
--- @param retired table Driver key id -> the delay an earlier build shipped.
--- @return string outcome "migrated", "current", "newer" or "invalid".
--- @return number|string detail The version the document carried, or why its
---   stamp is invalid.
function M.read_as_current(document, shapes, retired)
	return Migrate.apply(document, M.registry(), retired, function(value) return Shapes.is_table(value, shapes) end)
end

--- The ops that migrate a file in place (see migrate.file_operations); the
--- document is not edited.
--- @param document table Decoded user document.
--- @param shapes table|nil Canonical shape receipt of the document.
--- @param retired table Driver key id -> the delay an earlier build shipped.
--- @return string outcome "migrated", "current", "newer" or "invalid".
--- @return number|string detail Version or reason.
--- @return table|nil ops The edits, for "migrated".
function M.file_operations(document, shapes, retired)
	return Migrate.file_operations(document, M.registry(), retired, function(value) return Shapes.is_table(value, shapes) end)
end

--- The first setting a migration had to delete and the line editor left. It
--- edits `[table]` sections alone: a key spelled as an inline table keeps its
--- retired delay, and the stamp would then make it the user's own.
--- @param edited table The decoded candidate.
--- @param operations table What M.file_operations() asked for.
--- @return string|nil path Dotted path of the setting, nil when none is left.
function M.missed_delete(edited, operations)
	for _, op in ipairs(operations) do
		local node = op.op == "delete" and op.section ~= M.META_SECTION and edited or nil
		for segment in op.section:gmatch("[^%.]+") do node = type(node) == "table" and node[segment] or nil end
		if type(node) == "table" and node[op.key] ~= nil then return op.section .. "." .. op.key end
	end
	return nil
end

--- Test seam: forgets the cached registry.
function M._reset_for_test()
	_registry = nil
end

return M
