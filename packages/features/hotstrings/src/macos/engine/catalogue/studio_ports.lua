--- hotstrings/engine/catalogue/studio_ports.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings Ports (macOS)
--- DESCRIPTION:
--- Wires the shared Studio hotstrings read (_shared/hotstrings/engine/
--- studio_hotstrings.lua) to this driver's own state: the expander's group and
--- section gates, the personal files it loaded (personal_hotstrings.lua), the
--- shared TOML reader it loads them with, its end characters and its cascade
--- bound. The layout editor window (layouts/ui/layout_manager/init.lua) answers the
--- page's studio_hotstrings with it.
---
--- FEATURES & RATIONALE:
--- 1. The engine's answer, not a second reading of the configuration: a section
---    counts when its group and itself are on, as the registry gates expansion.
--- 2. An absent personal file is no personal hotstring; an unreadable one
---    refuses the read (studio_hotstrings.lua).
--- ==============================================================================

local M = {}

local FileHead = require("core.fs.engine.file_head")
local SharedPaths = require("core.fs.engine.paths")
local StudioHotstrings = require("hotstrings.engine.studio_hotstrings")




-- ===================================
-- ===================================
-- ======= 1/ Ports ==================
-- ===================================
-- ===================================

--- The ports of the shared read over this driver's modules.
--- @param deps table|nil Test seam: keymap, personal, paths, reader, exists.
--- @return table ports
function M.ports(deps)
	deps = deps or {}
	local keymap = deps.keymap or require("hotstrings.engine.expander")
	local personal = deps.personal or require("hotstrings.engine.catalogue.personal_hotstrings")
	local paths = deps.paths or require("settings.engine.paths")
	local reader = deps.reader or require("core.text.engine.toml.reader")
	local exists = deps.exists or function(path)
		return require("core.fs.adapters.file_system").path_status(path) ~= "absent"
	end
	return {
		read_shared = function(relative)
			local path = SharedPaths.shared(relative)
			return FileHead.read(path), path
		end,
		section_enabled = function(group, section)
			return keymap.is_group_enabled(group) == true and keymap.is_section_enabled(group, section) == true
		end,
		-- The main personal file (group « personal »), then each adopted personal file.
		personal_sources = function()
			local sources = {}
			local main = paths.get("PersonalTomlPath")
			if type(main) == "string" and exists(main) then
				sources[#sources + 1] = { group = keymap.PERSONAL_GROUP_NAME, path = main }
			end
			for _, record in ipairs(personal.adoptions()) do
				if type(record.owner) == "string" and type(record.path) == "string" then
					sources[#sources + 1] = { group = record.owner, path = record.path }
				end
			end
			return sources
		end,
		-- Every source here is personal: a damaged line costs only itself.
		parse = function(path)
			local document, committed = reader.parse(path)
			local whole = committed == true and document or nil
			local _, readable, found = require("hotstrings.engine.catalogue.readable_source").registered(path, whole)
			return readable, found
		end,
		terminators = {
			defs = function() return keymap.get_terminator_defs() end,
			enabled = function(key) return keymap.is_terminator_enabled(key) end,
			consume = function(key) return keymap.is_terminator_consume(key) end,
		},
		cascade_max_arrows = function() return keymap.get_cascade_max_arrows() end,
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
