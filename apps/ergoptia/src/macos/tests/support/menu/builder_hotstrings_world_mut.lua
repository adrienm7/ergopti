--- tests/support/menu/builder_hotstrings_world_mut.lua

--- ==============================================================================
--- MODULE: Builder Hotstrings World
--- DESCRIPTION:
--- The Hotstrings fixture both builder suites drive.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOG = "builder: "

--- Gives the builder a hotstrings module whose category builder answers one row a call.
--- @param f table Fixture.
--- @param methods table|nil More module methods.
local function hotstrings(f, methods)
	f.filters = {}
	local module = { build_groups = function(ctx, only, counts)
		helpers.assert_true(rawequal(ctx, f.ctx) and rawequal(counts, f.counts))
		f.filters[#f.filters + 1] = only
		if f.groups then return f.groups(only) end
		local names = {}
		for name in pairs(only) do names[#names + 1] = name end
		table.sort(names)
		return { { label = "rows of " .. table.concat(names, "+") } }
	end }
	for name, method in pairs(methods or {}) do module[name] = method end
	f.mods.hotstrings = module
end

--- Builds the Hotstrings row and answers it with what the renderer was given.
local function build(f)
	local rows = f.rows_of("hotstrings")
	return rows[1], f.built.hotstrings_menu, #rows
end

return {
	LOG = LOG,
	hotstrings = hotstrings,
	build = build,
}
