--- tests/unit/apps/test_apps_menu_declaration_mutation.lua

--- ==============================================================================
--- MODULE: Applications Menu Declaration Guards
--- DESCRIPTION:
--- Declaration admission of apps/ui/menu/apps.lua over recording ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.apps_menu_mutation_fixture")

local with_menu, bundles, messages = Fixture.with_menu, Fixture.bundles, Fixture.messages
local rows_of, declaration, SCOPE = Fixture.rows_of, Fixture.declaration, Fixture.SCOPE

local function admission_cases()
	helpers.it("publishes the declared group with its rows", function()
		with_menu(function(menu, world, ctx)
			bundles(world, "Zed.app", "Alpha.app")
			local parent = menu.build(ctx)
			helpers.assert_eq(parent.title, "apps")
			helpers.assert_eq(#parent.submenu.provided, 2)
			local build = world.builds[1]
			helpers.assert_eq({ build[1], build[2], build[3], build[4] }, { "apps_menu", "Apps" })
			helpers.assert_true(build[5] == ctx)
			helpers.assert_eq(build.n, 6)
			local preflight, final = world.group_rows[1], world.group_rows[2]
			helpers.assert_eq({ preflight[1], preflight[2], preflight[3], preflight[4] },
				{ "top_level", "apps", {}, {} })
			helpers.assert_true(final[3] == parent.submenu)
			helpers.assert_eq({ final[1], final[2], final[4] }, { "top_level", "apps", {} })
			helpers.assert_eq(messages(world, "done")[2], "Applications submenu built (0 item(s)).")
			helpers.assert_eq(world.lines[1], { "trace", SCOPE, "Building applications submenu…" })
			helpers.assert_eq(messages(world, "trace")[1], "Building applications submenu…")
		end)
	end)

	helpers.it("counts the rendered array", function()
		with_menu(function(menu, world, ctx)
			world.build = function() return { "a", "b" } end
			menu.build(ctx)
			helpers.assert_eq(messages(world, "done")[2], "Applications submenu built (2 item(s)).")
		end)
	end)

	helpers.it("admits shared and cyclic plain containers", function()
		with_menu(function(menu, world, ctx)
			world.root.apps_menu[1].self = world.root.apps_menu
			world.root.apps_empty_rows.again = world.root.apps_menu[1]
			helpers.assert_true(menu.build(ctx) ~= nil)
		end)
	end)

	helpers.it("refuses an inadmissible declaration before touching discovery", function()
		local cases = {
			function(w) w.manifest.get_root = 1 end,
			function(w) w.manifest.group_row = nil end,
			function(w) w.manifest.build = nil end,
			function(w) w.root = "x" end,
			function(w) w.root = setmetatable(w.root, {}) end,
			function(w) w.root.top_level = nil end,
			function(w) w.root.apps_menu = "x" end,
			function(w) w.root.apps_empty_rows = nil end,
			function(w) w.root.apps_menu = setmetatable({}, {}) end,
			function(w) w.root.apps_menu[1].nested = setmetatable({}, {}) end,
			function(w) w.root.apps_empty_rows[true] = 1 end,
			function(w) w.root.apps_menu[1][{}] = 1 end,
			function(w) w.root.top_level = { { id = "other" } } end,
			function(w) w.root.top_level[3] = { id = "apps", type = "group", i18n = "menu.apps.title" } end,
			function(w) w.root.top_level[2].type = "row" end,
			function(w) w.root.top_level[2].i18n = "menu.other" end,
			function(w) w.group_row = function() return nil end end,
		}
		for index, mutate in ipairs(cases) do
			with_menu(function(menu, world, ctx)
				mutate(world)
				helpers.assert_eq(menu.build(ctx), nil, "case " .. index)
				helpers.assert_eq(world.scans, {}, "case " .. index)
				helpers.assert_eq(world.lines, {}, "case " .. index)
			end)
		end
	end)

	helpers.it("ignores non-table entries of the top level", function()
		with_menu(function(menu, world, ctx)
			world.root.top_level[3] = "apps"
			helpers.assert_true(menu.build(ctx) ~= nil)
		end)
	end)
end

local function publication_cases()
	helpers.it("publishes nothing when the declaration changes during the build", function()
		local changes = {
			function(w) w.manifest.get_root = function() return w.root end end,
			function(w) w.manifest.group_row = function() return {} end end,
			function(w) w.manifest.build = function() return {} end end,
			function(w) w.root = declaration() end,
			function(w) setmetatable(w.root, {}) end,
			function(w) w.root.top_level = { w.root.top_level[1], w.root.top_level[2] } end,
			function(w) w.root.apps_menu = {} end,
			function(w) w.root.apps_empty_rows = {} end,
			function(w) setmetatable(w.root.apps_menu[1], {}) end,
			function(w) w.root.apps_menu[1].id = "changed" end,
			function(w) w.root.apps_menu[1].added = true end,
			function(w) w.root.apps_menu[1].type = nil end,
		}
		for index, change in ipairs(changes) do
			with_menu(function(menu, world, ctx)
				world.build = function()
					change(world)
					return {}
				end
				helpers.assert_eq(menu.build(ctx), nil, "case " .. index)
				helpers.assert_eq(#world.group_rows, 1, "case " .. index .. ": no parent row")
			end)
		end
	end)

	helpers.it("refuses a non-table rendering or a refused parent row", function()
		with_menu(function(menu, world, ctx)
			world.build = function() return "x" end
			helpers.assert_eq(menu.build(ctx), nil)
			helpers.assert_eq(#world.group_rows, 1)
		end)
		with_menu(function(menu, world, ctx)
			world.group_row = function(_, _, rows) if rows.provided then return nil end return {} end
			helpers.assert_eq(menu.build(ctx), nil)
			helpers.assert_eq(messages(world, "done"), { "Found 0 bundled app(s)." },
				"a refused parent is never reported as built")
		end)
	end)

	helpers.it("rechecks after the parent row and after its own log", function()
		with_menu(function(menu, world, ctx)
			world.group_row = function(_, _, rows)
				if rows.provided then world.root.apps_menu[1].id = "late" end
				return {}
			end
			helpers.assert_eq(menu.build(ctx), nil)
			helpers.assert_eq(#messages(world, "done"), 1, "only discovery reported done")
		end)
		with_menu(function(menu, world, ctx)
			world.on_log = function(level)
				if level == "done" and #world.builds == 1 then world.root.apps_menu[1].id = "later" end
			end
			helpers.assert_eq(menu.build(ctx), nil)
		end)
	end)

	helpers.it("shows the declared empty rows when nothing is installed", function()
		with_menu(function(menu, world, ctx)
			world.template = { { label = "none" } }
			helpers.assert_eq(rows_of(menu, world, ctx), { { label = "none" } })
			helpers.assert_eq(world.templates, { "apps_empty_rows" })
		end)
		with_menu(function(menu, world, ctx)
			world.template = nil
			helpers.assert_eq(menu.build(ctx), nil)
			helpers.assert_eq(world.builds, {})
		end)
	end)
end

helpers.describe("applications menu declaration", function()
	admission_cases()
	publication_cases()
end)
