--- tests/unit/menu/ui/shortcuts/utils/test_menu_utils_parameter_routes.lua

--- ==============================================================================
--- MODULE: Menu Parameter Routes
--- DESCRIPTION:
--- Which editor each parameter kind opens, the menu row editor, and the values
--- the typed prompt accepts or refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.menu_utils_fixture")

local GESTURES = { parameter_prompt = function(action) return "Value of " .. action end }

local RESERVED = '{"version":1,"executable":"/usr/bin/reserved","arguments":[]}'





-- ====================================
-- ====================================
-- ======= 1/ Menu Row Editor =========
-- ====================================
-- ====================================

local ROWS = {
	{ value = "menu.a", label = "File / A", type = "action" },
	{ value = "menu.b", label = "File / B", type = "toggle" },
}

--- Runs the menu row editor over the given published rows.
local function item(rows, script, prior, texts, body)
	Fixture.run({ script = script, texts = texts,
		modules = { ["gestures.engine.actions"] = { menu_item_rows = function() return rows end } } },
		function(U, seen) body(U.ask_menu_item_parameter(GESTURES, "menu_command", "T", prior), seen) end)
end

helpers.describe("menu command row editor", function()
	helpers.it("lists the rows with the stored one first and answers a plain row", function()
		item(ROWS, { choose = { 2 } }, "menu.b:off", nil, function(value, seen)
			helpers.assert_eq(value, "menu.a")
			helpers.assert_eq(seen.choose, { { title = "T", message = "Value of menu_command",
				labels = { "File / B", "File / A" }, cancel = "button.cancel", ok = "button.save" } })
		end)
		item(ROWS, { choose = { 1 } }, nil, nil, function(value, seen)
			helpers.assert_eq(value, "menu.a")
			helpers.assert_eq(seen.choose[1].labels, { "File / A", "File / B" })
		end)
	end)

	helpers.it("then asks on, off or toggle for a switch row", function()
		local texts = { ["dialog.gestures.param_menu_mode"] = "What for {1}?" }
		for index, mode in ipairs({ "on", "off", "toggle" }) do
			item(ROWS, { choose = { 2, index } }, "", texts, function(value, seen)
				helpers.assert_eq(value, "menu.b:" .. mode)
				helpers.assert_eq(seen.choose[2], { title = "T", message = "What for File / B?",
					labels = { "menu_command.mode.on", "menu_command.mode.off", "menu_command.mode.toggle" },
					cancel = "button.cancel", ok = "button.save" })
			end)
		end
		item(ROWS, { choose = { 2, 1 } }, "", { ["dialog.gestures.param_menu_mode"] = "{1}?" }, function(_, seen)
			helpers.assert_eq(seen.choose[2].message, "File / B?")
		end)
		item(ROWS, { choose = { 2, 1 } }, "", { ["dialog.gestures.param_menu_mode"] = "Mode" }, function(_, seen)
			helpers.assert_eq(seen.choose[2].message, "Mode")
		end)
	end)

	helpers.it("answers nothing when either list is canceled", function()
		item(ROWS, { choose = { false } }, "", nil, function(value) helpers.assert_nil(value) end)
		item(ROWS, { choose = { 2, false } }, "", nil, function(value) helpers.assert_nil(value) end)
	end)

	helpers.it("records that no row can be listed before the menu is built", function()
		item({}, {}, "", nil, function(value, seen)
			helpers.assert_nil(value)
			helpers.assert_eq(#seen.choose, 0)
			helpers.assert_true(Fixture.logged(seen, "warn", "the tray menu is not built"))
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Editor Routes =========
-- ==================================
-- ==================================

helpers.describe("parameter kind editors", function()
	helpers.it("chooses an application and a path in the native panels", function()
		local script = { application = "Safari", path = "/tmp/chosen" }
		Fixture.run({ script = script }, function(U, seen)
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "open_app", "app", "T", ""), "Safari")
			helpers.assert_eq(seen.application, { prompt = "Value of open_app", title = "T" })
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "open_path", "path", "T", "/usr/local"), "/tmp/chosen")
			helpers.assert_eq(seen.path, { prompt = "Value of open_path", title = "T", start = "/usr/local" })
			U.ask_parameter_value(GESTURES, "open_path", "path", "T", "relative")
			helpers.assert_nil(seen.path.start)
			helpers.assert_eq(#seen.text, 0)
		end)
	end)

	helpers.it("opens the dedicated editor of each kind", function()
		local modules = {
			["shortcuts.adapters.apple_shortcuts_cli"] = { list_blocking = function()
				return { { id = "x", name = "Only" } }
			end },
			["shortcuts.engine.workflows"] = { choices = function() return { { value = "w", label = "Flow" } } end },
			["gestures.engine.actions"] = { menu_item_rows = function()
				return { { value = "menu.z", label = "Z", type = "action" } }
			end },
		}
		local script = { text = { { "cancel", "" } }, choose = { false, 1, 1 } }
		Fixture.run({ script = script, modules = modules }, function(U, seen)
			local stored = '{"version":1,"command":"ls","mode":"hidden","output":"none"}'
			helpers.assert_nil(U.ask_parameter_value(GESTURES, "run_command", "command", "T", stored))
			helpers.assert_eq(#seen.text, 1)
			helpers.assert_eq(seen.text[1].prior, "ls", "the command editor shows the command, not its stored form")
			helpers.assert_nil(U.ask_parameter_value(GESTURES, "run_apple_shortcut", "apple_shortcut", "T", ""))
			helpers.assert_eq(seen.choose[1].labels, { "Only" })
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "run_workflow", "workflow", "T", ""), "w")
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "menu_command", "menu_item", "T", ""), "menu.z")
		end)
	end)

	helpers.it("chooses a vision backend in its list", function()
		local gestures = { llm_vision_choices = function() return { { value = "local", label = "Local" } } end }
		Fixture.run({ script = { choose = { false } } }, function(U, seen)
			helpers.assert_nil(U.ask_parameter_value(gestures, "screen_read", "llm_vision", "T", ""))
			helpers.assert_eq(seen.choose[1].labels, { "Local" })
			helpers.assert_eq(#seen.text, 0)
		end)
	end)

	helpers.it("types every other kind with the stored value shown", function()
		Fixture.run({ script = { text = { { "save", "https://b" } } } }, function(U, seen)
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "open_url", "url", "T", "https://a"), "https://b")
			helpers.assert_eq(seen.text, { { title = "T", message = "Value of open_url", prior = "https://a",
				ok = "button.save", cancel = "button.cancel" } })
		end)
		for name, answer in pairs({ cancel = { "cancel", "x" }, raise = { "raise" } }) do
			Fixture.run({ script = { text = { answer } } }, function(U)
				helpers.assert_nil(U.ask_parameter_value(GESTURES, "open_url", "url", "T", ""), name)
			end)
		end
	end)

	helpers.it("refuses a blank or missing target language only", function()
		for name, case in pairs({ blank = { "  " }, number = { 4 }, none = {} }) do
			Fixture.run({ script = { text = { { "save", case[1] } } } }, function(U)
				helpers.assert_nil(U.ask_parameter_value(GESTURES, "translate", "llm_language", "T", ""), name)
			end)
		end
		Fixture.run({ script = { text = { { "save", "Breton" }, { "save", " " } } } }, function(U)
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "translate", "llm_language", "T", ""), "Breton")
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "send_text", "send_text", "T", ""), " ")
		end)
	end)
end)

helpers.describe("parameter kind editors, part 2", function()
	helpers.it("refuses a reserved program with its reason, for run_program only", function()
		local modules = { ["shortcuts.adapters.apple_shortcuts_native"] = {
			is_chosen_program = function() return true end,
		} }
		local script = { text = { { "save", RESERVED }, { "save", RESERVED }, { "save", RESERVED } } }
		Fixture.run({ script = script, modules = modules }, function(U, seen)
			helpers.assert_nil(U.ask_parameter_value(GESTURES, "run_program", "program", "T", ""))
			helpers.assert_eq(seen.alerts, { { title = "dialog.gestures.param_error_title",
				message = "platform_reason.program_runner_unavailable", button = "button.ok", style = "warning" } })
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "other", "program", "T", ""), RESERVED)
			helpers.assert_eq(U.ask_parameter_value(GESTURES, "run_program", "url", "T", ""), RESERVED)
			helpers.assert_eq(#seen.alerts, 1)
		end)
	end)
end)
