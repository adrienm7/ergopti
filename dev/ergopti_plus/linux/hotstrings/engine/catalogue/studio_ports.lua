--- hotstrings/engine/catalogue/studio_ports.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings Ports (Linux)
--- DESCRIPTION:
--- Wires the shared Studio hotstrings read (_shared/hotstrings/engine/
--- studio_hotstrings.lua) to the daemon's own state: the catalogue manager's
--- effective section gates and the personal files it loaded (config.lua), the
--- shared TOML reader it loads them with, the end characters and the cascade
--- bound (word_reset.lua). The layout editor window (layouts/ui/layout_manager/
--- bridge.lua) answers the page's studio_hotstrings with it.
---
--- FEATURES & RATIONALE:
--- 1. The engine's answer, not a second reading of config.toml: a section
---    counts when config.is_section_enabled says so, the gate the loader filters on.
--- 2. Personal sources as the hotstrings scope names them: the « personal »
---    category and each additional personal file (hotstrings/engine/catalogue/scope.lua).
--- ==============================================================================

local M = {}

local FileHead = require("core.fs.engine.file_head")
local SharedPaths = require("core.fs.engine.paths")
local StudioHotstrings = require("hotstrings.engine.studio_hotstrings")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")
local PERSONAL_CATEGORY = require("hotstrings.engine.catalogue.files").PERSONAL_CATEGORY




-- ===================================
-- ===================================
-- ======= 1/ Ports ==================
-- ===================================
-- ===================================

--- The ports of the shared read over the daemon's modules.
--- @param deps table|nil Test seam: config, reader, terminators, word_reset.
--- @return table ports
function M.ports(deps)
	deps = deps or {}
	local config = deps.config or require("hotstrings.engine.catalogue.config")
	local reader = deps.reader or require("core.text.engine.toml.reader")
	local terminators = deps.terminators or require("layouts.engine.layers.terminators")
	local word_reset = deps.word_reset or require("hotstrings.engine.word_reset")
	return {
		read_shared = function(relative)
			local path = SharedPaths.shared(relative)
			return FileHead.read(path), path
		end,
		section_enabled = function(group, section) return config.is_section_enabled(group, section) == true end,
		personal_sources = function()
			local sources = {}
			for id, category in pairs(config.get_categories()) do
				if (id == PERSONAL_CATEGORY or PersonalFiles.components(id) ~= nil)
					and type(category) == "table" and type(category.path) == "string" then
					sources[#sources + 1] = { group = id, path = category.path }
				end
			end
			-- One order whatever the table's: the page caches by the list.
			table.sort(sources, function(left, right) return left.group < right.group end)
			return sources
		end,
		-- Every source here is personal: a damaged line costs only itself.
		parse = function(path)
			local document, committed = reader.parse(path)
			if committed ~= false then return document, committed end
			local _, readable, found = require("hotstrings.engine.catalogue.damaged_files").registered(path, nil)
			return readable, found
		end,
		terminators = {
			defs = function() return terminators.get_terminator_defs() end,
			enabled = function(key) return terminators.is_terminator_enabled(key) end,
			consume = function(key) return terminators.is_terminator_consume(key) end,
		},
		cascade_max_arrows = function() return word_reset.cascade_max_arrows() end,
	}
end

--- Reads the user's hotstrings for the Studio page.
--- @param sections any The catalogue's section ids the page sent.
--- @param on_done function on_done(true, answer) or on_done(false, code, detail).
--- @param deps table|nil Test seam, as M.ports.
function M.read(sections, on_done, deps)
	on_done(StudioHotstrings.read(sections, M.ports(deps)))
end

return M
