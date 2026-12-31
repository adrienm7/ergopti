--- tests/unit/settings/ui/test_log_tags_mutation.lua

--- ==============================================================================
--- MODULE: Settings Windows And Menus Log Tags
--- DESCRIPTION:
--- Each settings window and submenu logs under its own tag, and a catalogue
--- without any locale still builds its submenu.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_modules = require("tests.support.onboarding_bridge_mutation_fixture").with_modules

--- A logger recording the tag of every line.
--- @return table logger, table tags
local function tagged()
	local logger, tags = {}, {}
	for _, level in ipairs({ "start", "success", "info", "error", "warn", "debug" }) do
		logger[level] = function(tag) tags[#tags + 1] = tag end
	end
	return logger, tags
end

--- A renderer admitting the declared Configuration parent.
--- @return table renderer, table seen
local function renderer()
	local seen = {}
	local root = { top_level = { { id = "configuration", type = "group", i18n = "t", rows = {} } },
		configuration_menu = { { id = "row" } } }
	return {
		get_root = function() return root end,
		build = function(_, _, _, _, context) seen.context = context; return {} end,
		template_rows = function(_, _, _, children) return children.locales() end,
		render_rows = function(rows) return rows end,
		group_row = function(_, _, rows) return { submenu = rows } end,
	}, seen
end

--- Builds the language submenu over a catalogue (false: none loads).
local function build_language(catalogue, logger)
	local name = "core.i18n.engine.i18n"
	local preload, loaded, result = package.preload[name], package.loaded[name], nil
	with_modules({ ["menu.engine.manifest_menu"] = (renderer()), ["core.logger.engine.shim"] = logger }, function()
		local Language = helpers.fresh_module("settings.ui.menu.language")
		package.loaded[name] = catalogue or nil
		package.preload[name] = function() error("no catalogue") end
		result = Language.build({})
	end)
	package.preload[name], package.loaded[name] = preload, loaded
	return result
end

helpers.describe("settings log tags", function()
	helpers.it("tags the cleanup window's lines", function()
		local logger, tags = tagged()
		with_modules({ ["core.logger.engine.shim"] = logger,
			["core.ui.ui.webview_manager"] = { show = function() return false end },
			["settings.engine.migration.cleanup_session"] = { new = function() return { close = function() end } end },
		}, function()
			helpers.assert_eq(helpers.fresh_module("settings.ui.cleanup").open({}), false)
		end)
		helpers.assert_eq(tags, { "config_cleanup", "config_cleanup" })
	end)

	helpers.it("tags the Configuration submenu's lines", function()
		local logger, tags = tagged()
		local manifest, seen = renderer()
		with_modules({ ["menu.engine.manifest_menu"] = manifest, ["core.logger.engine.shim"] = logger }, function()
			helpers.fresh_module("settings.ui.menu.configuration").build({})
			seen.context.commands[require("settings._generated.keys").COMMAND.SETUP_WIZARD]()
		end)
		helpers.assert_eq(tags, { "settings.ui.menu.configuration" })
	end)

	helpers.it("tags the language submenu's lines", function()
		local logger, tags = tagged()
		helpers.assert_eq(build_language(false, logger), nil)
		helpers.assert_eq(tags, { "settings.ui.menu.language" })
	end)

	helpers.it("builds an empty submenu from a catalogue without locales", function()
		local result = build_language({ get_locale = function() return "fr" end,
			list_locales = function() return {} end }, (tagged()))
		helpers.assert_eq(result, { submenu = {} })
	end)

	helpers.it("tags the folders editor's lines", function()
		local logger, tags = tagged()
		with_modules({ ["core.logger.engine.shim"] = logger }, function()
			helpers.fresh_module("settings.ui.paths_editor.bridge").on_message({ action = "other" }, { webview_manager = {} })
		end)
		-- A first load of a dependency may log before the bridge answers.
		helpers.assert_eq(tags[#tags], "bridge.hsPaths")
	end)
end)
