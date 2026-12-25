--- _shared/tests/lua/menu_renderer/renderer_mut_b_parent_fixture.lua

--- ==============================================================================
--- MODULE: Renderer Parent Fixture
--- DESCRIPTION:
--- The reload and change capture owners both parent contracts share.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local with = Fixture.with

local function noop() end

--- A record carrying a metatable, which no captured source may.
--- @param fields table|nil
--- @return table
local function owned(fields) return setmetatable(fields or {}, {}) end

--- Binds a renderer whose decoder reads `box.root` again on every reload.
--- @param root table
--- @param texts table|nil
--- @return table renderer, table lines, table box
local function reloadable(root, texts)
	local lines, box = {}, { root = root }
	local renderer = assert(require("menu.engine.renderer").new({
		platform = "linux", manifest_path = function() return Fixture.SOURCE end,
		json_decode = function() return box.root end, i18n = Fixture.i18n(texts), logger = Fixture.logger(lines),
	}))
	return renderer, lines, box
end

--- The changes to a renderer and its manifest that end every capture.
--- @param renderer table
--- @param box table
--- @param key string The captured menu.
--- @param owners table Names of the captured renderer methods.
--- @return table changes Name to function.
local function capture_changes(renderer, box, key, owners)
	local changes = {
		["a metatable on the renderer"] = function() setmetatable(renderer, {}) end,
		["a reloaded manifest"] = function()
			box.root = with(box.root)
			renderer.invalidate_cache()
		end,
		["an unreadable manifest"] = function()
			box.root = nil
			renderer.invalidate_cache()
		end,
		["a replaced menu"] = function() box.root[key] = with(box.root[key]) end,
		["a changed entry"] = function() box.root[key][1].note = 1 end,
	}
	for _, name in ipairs(owners) do
		changes["a replaced " .. name] = function()
			local original = renderer[name]
			renderer[name] = function(...) return original(...) end
		end
	end
	return changes
end

--- Every name capture_changes() answers for the given owners.
--- @param owners table
--- @return table names
local function change_names(owners)
	local names = { "a metatable on the renderer", "a reloaded manifest", "an unreadable manifest", "a replaced menu", "a changed entry" }
	for _, name in ipairs(owners) do names[#names + 1] = "a replaced " .. name end
	return names
end

return {
	noop = noop,
	owned = owned,
	reloadable = reloadable,
	capture_changes = capture_changes,
	change_names = change_names,
}
