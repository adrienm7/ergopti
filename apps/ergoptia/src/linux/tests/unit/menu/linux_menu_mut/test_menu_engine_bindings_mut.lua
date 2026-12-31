--- tests/unit/menu/linux_menu_mut/test_menu_engine_bindings_mut.lua

--- ==============================================================================
--- MODULE: Menu Engine Bindings (Linux)
--- DESCRIPTION:
--- Exact arguments each Linux menu engine binding hands to its shared owner:
--- the manifest renderer, the features manifest reader, the native
--- presentation receiver and the row icon paths.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")
local Fixture = require("tests.support.menu.menu_engine_bindings_mut_fixture")
local DRIVER = Fixture.DRIVER
local SHARED = Fixture.SHARED
local bind_renderer = Fixture.bind_renderer

helpers.describe("menu engine bindings: manifest renderer", function()
	helpers.it("binds the shared renderer for linux with this driver's ports (menu-mut)", function()
		local instance, seen, lines = bind_renderer()
		helpers.assert_true(rawequal(instance, seen.instance))
		helpers.assert_eq(seen.opts.platform, "linux")
		helpers.assert_eq(seen.opts.manifest_path(), SHARED .. "/menu/_generated/menu_manifest.json")
		helpers.assert_true(rawequal(seen.opts.json_decode, require("core.text.engine.json").decode))
		helpers.assert_true(rawequal(seen.opts.i18n, require("core.i18n.engine.i18n")))
		helpers.assert_eq(type(seen.opts.logger.error), "function")
		helpers.assert_eq(#lines, 0)
	end)

	helpers.it("logs the reason and returns nothing when the renderer refuses (menu-mut)", function()
		local instance, _, lines = bind_renderer("no manifest")
		-- require() itself answers true for a module that returned nil.
		helpers.assert_true(type(instance) ~= "table", "no renderer is handed out")
		helpers.assert_eq(#lines, 1)
		helpers.assert_eq(lines[1], "error|manifest_menu|Could not bind the shared menu renderer (no manifest)"
			.. " — manifest rows will not render.")
	end)

	helpers.it("greys a command only when a window component was recorded missing (menu-mut)", function()
		local _, seen = bind_renderer()
		local missing, asked = nil, {}
		doubles.with_modules({
			["core.ui.engine.gui_stack"] = { recorded_windows_missing = function() return missing end },
			["core.ui.ui.webview_manager"] = { command_unavailable_reason = function(id)
				asked[#asked + 1] = id
				return "needs WebKit"
			end },
		}, function()
			helpers.assert_eq(seen.opts.command_unavailable("keyboard_map"), nil)
			helpers.assert_eq(#asked, 0, "nothing is asked while every window component is there")
			missing = { "webkit" }
			helpers.assert_eq(seen.opts.command_unavailable("keyboard_map"), "needs WebKit")
		end)
		helpers.assert_eq(table.concat(asked, ","), "keyboard_map")
	end)
end)


helpers.describe("menu engine bindings: features reader, presentation and icons", function()
	helpers.it("reads this driver's generated features manifest (menu-mut)", function()
		local seen
		local logger = doubles.logger()
		local reader = { id = "reader" }
		local result = doubles.with_modules({
			["core.logger.engine.shim"] = logger,
			["menu.engine.manifest_reader_core"] = { new = function(opts) seen = opts; return reader end },
		}, function() return helpers.fresh_module("menu.engine.manifest_reader") end)
		helpers.assert_true(rawequal(result, reader))
		helpers.assert_true(rawequal(seen.logger, logger))
		helpers.assert_eq(seen.log, "menu.engine.manifest_reader")
		helpers.assert_eq(seen.manifest_path, DRIVER .. "/_generated/features_manifest.lua")
	end)

	helpers.it("names the linux platform and its translation owners to the receiver (menu-mut)", function()
		local seen
		local receipt = { id = "receiver" }
		local result = doubles.with_modules({
			["menu.engine.native_presentation_core"] = { receiver = function(opts) seen = opts; return receipt end },
		}, function() return helpers.fresh_module("menu.engine.native_presentation") end)
		helpers.assert_true(rawequal(result, receipt))
		helpers.assert_eq(seen.platform, "linux")
		helpers.assert_eq(seen.name, "menu.engine.native_presentation")
		local names = { i18n = "core.i18n.engine.i18n", locale = "core.i18n.engine.locale", core = "core.i18n.engine.core" }
		for field, name in pairs(names) do
			helpers.assert_eq(seen[field].name, name, field)
			helpers.assert_true(rawequal(seen[field].module, require(name)), field .. " carries the live module")
		end
	end)

	helpers.it("answers the generated picture of a flag and of an app (menu-mut)", function()
		local Icons = helpers.fresh_module("menu.engine.row_icons")
		helpers.assert_eq(Icons.flag("fr"), SHARED .. "/menu/_generated/row_icons/flags/fr.png")
		helpers.assert_eq(Icons.app("app-cloner"), SHARED .. "/menu/_generated/row_icons/apps/app-cloner.png")
		for _, path in ipairs({ Icons.flag("fr"), Icons.app("app-cloner") }) do
			local handle = io.open(path, "rb")
			helpers.assert_true(handle ~= nil, path .. " is shipped")
			handle:close()
		end
	end)
end)
