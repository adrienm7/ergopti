--- tests/unit/settings/ui/test_configuration_menu_mutation.lua

--- ==============================================================================
--- MODULE: Configuration Submenu Behaviour
--- DESCRIPTION:
--- Pins the admission of the declared Configuration parent and what every row
--- of the submenu does, over a recording renderer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings._generated.keys")
local COMMAND = Keys.COMMAND





-- ===========================
-- ===========================
-- ======= 1/ Fixtures =======
-- ===========================
-- ===========================

local FONT, SPACING = "core.ui.engine.webview.reading_font", "core.ui.engine.webview.reading_spacing"

local function manifest()
	return {
		top_level = { { id = "other" }, { id = "configuration", type = "group", i18n = "menu.configuration.title",
			rows = {}, platforms = { "linux" } } },
		configuration_menu = { { id = "row" } },
	}
end

--- Builds the Configuration submenu over recording doubles and hands the
--- captured render context to `body`, with every lazy dependency still stubbed.
--- @param options table { ctx, on_build, rows, root, renderer, stubs }.
--- @param body function|nil Receives (outcome).
--- @return table outcome
local function with_menu(options, body)
	local outcome = { errors = {}, infos = {}, dialogs = {}, builds = {}, groups = {}, root = options.root or manifest() }
	local renderer = options.renderer
	if renderer == nil then
		renderer = {
			get_root = function() return outcome.root end,
			build = function(key, category, handlers, builders, render_ctx)
				outcome.builds[#outcome.builds + 1] = { key, category, handlers, builders }
				outcome.render_ctx = render_ctx
				if options.on_build then options.on_build(outcome.root) end
				return options.rows or { { title = "row" } }
			end,
			group_row = function(manifest_key, row_id, rows, getters)
				outcome.groups[#outcome.groups + 1] = { manifest_key, row_id, rows, getters }
				return { label = "Configuration", submenu = rows }
			end,
		}
	end
	local function log(list)
		return function(_, message, ...) list[#list + 1] = string.format(message, ...) end
	end
	local Dialogs = require("menu.ui.builder.dialogs")
	local stubs = {
		["menu.engine.manifest_menu"] = renderer,
		["core.logger.engine.shim"] = { error = log(outcome.errors), info = log(outcome.infos),
			warn = function() end, debug = function() end, start = function() end, success = function() end },
		["menu.ui.builder.dialogs"] = { _fill = Dialogs._fill,
			show_error = function(message, title) outcome.dialogs[#outcome.dialogs + 1] = { message, title } end },
	}
	for name, value in pairs(options.stubs or {}) do stubs[name] = value end
	local saved, saved_safe = {}, i18n_safe
	for name, value in pairs(stubs) do
		saved[name] = { package.loaded[name] }
		package.loaded[name] = value
	end
	i18n_safe = function(key) return "T:" .. key .. (key == "dialog.unused_keys.failed" and " {1}!" or "") end
	local ok, err = pcall(function()
		local Configuration = helpers.fresh_module("settings.ui.menu.configuration")
		outcome.result = Configuration.build(options.ctx or {})
		if body then body(outcome) end
	end)
	i18n_safe = saved_safe
	for name, previous in pairs(saved) do package.loaded[name] = previous[1] end
	if not ok then error(err, 0) end
	return outcome
end





-- ============================
-- ============================
-- ======= 2/ Admission =======
-- ============================
-- ============================

helpers.describe("configuration submenu: admission (configuration-menu-mutation)", function()
	helpers.it("publishes the built rows under the declared parent", function()
		local rows = { { title = "a" } }
		local outcome = with_menu({ rows = rows })
		helpers.assert_eq(outcome.result.label, "Configuration")
		helpers.assert_true(outcome.result.submenu == rows)
		helpers.assert_eq(outcome.builds, { { "configuration_menu", "Configuration" } })
		helpers.assert_eq(outcome.groups[1][1], "top_level")
		helpers.assert_eq(outcome.groups[1][2], "configuration")
		helpers.assert_true(outcome.groups[1][4] == outcome.render_ctx.state_getters)
	end)

	helpers.it("builds nothing without a renderer or a visible declaration", function()
		local name = "menu.engine.manifest_menu"
		local saved_loaded, saved_preload = package.loaded[name], package.preload[name]
		package.loaded[name], package.preload[name] = nil, function() error("no renderer", 0) end
		local ok, absent = pcall(function()
			local Configuration = helpers.fresh_module("settings.ui.menu.configuration")
			return Configuration.build({})
		end)
		package.loaded[name], package.preload[name] = saved_loaded, saved_preload
		helpers.assert_eq(ok, true)
		helpers.assert_eq(absent, nil)
		helpers.assert_eq(with_menu({ renderer = true }).result, nil)
		local elsewhere = manifest()
		elsewhere.top_level[2].platforms = { "hs" }
		local hidden = with_menu({ root = elsewhere })
		helpers.assert_eq(hidden.result, nil)
		helpers.assert_eq(#hidden.builds, 0)
	end)

	helpers.it("refuses rows that are not a dense list of plain records", function()
		for _, rows in ipairs({ { "row" }, { [2] = {} }, { setmetatable({}, {}) }, setmetatable({}, {}) }) do
			local outcome = with_menu({ rows = rows })
			helpers.assert_eq(outcome.result, nil)
			helpers.assert_eq(#outcome.groups, 0)
		end
	end)

	helpers.it("refuses a declaration that changed while the rows were built", function()
		local function copy(value)
			local result = {}
			for key, field in pairs(value) do result[key] = field end
			return result
		end
		local changes = {
			top = function(root) root.top_level = copy(root.top_level) end,
			section = function(root) root.configuration_menu = copy(root.configuration_menu) end,
			parent = function(root) root.top_level[2] = copy(root.top_level[2]) end,
			field = function(root) root.top_level[2].i18n = "menu.other" end,
			added = function(root) root.top_level[2].extra = true end,
			broken = function(root) root.configuration_menu = nil end,
		}
		for name, change in pairs(changes) do
			local outcome = with_menu({ on_build = change })
			helpers.assert_eq(outcome.result, nil, name)
			helpers.assert_eq(#outcome.groups, 0, name)
		end
		local swapped
		local renderer_root = manifest()
		swapped = with_menu({ renderer = {
			get_root = function() return renderer_root end,
			build = function()
				renderer_root = copy(renderer_root)
				return {}
			end,
			group_row = function() return "published" end,
		} })
		helpers.assert_eq(swapped.result, nil, "root")
	end)
end)





-- =======================
-- =======================
-- ======= 3/ Rows =======
-- =======================
-- =======================

--- Registers the cases of "rows (configuration-menu-mutation)" (part 1 of 3).
local function cases_rows_1()
	helpers.it("copies the context into the render context and keeps its getters", function()
		local own = function() return "own" end
		local ctx = { marker = 5, state_getters = { extra = own } }
		with_menu({ ctx = ctx, stubs = {
			["core.lifecycle.engine.shutdown.quit_confirmation"] = { get = function() return "asked" end },
			[FONT] = { get = function() return "f" end }, [SPACING] = { get = function() return "s" end },
		} }, function(outcome)
			local getters = outcome.render_ctx.state_getters
			helpers.assert_eq(outcome.render_ctx.marker, 5)
			helpers.assert_eq(ctx.commands, nil)
			helpers.assert_true(getters.extra == own)
			helpers.assert_eq(getters.confirm_quit_enabled(), "asked")
			helpers.assert_eq(getters[Keys.KEY.SCRIPT_READING_FONT](), "f")
			helpers.assert_eq(getters[Keys.KEY.SCRIPT_READING_SPACING](), "s")
		end)
		local override = function() return "mine" end
		with_menu({ ctx = { state_getters = { confirm_quit_enabled = override } } }, function(outcome)
			helpers.assert_true(outcome.render_ctx.state_getters.confirm_quit_enabled == override)
		end)
	end)

	helpers.it("runs the optional context callbacks and names a missing one", function()
		local calls = {}
		local ctx = {
			on_show_setup_wizard = function() calls[#calls + 1] = "wizard" end,
			on_toggle_confirm_quit = function() calls[#calls + 1] = "quit" end,
		}
		with_menu({ ctx = ctx }, function(outcome)
			outcome.render_ctx.commands[COMMAND.SETUP_WIZARD]()
			outcome.render_ctx.commands[Keys.LEAF.CONFIRM_QUIT]()
			helpers.assert_eq(calls, { "wizard", "quit" })
			helpers.assert_eq(outcome.errors, {})
		end)
		with_menu({}, function(outcome)
			outcome.render_ctx.commands[COMMAND.SETUP_WIZARD]()
			outcome.render_ctx.commands[Keys.LEAF.CONFIRM_QUIT]()
			helpers.assert_eq(outcome.errors, {
				"Configuration: ctx.on_show_setup_wizard is absent — the row does nothing.",
				"Configuration: ctx.on_toggle_confirm_quit is absent — the row does nothing.",
			})
		end)
	end)
end

--- Registers the cases of "rows (configuration-menu-mutation)" (part 2 of 3).
local function cases_rows_2()
	helpers.it("applies restore and clear to every participant and reports a refusal", function()
		local calls, committed, registry, redraws = {}, true, {}, 0
		local ctx = { on_menu_changed = function() redraws = redraws + 1 end }
		local report = { point = "commit", kind = "conflict", failed = "gestures" }
		with_menu({ ctx = ctx, stubs = { ["settings.engine.scope.global_scope"] = {
			participants = function(given)
				helpers.assert_true(given == ctx)
				return registry
			end,
			apply = function(mode, given, done)
				calls[#calls + 1] = mode
				helpers.assert_true(given == registry)
				done(committed, report)
				return "accepted:" .. mode
			end,
		} } }, function(outcome)
			local commands = outcome.render_ctx.commands
			helpers.assert_eq(commands[COMMAND.SCOPE_RESTORE](), "accepted:recommended")
			helpers.assert_eq(commands[COMMAND.SCOPE_CLEAR](), "accepted:clear")
			helpers.assert_eq(calls, { "recommended", "clear" })
			helpers.assert_eq(outcome.dialogs, {})
			helpers.assert_eq(redraws, 2)
			committed = false
			commands[COMMAND.SCOPE_CLEAR]()
			local title, message = require("settings.engine.publication.reset_failure").message(report, i18n_safe)
			helpers.assert_eq(outcome.dialogs, { { message, title } })
			helpers.assert_eq(redraws, 3)
			ctx.on_menu_changed = nil
			helpers.assert_eq(commands[COMMAND.SCOPE_RESTORE](), "accepted:recommended")
		end)
	end)

	helpers.it("opens the unused-settings cleanup", function()
		local arguments
		with_menu({ stubs = { ["settings.ui.menu.unused_keys_cleanup"] = { run_from_menu = function(...)
			arguments = select("#", ...)
			return "opened"
		end } } }, function(outcome)
			helpers.assert_eq(outcome.render_ctx.commands[COMMAND.CLEAN_UNUSED_KEYS](), "opened")
			helpers.assert_eq(arguments, 0)
			helpers.assert_eq(outcome.dialogs, {})
		end)
	end)

	helpers.it("tells the user when the cleanup cannot load", function()
		local name = "settings.ui.menu.unused_keys_cleanup"
		local failures = { function() error("broken cleanup", 0) end, function() return true end }
		for _, loader in ipairs(failures) do
			local saved_loaded, saved_preload = package.loaded[name], package.preload[name]
			package.loaded[name], package.preload[name] = nil, loader
			local ok, err = pcall(with_menu, {}, function(outcome)
				outcome.render_ctx.commands[COMMAND.CLEAN_UNUSED_KEYS]()
				helpers.assert_eq(#outcome.errors, 1)
				helpers.assert_contains(outcome.errors[1], "Unused-settings cleanup is unavailable: ")
				helpers.assert_eq(outcome.errors[1]:sub(-1), ".")
				helpers.assert_eq(outcome.dialogs, { {
					"T:dialog.unused_keys.failed T:dialog.unused_keys.reason.unreadable!",
					"T:dialog.unused_keys.title",
				} })
			end)
			package.loaded[name], package.preload[name] = saved_loaded, saved_preload
			if not ok then error(err, 0) end
		end
	end)
end

--- Registers the cases of "rows (configuration-menu-mutation)" (part 3 of 3).
local function cases_rows_3()
	helpers.it("opens the folders editor through the webview manager", function()
		local shown = {}
		with_menu({ ctx = { webview = { show = function(name) shown[#shown + 1] = name end } } }, function(outcome)
			outcome.render_ctx.commands[COMMAND.CONFIG_FOLDER]()
			helpers.assert_eq(shown, { "paths_editor" })
			helpers.assert_eq(outcome.errors, {})
		end)
		for _, webview in ipairs({ false, "webview", {}, { show = "x" } }) do
			with_menu({ ctx = { webview = webview or nil } }, function(outcome)
				outcome.render_ctx.commands[COMMAND.CONFIG_FOLDER]()
				helpers.assert_eq(outcome.errors, { "No webview manager — the folders editor cannot open." })
			end)
		end
	end)

	helpers.it("edits the proxy override", function()
		local runs = 0
		with_menu({ stubs = { ["core.network.proxy_override"] = { run = function() runs = runs + 1 end } } },
			function(outcome)
				outcome.render_ctx.commands[COMMAND.PROXY_OVERRIDE]()
				helpers.assert_eq(runs, 1)
			end)
	end)
end

helpers.describe("configuration submenu: rows (configuration-menu-mutation)", function()
	cases_rows_1()
	cases_rows_2()
	cases_rows_3()
end)





-- ==========================
-- ==========================
-- ======= 4/ Network =======
-- ==========================
-- ==========================

--- Clicks the network-connections row over a recorded shell.
--- @param available boolean Whether xdg-open exists.
--- @param started any What the shell run answers.
--- @return table outcome, table commands
local function open_connections(available, started)
	local commands, outcome = {}, nil
	outcome = with_menu({ stubs = {
		["updater.engine.manager"] = { network_document_url = function() return "https://doc" end },
		["core.process.adapters.shell_runner"] = {
			has_command = function(name) return available and name == "xdg-open" end,
			quote = function(value) return "<" .. value .. ">" end,
			run = function(command) commands[#commands + 1] = command; return started end,
		},
		["core.process.engine.system_commands"] = { path = function(name) return "/bin/" .. name end },
	} }, function(built)
		built.render_ctx.commands[COMMAND.NETWORK_CONNECTIONS]()
	end)
	return outcome, commands
end

helpers.describe("configuration submenu: network document (configuration-menu-mutation)", function()
	helpers.it("opens the document with xdg-open", function()
		local outcome, commands = open_connections(true, true)
		helpers.assert_eq(commands, { "/bin/xdg-open <https://doc> >/dev/null 2>&1 &" })
		helpers.assert_eq(outcome.infos, { "Opening the list of network connections: https://doc" })
		helpers.assert_eq(outcome.errors, {})
		helpers.assert_eq(outcome.dialogs, {})
	end)

	helpers.it("shows the address when xdg-open is absent", function()
		local outcome, commands = open_connections(false, true)
		helpers.assert_eq(commands, {})
		helpers.assert_eq(outcome.errors, { "No xdg-open: the list of network connections is at https://doc." })
		helpers.assert_eq(outcome.dialogs, { { "https://doc", "T:menu.configuration.network_connections" } })
	end)

	helpers.it("shows the address when xdg-open does not start", function()
		for _, answer in ipairs({ false, "yes" }) do
			local outcome = open_connections(true, answer)
			helpers.assert_eq(outcome.errors, { "xdg-open could not be started for https://doc." })
			helpers.assert_eq(outcome.dialogs, { { "https://doc", "T:menu.configuration.network_connections" } })
		end
	end)
end)





-- ==================================
-- ==================================
-- ======= 5/ Reading Choices =======
-- ==================================
-- ==================================

helpers.describe("configuration submenu: reading choices (configuration-menu-mutation)", function()
	local rows = { { COMMAND.READING_FONT, FONT }, { COMMAND.READING_SPACING, SPACING } }

	helpers.it("saves the choice and pushes it to the open windows", function()
		local saved, pushes = {}, 0
		local ctx = {
			on_set_reading_preference = function(module, value)
				saved[#saved + 1] = { module, value }
				return true
			end,
			webview = { push_reading_preferences = function() pushes = pushes + 1 end },
		}
		with_menu({ ctx = ctx }, function(outcome)
			for _, row in ipairs(rows) do
				helpers.assert_eq(outcome.render_ctx.commands[row[1]]("v"), true)
			end
			helpers.assert_eq(saved, { { FONT, "v" }, { SPACING, "v" } })
			helpers.assert_eq(pushes, 2)
			for _, webview in ipairs({ false, "w", {}, { push_reading_preferences = 1 } }) do
				ctx.webview = webview or nil
				helpers.assert_eq(outcome.render_ctx.commands[COMMAND.READING_FONT]("v"), true)
			end
		end)
	end)

	helpers.it("pushes nothing for a refused or unavailable save", function()
		local pushes = 0
		local ctx = { on_set_reading_preference = function() return "yes" end,
			webview = { push_reading_preferences = function() pushes = pushes + 1 end } }
		with_menu({ ctx = ctx }, function(outcome)
			helpers.assert_eq(outcome.render_ctx.commands[COMMAND.READING_FONT]("v"), false)
			helpers.assert_eq(pushes, 0)
			helpers.assert_eq(outcome.errors, {})
		end)
		with_menu({}, function(outcome)
			helpers.assert_eq(outcome.render_ctx.commands[COMMAND.READING_SPACING]("v"), false)
			helpers.assert_eq(outcome.errors,
				{ "Configuration: ctx.on_set_reading_preference is absent — the row does nothing." })
		end)
	end)
end)
