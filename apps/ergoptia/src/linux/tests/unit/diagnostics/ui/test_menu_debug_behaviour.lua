--- tests/unit/diagnostics/ui/test_menu_debug_behaviour.lua

--- ==============================================================================
--- MODULE: Debug Submenu Behaviour (Linux)
--- DESCRIPTION:
--- Every command of the Debug submenu reaches its owner, the states it shows,
--- the Tests group, and the refusals when the declaration or the renderer is
--- not what was admitted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local COMMAND = require("settings._generated.keys").COMMAND
local LEAF = require("settings._generated.keys").LEAF

--- A renderer over a minimal admitted declaration; `world` scripts each build.
local function renderer(world)
	local root = {
		top_level = { { id = "debug", type = "group", i18n = "menu.debug", rows = {} } },
		debug_menu = { { id = "a" } },
	}
	world.root = root
	return {
		get_root = function() return world.root end,
		build = function(section, title, third, groups, ctx, last)
			if section == "debug_tests_menu" then
				world.tests_args = { title, third, groups, ctx, last }
				return world.tests
			end
			world.args = { section, title, third, last }
			world.groups, world.ctx = groups, ctx
			if world.during then world.during(root) end
			return world.rows
		end,
		group_row = function(section, id, rows, getters)
			world.grouped = { section, id, rows, getters }
			return "the-row"
		end,
	}
end

local function with_menu(world, body)
	local logger, lines = Doubles.logger()
	world.lines, world.calls = lines, {}
	local function called(name, value) return function(...)
		world.calls[#world.calls + 1] = { name, ... }
		return value
	end end
	if world.rows == nil then world.rows = { { id = "row" } } end
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["menu.engine.manifest_menu"] = world.renderer or renderer(world),
		["core.logger.engine.level_setting"] = {
			detailed_toggle_target = function(level, entry, core)
				world.toggle_args = { level, entry, core }
				return "DEBUG"
			end,
			is_detailed = function(level, entry)
				world.detailed_args = { level, entry }
				return world.detailed
			end,
		},
		["core.logger.engine"] = { core = true },
		["menu.engine.manifest_reader"] = { find_entry_by_path = function(path) return "entry:" .. path end },
		["diagnostics.ui.log_export"] = { run = called("export") },
		["diagnostics.ui.field_check.field_report"] = { run = called("field_report") },
		["diagnostics.ui.field_check.network_check"] = { run = called("network") },
		["diagnostics.ui.healthcheck.report"] = { report_bug = called("bug"), suggest_feature = called("feature") },
		["diagnostics.ui.error_dialog"] = { is_enabled = function() return world.dialog_enabled end },
	}, { "diagnostics.ui.menu_debug" }, function()
		body(require("diagnostics.ui.menu_debug"))
	end)
end

local CALLBACKS = {
	{ COMMAND.OPEN_LOGS, "on_open_logs" }, { COMMAND.OPEN_TODAY_LOG, "on_open_today_log" },
	{ COMMAND.OPEN_ERROR_LOG, "on_open_error_log" }, { "healthcheck", "on_healthcheck" },
	{ COMMAND.COMPOSER_CHECK, "on_composer_check" }, { LEAF.SHOW_ERROR_DIALOG, "on_toggle_error_dialog" },
}

