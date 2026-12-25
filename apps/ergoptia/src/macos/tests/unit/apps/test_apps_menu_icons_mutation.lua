--- tests/unit/apps/test_apps_menu_icons_mutation.lua

--- ==============================================================================
--- MODULE: Applications Icon Guards
--- DESCRIPTION:
--- Icon lookup, sizing canvas ownership and release of apps/ui/menu/apps.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.apps_menu_mutation_fixture")

local with_menu, bundles, messages = Fixture.with_menu, Fixture.bundles, Fixture.messages
local rows_of, APPS = Fixture.rows_of, Fixture.APPS

local RES = APPS .. "/a.app/Contents/Resources"

--- Builds the single row of one bundle and returns its image.
local function icon_of(menu, world, ctx, images, plist, dirs)
	bundles(world, "a.app")
	world.images, world.plists[APPS .. "/a.app"] = images, plist
	for path, value in pairs(dirs or {}) do world.dirs[path] = value end
	return rows_of(menu, world, ctx)[1].image
end

local function icon_lookup_cases()
	helpers.it("sizes the custom SVG through one released 16 point canvas", function()
		with_menu(function(menu, world, ctx)
			helpers.assert_eq(icon_of(menu, world, ctx, { [RES .. "/AppIcon.svg"] = "svg" }), "sized:svg")
			local canvas = world.canvases[1]
			helpers.assert_eq(canvas.frame, { x = 0, y = 0, w = 16, h = 16 })
			helpers.assert_eq(canvas.elements, { { type = "image", image = "svg", frame = { x = 0, y = 0, w = 16, h = 16 },
				imageScaling = "scaleToFit" } })
			helpers.assert_eq(canvas.deleted, 1)
			helpers.assert_eq(#world.canvases, 1)
			helpers.assert_eq(world.loaded, { RES .. "/AppIcon.svg" })
		end)
	end)

	helpers.it("tries the declared icns, then any icns, in order", function()
		local cases = {
			{ images = { [RES .. "/Icon"] = "i" }, plist = { CFBundleIconFile = "Icon" }, image = "sized:i",
				loaded = { RES .. "/AppIcon.svg", RES .. "/Icon" } },
			{ images = { [RES .. "/AppIcon.svg"] = "raise", [RES .. "/Icon.icns"] = "j", [RES .. "/Icon"] = "raise" },
				plist = { CFBundleIconFile = "Icon" }, image = "sized:j",
				loaded = { RES .. "/AppIcon.svg", RES .. "/Icon", RES .. "/Icon.icns" } },
			{ images = { [RES .. "/a.icns"] = "a", [RES .. "/z.icns"] = "z" }, plist = { CFBundleIconFile = "" },
				dirs = { [RES] = { "z.icns", "readme", "a.icns" } }, image = "sized:a",
				loaded = { RES .. "/AppIcon.svg", RES .. "/a.icns" } },
			{ images = { [RES .. "/b.icns"] = "b" }, dirs = { [RES] = { "Assets.car", "b.icns", ".", ".." } },
				image = "sized:b", loaded = { RES .. "/AppIcon.svg", RES .. "/b.icns" } },
			{ images = {}, plist = { CFBundleIconFile = 3 }, dirs = { [RES] = { "a.icns" } }, image = nil,
				loaded = { RES .. "/AppIcon.svg", RES .. "/a.icns" } },
			{ images = { [RES .. "/a.icns"] = "raise" }, dirs = { [RES] = { "a.icns" } }, image = nil,
				loaded = { RES .. "/AppIcon.svg", RES .. "/a.icns" } },
			{ images = {}, dirs = { [RES] = {} }, image = nil, loaded = { RES .. "/AppIcon.svg" } },
		}
		for index, case in ipairs(cases) do
			with_menu(function(menu, world, ctx)
				helpers.assert_eq(icon_of(menu, world, ctx, case.images, case.plist, case.dirs), case.image, "case " .. index)
				helpers.assert_eq(world.loaded, case.loaded, "case " .. index)
				helpers.assert_eq(world.image_calls, #case.loaded, "case " .. index .. ": no extra lookup")
			end)
		end
	end)

	helpers.it("warns once about an unreadable resources folder under its own category", function()
		with_menu(function(menu, world, ctx)
			icon_of(menu, world, ctx, {})
			helpers.assert_eq(messages(world, "warn"),
				{ "Bundled app icon scan failed (details withheld; repeats suppressed)." })
		end)
	end)

	helpers.it("keeps the unsized image when no canvas renders it", function()
		local sources = {
			{ images = { [RES .. "/AppIcon.svg"] = "svg" }, image = "svg" },
			{ images = { [RES .. "/i"] = "declared" }, plist = { CFBundleIconFile = "i" }, image = "declared" },
			{ images = { [RES .. "/a.icns"] = "any" }, dirs = { [RES] = { "a.icns" } }, image = "any" },
		}
		for _, source in ipairs(sources) do
			for _, failure in ipairs({ "no_canvas", "render_raises", "delete_raises" }) do
				with_menu(function(menu, world, ctx)
					world[failure] = true
					helpers.assert_eq(icon_of(menu, world, ctx, source.images, source.plist, source.dirs), source.image,
						failure)
				end)
			end
		end
	end)
end

local function canvas_ownership_cases()
	helpers.it("retains a canvas that refuses deletion and allocates no successor", function()
		with_menu(function(menu, world, ctx)
			world.delete_raises = true
			bundles(world, "a.app", "b.app")
			world.images = { [RES .. "/AppIcon.svg"] = "svg", [APPS .. "/b.app/Contents/Resources/AppIcon.svg"] = "two" }
			local rows = rows_of(menu, world, ctx)
			helpers.assert_eq(rows[2].image, "two")
			helpers.assert_eq(#world.canvases, 1)
			helpers.assert_eq(messages(world, "warn")[1], "Application icon canvas cleanup failed; exact canvas retained.")
			world.delete_raises = false
			menu._invalidate_apps_cache()
			helpers.assert_eq(rows_of(menu, world, ctx)[1].image, "sized:svg")
			helpers.assert_eq(world.canvases[1].deleted, 1)
			helpers.assert_eq(#world.canvases, 3)
		end)
	end)

	helpers.it("releases a retained canvas on the next build even with cached bundles", function()
		with_menu(function(menu, world, ctx)
			world.delete_raises = true
			bundles(world, "a.app")
			world.images = { [RES .. "/AppIcon.svg"] = "svg" }
			menu.build(ctx)
			world.delete_raises = false
			menu.build(ctx)
			helpers.assert_eq(world.canvases[1].deleted, 1)
		end)
	end)

	helpers.it("never touches a canvas that is still rendering", function()
		with_menu(function(menu, world, ctx)
			bundles(world, "a.app")
			world.images = { [RES .. "/AppIcon.svg"] = "svg" }
			local nested = 0
			world.on_render = function()
				nested = nested + 1
				if nested > 1 then return end
				menu.build(ctx)
			end
			menu.prime(ctx)
			helpers.assert_eq(#world.canvases, 1)
			helpers.assert_eq(world.canvases[1].deleted, 1)
		end)
	end)

	helpers.it("never nests a canvas inside a canvas deletion", function()
		with_menu(function(menu, world, ctx)
			bundles(world, "a.app")
			world.images = { [RES .. "/AppIcon.svg"] = "svg" }
			local nested = 0
			world.on_delete = function()
				if nested > 0 then return end
				nested = nested + 1
				menu._invalidate_apps_cache()
				menu.prime(ctx)
			end
			menu.prime(ctx)
			helpers.assert_eq(#world.canvases, 1)
			helpers.assert_eq(world.canvases[1].deleted, 1)
		end)
	end)
end

helpers.describe("applications icons", function()
	icon_lookup_cases()
	canvas_ownership_cases()
end)
