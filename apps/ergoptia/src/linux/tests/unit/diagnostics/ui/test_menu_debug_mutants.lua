--- tests/unit/diagnostics/ui/test_menu_debug_mutants.lua

--- ==============================================================================
--- MODULE: Debug Submenu Admission (Linux)
--- DESCRIPTION:
--- A Debug row declared for Linux alone is drawn, a renderer whose module
--- failed to load is never used, and refusals are logged under the menu's tag.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")
local Tagged = require("tests.support.diagnostics.tagged_logger")

local MENU = "diagnostics.ui.menu_debug"
local RENDERER = "menu.engine.manifest_menu"

--- A renderer whose Debug parent is declared for `platforms`.
local function renderer(platforms)
	local root = {
		top_level = { { id = "debug", type = "group", i18n = "menu.debug", rows = {}, platforms = platforms } },
		debug_menu = {},
	}
	local seen = {}
	return {
		get_root = function() return root end,
		build = function(_, _, _, _, context)
			seen.context = context
			return {}
		end,
		group_row = function() return "the-row" end,
	}, seen
end

local function with_menu(manifest, body)
	local logger, lines = Tagged.new()
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		[RENDERER] = manifest,
		["menu.engine.manifest_reader"] = { find_entry_by_path = function() return {} end },
	}, { MENU }, function() body(require(MENU), lines) end)
end

helpers.describe("debug submenu admission", function()
	helpers.it("draws a parent declared for Linux alone", function()
		with_menu((renderer({ "linux" })), function(Menu)
			helpers.assert_eq(Menu.build({}), "the-row")
		end)
	end)

	helpers.it("never uses what a renderer that failed to load raised", function()
		local raised = renderer(nil)
		local saved = package.preload[RENDERER]
		package.preload[RENDERER] = function() error(raised, 0) end
		local ok, err = pcall(function()
			Doubles.with({}, { RENDERER, MENU }, function()
				helpers.assert_nil(require(MENU).build({}))
			end)
		end)
		package.preload[RENDERER] = saved
		if not ok then error(err, 0) end
	end)

	helpers.it("logs a row without its callback under the menu's tag", function()
		local manifest, seen = renderer(nil)
		with_menu(manifest, function(Menu, lines)
			Menu.build({})
			seen.context.commands[require("settings._generated.keys").COMMAND.OPEN_LOGS]()
			helpers.assert_eq(lines, { "error|" .. MENU .. "|Debug menu: ctx.on_open_logs is absent — the row does nothing." })
		end)
	end)
end)
