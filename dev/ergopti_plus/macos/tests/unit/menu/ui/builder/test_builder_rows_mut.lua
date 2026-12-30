--- tests/unit/menu/ui/builder/test_builder_rows_mut.lua

--- ==============================================================================
--- MODULE: Menu Builder Top-Level Rows
--- DESCRIPTION:
--- Builds each top-level row but Hotstrings alone and states what it holds: the
--- owner every command runs, the state every tick reads, and the row left out
--- with its log line when an owner is missing or fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_builder = require("tests.support.menu.builder_world_mut").with_builder

local LOG = "builder: "

--- The log lines of one built row, without the root's own.
local function row_lines(f)
	local lines = {}
	for _, line in ipairs(f.take()) do
		if line:find("^%l+ builder: ") and not line:find("Top level loaded", 1, true) then lines[#lines + 1] = line end
	end
	return lines
end

--- A function answering its name and arguments as one text.
local function named(name)
	return function(...)
		local parts = { name }
		for index = 1, select("#", ...) do parts[#parts + 1] = tostring((select(index, ...))) end
		return table.concat(parts, " ")
	end
end





-- ==============================
-- ==============================
-- ======= 1/ Module Rows =======
-- ==============================
-- ==============================

helpers.describe("menu builder: rows a menu module owns", function()
	helpers.it("places what each module builds from the context", function()
		for id, key in pairs({ metrics = "keystats", tap_holds = "tap_holds", gestures = "gestures", apps = "apps" }) do
			with_builder(function(f)
				f.mods[key] = { build = function(ctx)
					helpers.assert_true(rawequal(ctx, f.ctx))
					return { label = key }
				end }
				helpers.assert_eq(f.rows_of(id), { { label = key } })
				helpers.assert_eq(row_lines(f), { "debug " .. LOG .. "Component '" .. key .. ".build' added successfully." })
			end)
		end
	end)

	helpers.it("places every row of a list and a value that is no table", function()
		with_builder(function(f)
			f.mods.apps = { build = function() return { { label = "A" }, { label = "B" } } end }
			helpers.assert_eq(f.rows_of("apps"), { { label = "A" }, { label = "B" } })
			f.mods.apps.build = function() return "text" end
			helpers.assert_eq(f.rows_of("apps"), { "text" })
		end)
	end)

	helpers.it("leaves out a module that is missing, fails or builds nothing", function()
		for _, mod in ipairs({ false, 5, {} }) do
			with_builder(function(f)
				f.mods.apps = mod or nil
				helpers.assert_eq(f.rows_of("apps"), {})
				helpers.assert_eq(row_lines(f), { "warn " .. LOG .. "Menu module 'apps' missing — its row is not drawn." })
			end)
		end
		with_builder(function(f)
			local missing = "warn " .. LOG .. "Component 'apps.build' missing or in error — ignored."
			f.mods.apps = { build = function() end }
			helpers.assert_eq(f.rows_of("apps"), {})
			helpers.assert_eq(row_lines(f), { missing })
			f.mods.apps.build = function() error("broken", 0) end
			helpers.assert_eq(f.rows_of("apps"), {})
			helpers.assert_eq(row_lines(f), { "error " .. LOG .. "Build error for \"apps.build\": broken", missing })
		end)
	end)

	helpers.it("hands Shortcuts the context, the actions and the keep-awake rows", function()
		with_builder(function(f)
			local asked
			f.ctx.marker = "context"
			f.mods.shortcuts = { build = function(ctx) asked = ctx; return { label = "Shortcuts" } end }
			f.mods.keep_awake = { build = function() return { { label = "Awake" } } end }
			helpers.assert_eq(f.rows_of("shortcuts"), { { label = "Shortcuts" } })
			helpers.assert_true(rawequal(asked.actions, f.actions))
			helpers.assert_eq(asked.marker, "context")
			helpers.assert_eq(asked.keep_awake_rows(), { { label = "Awake" } })
			f.mods.keep_awake.build = function() end
			helpers.assert_eq(asked.keep_awake_rows(), nil, "no row, no submenu")
		end)
	end)

	helpers.it("wraps the layout module's submenu in the declared parent, without a tick", function()
		with_builder(function(f)
			local submenu = { { title = "Layout" } }
			f.mods.keyboard_layout = { build = function() return { submenu = submenu } end }
			helpers.assert_eq(f.rows_of("keyboard_layout"),
				{ { group = "keyboard_layout", menu = "top_level", child = submenu, getters = {} } })
			helpers.assert_eq(type(f.parent_getters.layout_enabled), "function", "the declared tick has its reader")
			f.refused["parent keyboard_layout"] = true
			helpers.assert_eq(f.rows_of("keyboard_layout"), {})
			f.refused = { ["receiver top_level keyboard_layout"] = true }
			f.take()
			helpers.assert_eq(f.rows_of("keyboard_layout"), {})
			helpers.assert_eq(row_lines(f), {}, "an undeclared parent asks the module nothing")
		end)
	end)
end)

helpers.describe("menu builder: rows a menu module owns", function()
	helpers.it("refuses a layout answer that is not one plain row with a submenu", function()
		local submenu = {}
		for _, answer in ipairs({ { { submenu = submenu }, { submenu = submenu } }, "text", { submenu = "text" }, {},
			setmetatable({ submenu = submenu }, {}), setmetatable({}, { __index = { submenu = submenu } }) }) do
			with_builder(function(f)
				f.mods.keyboard_layout = { build = function() return answer end }
				helpers.assert_eq(f.rows_of("keyboard_layout"), {})
			end)
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Single Rows =======
-- ==============================
-- ==============================

helpers.describe("menu builder: the AI, language and About rows", function()
	helpers.it("places the AI and agent rows of their handler", function()
		for id, case in pairs({
			llm = { method = "build_item", missing = "LLM handler missing or incomplete — AI component ignored.",
				failed = "Error building AI component: broken.",
				before = { "debug " .. LOG .. "Building AI component…" }, after = "debug " .. LOG .. "AI component added successfully." },
			agent = { method = "build_agent_item", missing = "LLM handler missing or incomplete — AI agent component ignored.",
				failed = "Error building the AI agent component: broken.", before = {} },
		}) do
			with_builder(function(f)
				for _, handler in ipairs({ 5, {} }) do
					f.ctx.llm_handler = handler
					helpers.assert_eq(f.rows_of(id), {})
					helpers.assert_eq(row_lines(f), { "warn " .. LOG .. case.missing })
				end
				f.ctx.llm_handler = { [case.method] = function() return { label = id } end }
				helpers.assert_eq(f.rows_of(id), { { label = id } })
				local expected = { case.before[1] }
				expected[#expected + 1] = case.after
				helpers.assert_eq(row_lines(f), expected)
				f.ctx.llm_handler[case.method] = function() end
				helpers.assert_eq(f.rows_of(id), {})
				f.take()
				f.ctx.llm_handler[case.method] = function() error("broken", 0) end
				helpers.assert_eq(f.rows_of(id), {})
				expected = { case.before[1] }
				expected[#expected + 1] = "error " .. LOG .. case.failed
				helpers.assert_eq(row_lines(f), expected)
			end)
		end
	end)

	helpers.it("lists the locales under the declared language parent", function()
		with_builder(function(f)
			local i18n = package.loaded["core.i18n.engine.i18n"]
			helpers.assert_eq(f.rows_of("language"), {}, "no locale list, no row")
			i18n.build_language_menu_items = function() error("broken", 0) end
			helpers.assert_eq(f.rows_of("language"), {})
			i18n.build_language_menu_items = function() return "locale rows" end
			helpers.assert_eq(f.rows_of("language"), { { group = "language", menu = "top_level", getters = {}, child = {
				"rendered", "language_menu",
				{ { template = "language_menu", commands = {}, getters = {}, children = { locales = "locale rows" } } } } } })
			f.refused["group language"] = true
			helpers.assert_eq(f.rows_of("language"), {})
			f.refused = { language_menu = true }
			f.take()
			helpers.assert_eq(f.rows_of("language"), {})
			for _, line in ipairs(f.take()) do helpers.assert_true(line ~= "render language_menu") end
		end)
	end)

	helpers.it("builds About from the context and the actions", function()
		with_builder(function(f)
			for _, about in ipairs({ 5, {} }) do
				f.mods.about = about
				helpers.assert_eq(f.rows_of("about"), {})
				helpers.assert_eq(row_lines(f), { "warn " .. LOG .. "About module missing — its row is not drawn." })
			end
			f.mods.about = { build = function(ctx, actions)
				helpers.assert_true(rawequal(ctx, f.ctx) and rawequal(actions, f.actions))
				return { label = "About" }
			end }
			helpers.assert_eq(f.rows_of("about"), { { label = "About" } })
			helpers.assert_eq(row_lines(f), {})
			f.mods.about.build = function() end
			helpers.assert_eq(f.rows_of("about"), {})
			f.mods.about.build = function() error("broken", 0) end
			helpers.assert_eq(f.rows_of("about"), {})
			helpers.assert_eq(row_lines(f), { "error " .. LOG .. "Error building the About submenu: broken." })
		end)
	end)
end)

helpers.describe("menu builder: the command rows", function()
	helpers.it("opens the keyboard map, the studio and the trainer", function()
		with_builder(function(f)
			f.provide({ ["menu.ui.keyboard_map"] = { rows = function() return { "map" } end } })
			helpers.assert_eq(f.rows_of("keyboard_map"), { "map" })
		end)
		for id, opened in pairs({ ergopti_studio = "editor", typing_trainer = "trainer" }) do
			with_builder(function(f)
				f.provide({
					["layouts.ui.layout_manager"] = { editor_menu_command = function() return named("editor") end },
					["layouts.ui.ergotype"] = { menu_command = function() return named("trainer") end },
				})
				local rows = f.rows_of(id)
				helpers.assert_eq({ #rows, rows[1].menu, rows[1].command, rows[1].run() }, { 1, "top_level", id, opened })
				f.refused[id] = true
				helpers.assert_eq(f.rows_of(id), {})
			end)
		end
	end)

	helpers.it("reloads and quits through the actions", function()
		for _, id in ipairs({ "reload", "quit" }) do
			with_builder(function(f)
				f.actions = { reload = named("reload"), quit = named("quit") }
				helpers.assert_eq(f.rows_of(id)[1].run(), id)
				f.refused[id] = true
				helpers.assert_eq(f.rows_of(id), {})
			end)
		end
	end)

	helpers.it("ticks and toggles the pause of the script control", function()
		with_builder(function(f)
			local row = f.rows_of("suspend")[1]
			helpers.assert_eq({ row.check, row.menu }, { "suspend", "top_level" })
			for value, ticked in pairs({ [true] = true, [1] = false }) do
				f.ctx.paused = value
				helpers.assert_eq(row.getters.script_paused(), ticked)
			end
			f.take()
			for _, control in ipairs({ 5, {} }) do
				f.ctx.script_control = control
				helpers.assert_eq(row.run(), false)
				helpers.assert_eq(row_lines(f), {
					"error " .. LOG .. "Pause row: the script control owner is absent — nothing paused." })
			end
			f.ctx.script_control = { toggle_script_control = named("toggled") }
			helpers.assert_eq(row.run(), "toggled")
			f.refused.suspend = true
			helpers.assert_eq(f.rows_of("suspend"), {})
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Declared Menus =======
-- =================================
-- =================================

--- A declared group as the shared section admission wants it.
local function section(id)
	return { id = id, type = "group", i18n = id .. ".title", rows = {}, platforms = { "hs" } }
end

--- What the Configuration menu requires.
local function provide_configuration(f)
	f.provide({
		["core.network.proxy_override"] = { run = function() f.note("proxy") end },
		["updater.adapters.update_launcher"] = { open_page = named("open") },
		["updater.engine"] = { network_document_url = function() return "network page" end },
		["onboarding.ui.permission_dialog.assistant"] = { open = named("assistant") },
		["core.lifecycle.engine.shutdown.quit_confirmation"] = { get = named("confirm") },
		["core.ui.engine.dock_icon"] = { get = named("dock") },
		["core.ui.engine.webview.reading_font"] = { get = named("font") },
		["core.ui.engine.webview.reading_spacing"] = { get = named("spacing") },
	})
	for _, name in ipairs({ "reset_defaults", "clear_to_system", "clean_unused_keys", "open_paths", "show_setup_wizard",
		"toggle_confirm_quit", "toggle_dock_icon", "set_reading_preference" }) do f.actions[name] = named(name) end
end

--- What the Debug menu requires, its level names given by the test.
local function provide_debug(f)
	f.logger.LEVELS, f.logger.current_level = { LOUD = 10, QUIET = 30 }, 30
	f.level_calls = {}
	--- A level helper noting the exact declaration and logger core it is given.
	local function level(name)
		return function(active, entry, core)
			helpers.assert_true(rawequal(core, package.loaded["core.logger.engine"]))
			return name .. " " .. tostring(active) .. " " .. entry
		end
	end
	f.provide({
		["core.logger.engine.level_setting"] = { detailed_toggle_target = level("target"), is_detailed = level("detailed") },
		["menu.engine.manifest_reader"] = { find_entry_by_path = named("entry") },
		["diagnostics.ui.healthcheck"] = { show_window = function(options) f.shown = options end },
		["diagnostics.ui.log_export"] = { export = function() f.note("export") end },
		["diagnostics.ui.field_check"] = { run_field_report = function() f.note("report") end,
			run = function(command) f.note("check " .. command) end },
		["ai.ui.benchmark"] = { run = function() f.note("benchmark") end },
		["diagnostics.ui.healthcheck.report"] = { report_bug = function(options) f.reported = options end,
			suggest_feature = function() f.note("suggest") end },
		["diagnostics.ui.error_dialog"] = { is_enabled = named("dialog") },
	})
	for _, name in ipairs({ "open_console", "set_log_level", "open_logs", "open_today_log", "open_error_log",
		"toggle_error_dialog" }) do f.actions[name] = named(name) end
end

helpers.describe("menu builder: the Configuration menu", function()
	helpers.it("binds every declared command and tick to its owner", function()
		with_builder(function(f)
			provide_configuration(f)
			f.ctx.marker, f.ctx.state_getters = "context", { own = "own getter" }
			local rows = f.rows_of(section("configuration"))
			local built = f.built.configuration_menu
			helpers.assert_eq({ built.category, built.actions, built.groups, built.ctx.marker }, { "Configuration", nil, nil, "context" })
			local commands = built.ctx.commands
			for id, answer in pairs({
				scope_restore = "reset_defaults", scope_clear = "clear_to_system", clean_unused_keys = "clean_unused_keys",
				config_folder = "open_paths", setup_wizard = "show_setup_wizard", network_connections = "open network page",
				confirm_quit = "toggle_confirm_quit", dock_icon_with_windows = "toggle_dock_icon",
				permissions_assistant = "assistant",
			}) do helpers.assert_eq(commands[id](), answer, id) end
			f.take()
			commands.proxy_override()
			helpers.assert_eq(f.take(), { "proxy" })
			helpers.assert_eq(commands.reading_font("luciole"), "set_reading_preference core.ui.engine.webview.reading_font luciole")
			helpers.assert_eq(commands.reading_spacing("wide"), "set_reading_preference core.ui.engine.webview.reading_spacing wide")
			local getters = built.ctx.state_getters
			helpers.assert_eq({ getters.confirm_quit_enabled(), getters.dock_icon_with_windows_enabled(), getters.own,
				getters["script.reading_font"](), getters["script.reading_spacing"]() },
				{ "confirm", "dock", "own getter", "font", "spacing" })
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq({ rows[1].group, rows[1].menu, rows[1].child }, { "configuration", "top_level",
				{ { title = "configuration_menu" } } })
			helpers.assert_true(rawequal(rows[1].getters, getters))
		end)
	end)
end)

helpers.describe("menu builder: the Debug menu", function()
	helpers.it("binds every declared command and tick to its owner", function()
		with_builder(function(f)
			provide_debug(f)
			f.ctx.marker, f.ctx.state_getters, f.ctx.state = "context", { own = "own getter" }, { "state" }
			local rows = f.rows_of(section("debug"))
			local built = f.built.debug_menu
			helpers.assert_eq({ built.category, built.actions, built.ctx.marker, built.providers }, { "Debug", nil, "context", {} })
			local commands = built.ctx.commands
			for id, answer in pairs({
				console = "open_console", detailed_log = "set_log_level target QUIET entry script.log_level",
				open_logs = "open_logs", open_today_log = "open_today_log", open_error_log = "open_error_log",
				show_error_dialog = "toggle_error_dialog",
			}) do helpers.assert_eq(commands[id](), answer, id) end
			f.take()
			for id, line in pairs({
				export_logs = "export", field_report = "report", field_check_lease = "check field_check_lease",
				field_check_owned_runtime = "check field_check_owned_runtime", field_check_network = "check field_check_network",
				field_check_toolchain = "check field_check_toolchain", field_check_login_items = "check field_check_login_items",
				field_check_key_accounting = "check field_check_key_accounting", composer_check = "check composer_check",
				ai_runtime_benchmark = "benchmark", suggest_feature = "suggest",
			}) do
				commands[id]()
				helpers.assert_eq(f.take(), { line }, id)
			end
			commands.healthcheck()
			commands.report_bug()
			helpers.assert_true(rawequal(f.shown.state, f.ctx.state) and rawequal(f.reported.state, f.ctx.state))
			local getters = built.ctx.state_getters
			helpers.assert_eq({ getters.detailed_log_enabled(), getters.error_dialog_enabled(), getters.own },
				{ "detailed QUIET entry script.log_level", "dialog", "own getter" })
			helpers.assert_eq({ #rows, rows[1].group, rows[1].menu, rows[1].child },
				{ 1, "debug", "top_level", { { title = "debug_menu" } } })
			helpers.assert_true(rawequal(rows[1].getters, getters))
		end)
	end)

	helpers.it("knows no active level when the threshold is none of them", function()
		with_builder(function(f)
			provide_debug(f)
			f.logger.current_level = 31
			f.rows_of(section("debug"))
			helpers.assert_eq(f.built.debug_menu.ctx.commands.detailed_log(), "set_log_level target nil entry script.log_level")
		end)
	end)

	helpers.it("draws the tests group only when it holds a row", function()
		with_builder(function(f)
			provide_debug(f)
			f.rows_of(section("debug"))
			local tests = f.built.debug_menu.groups.debug_tests
			helpers.assert_eq(tests("the context"), { { title = "debug_tests_menu" } })
			local built = f.built.debug_tests_menu
			helpers.assert_eq({ built.category, built.actions, built.groups, built.ctx, built.providers },
				{ "Debug", nil, nil, "the context", {} })
			for _, answer in ipairs({ {}, "text" }) do
				f.answers["build debug_tests_menu"] = answer
				helpers.assert_eq(tests("the context"), nil)
			end
		end)
	end)
end)

helpers.describe("menu builder: a declared menu whose source moves", function()
	for _, case in ipairs({ { id = "configuration", provide = provide_configuration }, { id = "debug", provide = provide_debug } }) do
		local id, provide = case.id, case.provide
		local build = "build " .. id .. "_menu"

		helpers.it("draws no " .. id .. " row that is undeclared here, sparse or refused", function()
			with_builder(function(f)
				provide(f)
				local entry = section(id)
				entry.type = "command"
				helpers.assert_eq(f.rows_of(entry), {})
				helpers.assert_eq(f.built[id .. "_menu"], nil, "an unadmitted source builds nothing")
			end)
			for _, rows in ipairs({ "text", { "text" }, { nil, {} } }) do
				with_builder(function(f)
					provide(f)
					f.answers[build] = rows
					helpers.assert_eq(f.rows_of(section(id)), {})
				end)
			end
			with_builder(function(f)
				provide(f)
				f.refused["group " .. id] = true
				helpers.assert_eq(f.rows_of(section(id)), {})
			end)
		end)

		helpers.it("draws no " .. id .. " row when its declaration changed during the build", function()
			local function copy(source)
				local result = {}
				for key, value in pairs(source) do result[key] = value end
				return result
			end
			for name, change in pairs({
				root = function(f) f.root = copy(f.root) end,
				top = function(f) f.root.top_level = copy(f.root.top_level) end,
				children = function(f) f.root[id .. "_menu"] = {} end,
				parent = function(f) f.root.top_level[1] = copy(f.root.top_level[1]) end,
				field = function(f) f.root.top_level[1].i18n = "other" end,
				gone = function(f) f.root.top_level[1].type = "command" end,
			}) do
				with_builder(function(f)
					provide(f)
					f.on[build] = function() change(f) end
					helpers.assert_eq(f.rows_of(section(id)), {}, name)
				end)
			end
		end)
	end
end)
