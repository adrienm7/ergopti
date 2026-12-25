--- tests/unit/apps/test_apps_menu_discovery_mutation.lua

--- ==============================================================================
--- MODULE: Applications Discovery Guards
--- DESCRIPTION:
--- Bundle discovery, names, caching and scan failures of apps/ui/menu/apps.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.apps_menu_mutation_fixture")

local with_menu, bundles, messages = Fixture.with_menu, Fixture.bundles, Fixture.messages
local rows_of, APPS = Fixture.rows_of, Fixture.APPS

local function listing_cases()
	helpers.it("lists sorted bundles with their display names and descriptions", function()
		with_menu(function(menu, world, ctx)
			bundles(world, ".", "..", "b.app", "notes.txt", "a.app", ".app", "c.app", "d.app", "e.app", "f.app")
			world.plists[APPS .. "/a.app"] = { CFBundleDisplayName = "App Cloner", CFBundleName = "ignored" }
			world.plists[APPS .. "/b.app"] = { CFBundleDisplayName = "", CFBundleName = "Encryptor" }
			world.plists[APPS .. "/c.app"] = { CFBundleDisplayName = 4, CFBundleName = "" }
			world.plists[APPS .. "/d.app"] = { CFBundleName = 7 }
			world.plists[APPS .. "/e.app"] = "not a table"
			world.plists[APPS .. "/f.app"] = { CFBundleName = "Named" }
			local labels = {}
			for _, row in ipairs(rows_of(menu, world, ctx)) do labels[#labels + 1] = row.label end
			helpers.assert_eq(labels, { "App Cloner — t:menu.apps.clone_desc", "Encryptor — t:menu.apps.encrypt_desc",
				"c", "d", "e", "Named" })
			helpers.assert_eq(messages(world, "trace")[2], "Scanning bundled app directory…")
			helpers.assert_eq(messages(world, "done")[1], "Found 6 bundled app(s).")
			helpers.assert_eq(world.stats, APPS)
		end)
	end)

	helpers.it("scans once until the cache is invalidated", function()
		with_menu(function(menu, world, ctx)
			bundles(world, "a.app")
			menu.prime(ctx)
			helpers.assert_eq(#messages(world, "done"), 1)
			local scans = #world.scans
			rows_of(menu, world, ctx)
			helpers.assert_eq(#world.scans, scans)
			menu._invalidate_apps_cache()
			rows_of(menu, world, ctx)
			helpers.assert_true(#world.scans > scans)
		end)
	end)

	helpers.it("swallows a priming failure", function()
		with_menu(function(menu, world, ctx)
			package.loaded["core.fs.engine.dir"].try_entries_quiet = function() error("scan broke") end
			helpers.assert_eq(menu.prime(ctx), nil)
		end)
	end)
end

local function folder_resolution_cases()
	helpers.it("falls back to the Hammerspoon config folder", function()
		local cases = {
			{ ctx = nil },
			{ ctx = {} },
			{ ctx = { base_dir = "" }, attributes = { ["/apps"] = { mode = "directory" } } },
			{ ctx = { base_dir = 3 } },
			{ ctx = { base_dir = "/nope/" } },
			{ ctx = { base_dir = "/file/" }, attributes = { ["/file/apps"] = { mode = "file" } } },
			{ ctx = { base_dir = "/drv/" }, raise = true },
		}
		for _, case in ipairs(cases) do
			with_menu(function(menu, world)
				world.dirs["/conf/apps"] = { "x.app" }
				world.template = {}
				for path, value in pairs(case.attributes or {}) do world.attributes[path] = value end
				world.attributes_raise = case.raise
				menu.prime(case.ctx)
				helpers.assert_eq(world.scans[1], "/conf/apps")
			end)
		end
	end)

	helpers.it("warns and lists nothing when no folder can be resolved", function()
		for _, configdir in ipairs({ "", false }) do
			with_menu(function(menu, world)
				_G.hs.configdir = configdir or nil
				world.template = { { label = "none" } }
				helpers.assert_eq(menu.build(nil).submenu.provided, { { label = "none" } })
				helpers.assert_eq(messages(world, "warn"), { "Could not resolve apps/ directory path." })
				helpers.assert_eq(world.scans, {})
			end)
		end
	end)

	helpers.it("warns once per failing scan category and rescans", function()
		with_menu(function(menu, world, ctx)
			world.template = {}
			world.dirs[APPS] = "partial"
			menu.build(ctx)
			menu.build(ctx)
			helpers.assert_eq(messages(world, "warn"),
				{ "Bundled app directory scan failed (details withheld; repeats suppressed)." })
			helpers.assert_eq(#world.scans, 2, "a failed scan is not cached")
			world.dirs[APPS] = {}
			menu.build(ctx)
			menu._invalidate_apps_cache()
			world.dirs[APPS] = nil
			menu.build(ctx)
			helpers.assert_eq(#messages(world, "warn"), 2, "a recovered scan reports the next failure")
		end)
	end)

	helpers.it("treats a non-table listing as a failure", function()
		with_menu(function(menu, world, ctx)
			world.template = {}
			package.loaded["core.fs.engine.dir"].try_entries_quiet = function() return "x", true end
			menu.build(ctx)
			helpers.assert_eq(#messages(world, "warn"), 1)
		end)
	end)
end

helpers.describe("applications discovery", function()
	listing_cases()
	folder_resolution_cases()
end)