helpers.describe("debug submenu behaviour", function()
	helpers.it("renders the debug section into its top-level group row", function()
		local world = {}
		with_menu(world, function(Menu)
			helpers.assert_eq(Menu.build({ log_level = "INFO" }), "the-row")
		end)
		helpers.assert_eq(world.args, { "debug_menu", "Debug", nil, {} })
		helpers.assert_eq(world.grouped[1], "top_level")
		helpers.assert_eq(world.grouped[2], "debug")
		helpers.assert_eq(world.grouped[3], world.rows)
		helpers.assert_true(rawequal(world.grouped[4], world.ctx.state_getters))
	end)

	helpers.it("calls each context callback for its own command, and says when one is absent", function()
		local world = {}
		with_menu(world, function(Menu)
			local ran, context = {}, {}
			for _, pair in ipairs(CALLBACKS) do
				context[pair[2]] = function() ran[#ran + 1] = pair[2] end
			end
			Menu.build(context)
			for _, pair in ipairs(CALLBACKS) do
				ran = {}
				world.ctx.commands[pair[1]]()
				helpers.assert_eq(ran, { pair[2] }, pair[1])
			end
			Menu.build({ on_open_logs = "not a function" })
			for _, pair in ipairs(CALLBACKS) do
				world.ctx.commands[pair[1]]()
				helpers.assert_eq(world.lines[#world.lines],
					"error: Debug menu: ctx." .. pair[2] .. " is absent — the row does nothing.")
			end
		end)
	end)

	helpers.it("runs each self-contained command without any callback", function()
		local world = {}
		with_menu(world, function(Menu)
			Menu.build({})
			for _, case in ipairs({ { COMMAND.EXPORT_LOGS, "export" }, { COMMAND.FIELD_REPORT, "field_report" },
				{ COMMAND.FIELD_CHECK_NETWORK, "network" }, { COMMAND.REPORT_BUG, "bug" },
				{ COMMAND.SUGGEST_FEATURE, "feature" } }) do
				world.calls = {}
				world.ctx.commands[case[1]]()
				helpers.assert_eq(world.calls, { { case[2] } }, case[1])
			end
		end)
	end)

	helpers.it("toggles the detailed log to the target of the current level", function()
		local world = {}
		with_menu(world, function(Menu)
			local got
			Menu.build({ log_level = "INFO", on_set_log_level = function(level) got = level; return "set" end })
			helpers.assert_eq(world.ctx.commands[COMMAND.DETAILED_LOG](), "set")
			helpers.assert_eq(got, "DEBUG")
			local key = "entry:" .. require("settings._generated.keys").KEY.SCRIPT_LOG_LEVEL
			helpers.assert_eq(world.toggle_args, { "INFO", key, { core = true } })
			Menu.build({})
			helpers.assert_eq(world.ctx.commands[COMMAND.DETAILED_LOG](), false)
			helpers.assert_eq(world.lines[#world.lines],
				"error: Debug menu: ctx.on_set_log_level is absent — the row does nothing.")
		end)
	end)
end)

helpers.describe("debug submenu behaviour", function()
	helpers.it("shows the two states and keeps the context's other getters", function()
		local world = { detailed = true, dialog_enabled = false }
		with_menu(world, function(Menu)
			local getters = { other = function() return "kept" end }
			local context = { log_level = "TRACE", state_getters = getters, extra = 5 }
			Menu.build(context)
			local shown = world.ctx.state_getters
			helpers.assert_eq(shown.detailed_log_enabled(), true)
			helpers.assert_eq(world.detailed_args[1], "TRACE")
			helpers.assert_eq(shown.error_dialog_enabled(), false)
			world.detailed, world.dialog_enabled = false, true
			helpers.assert_eq(shown.detailed_log_enabled(), false)
			helpers.assert_eq(shown.error_dialog_enabled(), true)
			helpers.assert_eq(shown.other(), "kept")
			helpers.assert_eq(world.ctx.extra, 5)
			helpers.assert_nil(getters.detailed_log_enabled, "the caller's table is not written")
			helpers.assert_nil(context.commands)
		end)
	end)

	helpers.it("hangs the Tests group only when it has a row for Linux", function()
		local world = { tests = { { id = "t" } } }
		with_menu(world, function(Menu)
			Menu.build({})
			local context = { c = 1 }
			helpers.assert_eq(world.groups.debug_tests(context), world.tests)
			helpers.assert_eq(world.tests_args, { "Debug", nil, nil, context, {} })
			world.tests = {}
			helpers.assert_nil(world.groups.debug_tests(context))
			world.tests = "rows"
			helpers.assert_nil(world.groups.debug_tests(context))
		end)
	end)

	helpers.it("builds nothing when the rows are not a dense list of records", function()
		for _, rows in ipairs({ "x", { "string" }, { [2] = {} } }) do
			local world = { rows = rows }
			with_menu(world, function(Menu) helpers.assert_nil(Menu.build({})) end)
			helpers.assert_nil(world.grouped)
		end
	end)

	helpers.it("builds nothing when the declaration changed while it rendered", function()
		for name, change in pairs({
			root = function(world) return function() world.root = { top_level = world.root.top_level,
				debug_menu = world.root.debug_menu } end end,
			top = function() return function(root) root.top_level = { root.top_level[1] } end end,
			children = function() return function(root) root.debug_menu = { { id = "a" } } end end,
			parent = function() return function(root) root.top_level[1] = { id = "debug", type = "group",
				i18n = "menu.debug", rows = root.top_level[1].rows } end end,
			field = function() return function(root) root.top_level[1].i18n = "menu.other" end end,
		}) do
			local world = {}
			world.during = change(world)
			with_menu(world, function(Menu) helpers.assert_nil(Menu.build({}), name) end)
			helpers.assert_nil(world.grouped, name)
		end
	end)

	helpers.it("builds nothing without an admitted declaration or renderer", function()
		for _, bad in ipairs({ { renderer = "not a table" }, { renderer = { get_root = function() return {} end,
			build = function() error("never") end, group_row = function() error("never") end } } }) do
			with_menu(bad, function(Menu) helpers.assert_nil(Menu.build({})) end)
		end
	end)
end)
