--- tests/unit/menu/linux_menu_mut/test_menu_builder_part2_mut.lua

--- ==============================================================================
--- MODULE: Tray Root Assembly And Header Admission (Linux)
--- DESCRIPTION:
--- The tray root over a recording manifest renderer: which section builds which
--- declared row, what the header admits and at which read a withdrawn renderer
--- stops the build.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.menu_builder_mut_fixture")
local new_world = Fixture.new_world
local with_root = Fixture.with_root
local build = Fixture.build
local FIELDS = Fixture.FIELDS

helpers.describe("tray root: a withdrawn renderer", function()
	helpers.it("stops at the very read during which the renderer changed (menu-mut)", function()
		local full = new_world()
		helpers.assert_true(#build(full) > 0)
		helpers.assert_eq(table.concat(full.trace, " "), "root array array root array array template"
			.. " root array array root array array root array array array factory current build:hotstrings current current separator"
			.. " current current build:quit current current build:debug current current root array array render"
			.. " current root array array")
		-- A check before one declared row is followed by that row, then by the
		-- check after it, which refuses: these reads run one step further.
		local ROW_AFTER_CHECK = { [19] = 1, [22] = 1, [25] = 1, [28] = 1 }
		for _, field in ipairs({ "top_level_separator_receiver", "render_rows", "get_array", "get_root" }) do
			for position = 1, #full.trace do
				local world = new_world()
				world.at, world.at_hook = position, function(w) w.facade[field] = function() end end
				local result = build(world)
				helpers.assert_eq(#result, 0, field .. " at " .. position)
				local last = position + (ROW_AFTER_CHECK[position] or 0)
				helpers.assert_eq(table.concat(world.trace, " "), table.concat(full.trace, " ", 1, last),
					field .. " withdrawn during read " .. position)
			end
		end
	end)

	helpers.it("needs the header's template and command owners it loaded with (menu-mut)", function()
		for _, field in ipairs({ "template_rows", "command_row" }) do
			local world = new_world()
			with_root(world, function(Builder)
				world.facade[field] = function() error("a replacement must not run") end
				helpers.assert_eq(#Builder.build({}), 0, field)
				helpers.assert_eq(#world.trace, 0, field)
			end)
		end
		for _, field in ipairs(FIELDS) do
			local world = new_world()
			world.facade[field] = nil
			helpers.assert_eq(#build(world), 0, "loaded without " .. field)
			helpers.assert_eq(#world.trace, 0, field)
		end
	end)

	helpers.it("asks no section once the renderer was withdrawn before the build (menu-mut)", function()
		for _, field in ipairs({ "top_level_separator_receiver", "render_rows", "get_array", "get_root" }) do
			local world = new_world()
			with_root(world, function(Builder)
				world.facade[field] = function() end
				helpers.assert_eq(#Builder.build({}), 0, field)
				helpers.assert_eq(world.status_asked, nil, field)
			end)
		end
	end)

	helpers.it("builds nothing without a manifest renderer at all (menu-mut)", function()
		for _, broken in ipairs({ false, "not a table" }) do
			local world = new_world()
			world.facade = nil
			local preload = package.preload["menu.engine.manifest_menu"]
			package.preload["menu.engine.manifest_menu"] = function()
				if broken == false then error("no shared tree") end
				return broken
			end
			local ok, result = pcall(build, world)
			package.preload["menu.engine.manifest_menu"] = preload
			helpers.assert_true(ok, tostring(result))
			helpers.assert_eq(#result, 0)
		end
	end)
end)
