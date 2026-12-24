--- core/i18n/engine/locale.lua

--- ==============================================================================
--- MODULE: Locale (macOS)
--- DESCRIPTION:
--- Thin wrapper around _shared/core/i18n/engine/core.lua. Injects macOS-specific
--- dependencies (JsonCodec.decode, Paths.shared, Logger) and re-exports the
--- shared surface. All locale logic lives in the shared module — this file
--- only wires the platform layer.
---
--- FEATURES & RATIONALE:
--- 1. Shared source: the same JSON files are consumed by all 3 drivers.
--- 2. Lazy load: the first successful read is cached; transient failures retry.
--- 3. ★ substitution: the trigger-character placeholder is replaced at
---    call time so the correct character is used even after rebinding.
--- ==============================================================================

local M = {}

local JsonCodec = require("core.fs.adapters.json_codec")
local Logger  = require("core.logger.engine.logger")
local Paths   = require("core.fs.engine.paths")
local FileHead = require("core.fs.engine.file_head")

-- Always start from a clean locale.core — tests may have left mock state
-- in the module cache (Core.init is idempotent and won't overwrite it).
package.loaded["core.i18n.engine.core"] = nil
local Core    = require("core.i18n.engine.core")

-- Wire the shared module at require-time so callers never call init().
Core.init({
	read_file = FileHead.read,
	json_decode = JsonCodec.decode,
	resolve_locale_path = function(code)
		local path = Paths.shared("core/i18n/data/locales/" .. code .. ".json")
		if path and path ~= "" then
			-- Verify the file exists — fail-fast if not found
			local f = io.open(path, "r")
			if f then f:close(); return path end
		end
		Logger.error("locale", "locale_path('%s'): file not found.", code)
		return ""
	end,
	log_debug = function(section, fmt, ...) Logger.debug(section, fmt, ...) end,
	log_warn  = function(section, fmt, ...) Logger.warn(section, fmt, ...) end,
	log_error = function(section, fmt, ...) Logger.error(section, fmt, ...) end,
})

-- Re-export the shared surface.
function M.get(key)                  return Core.get(key) end
function M.has(key)                  return Core.has(key) end
function M.set_display_provider(fn)  Core.set_display_provider(fn) end
function M.set_locale(code)          Core.set_locale(code) end
function M.missing(key)              return Core.missing(key) end
function M.current_locale()          return Core.current_locale() end
function M.all()                     return Core.all() end
function M.catalogue()               return Core.catalogue() end

return M
