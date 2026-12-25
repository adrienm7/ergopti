--- tests/support/menu/menu_profile_editor_request_mut_fixture.lua

--- ==============================================================================
--- MODULE: Profile Editor Request Admission (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu profile editor request mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

--- A registry owner, preferences and paths that agree with one another.
--- @return table world
local function fixture()
	local world = { saved = {}, selected = {}, deleted = {}, listed = {}, root = "/c/config.toml",
		revision = 7, current = true, generation = 7 }
	local owner = {
		list_user = function(force) world.listed[#world.listed + 1] = force; return {} end,
		configuration_snapshot = function() return { source = { status = "ok", content = "body" } } end,
		save_user_profile = function(...) world.saved[#world.saved + 1] = { n = select("#", ...), ... }; return true end,
		set = function(...) world.selected[#world.selected + 1] = { n = select("#", ...), ... }; return true end,
		delete_user_profile = function(...) world.deleted[#world.deleted + 1] = { n = select("#", ...), ... }; return true end,
	}
	local prefs = {
		get_many = function(keys)
			world.keys = keys
			return {}, { status = "ok", content = "body" }, world.revision
		end,
		generation = function() return world.generation end,
		is_current_revision = function(revision) return world.current and revision == world.revision end,
		set_many = function() return true end,
	}
	local paths = { config = function(name)
		world.config_name = name
		world.config_reads = (world.config_reads or 0) + 1
		return name == "config.toml" and world.root or "/elsewhere/" .. world.config_reads
	end }
	world.owner, world.prefs, world.paths = owner, prefs, paths
	return world
end

--- Captures the four ports over one world, and runs the body with them.
local function capture(world, body)
	doubles.with_modules({
		["ai.engine.preferences"] = world.prefs,
		["settings.engine.paths"] = world.paths,
		["ai.engine.settings.profile_settings"] = world.owner,
	}, function()
		local Request = helpers.fresh_module("menu.ui.transactions.profile_editor_request")
		body(Request.capture(world.owner))
	end)
end

--- How many results capture answered, to tell a refusal from four ports.
local function admitted(world)
	local out
	capture(world, function(...) out = { ... } end)
	return out[1] ~= nil and type(out[1]) == "function", out
end

local M = {}
M.fixture = fixture
M.capture = capture
M.admitted = admitted

return M
