--- tests/unit/core/ui/editors/test_action_value_prompts.lua

--- ==============================================================================
--- MODULE: Action Value Prompts (Linux)
--- DESCRIPTION:
--- Each kind of value has its own questions: a command is typed then its options
--- chosen, a file or folder is picked, a workflow, an application, a backend and
--- a tray row are listed, and any other value is typed. Canceling any of them
--- gives nothing, and a value the action refuses is told, not handed over.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local EDITOR = "shortcuts.ui.user_action_editor"
local TITLE = "Value of Open 100%1"
local HOME = require("settings.engine.paths").home()

--- The catalogue's double: every action takes the kind of its name.
local function gestures_double()
	return {
		get_action_label = function() return "Open 100%1" end,
		get_action_parameter_prompt = function(action) return "Which <" .. action .. "> & more?" end,
		get_action_parameter_spec = function(action) return action end,
		get_action_parameter_error = function(action) return "Bad <" .. action .. ">" end,
		validate_action_parameter = function(_, value) return value ~= "invalid" end,
	}
end

--- Runs a case over a fresh editor whose dialogs answer from a list.
--- @param answers table What each dialog answers, in order; false cancels it.
--- @param run function (editor, world)
--- @param modules table|nil More module doubles.
local function with_editor(answers, run, modules)
	local world = { asked = {}, lines = {}, answers = answers, gestures = gestures_double() }
	local function dialog(kind)
		return function(...)
			world.asked[#world.asked + 1] = { kind, ... }
			return world.answers[#world.asked] or nil
		end
	end
	world.dialog = dialog
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(source, format, ...)
			world.lines[#world.lines + 1] = level .. " " .. source .. " " .. string.format(format, ...)
		end
	end
	local doubles = {
		["core.logger.engine.shim"] = logger,
		["core.ui.ui.choice_prompt"] = { pick = dialog("choice") },
		["core.ui.ui.text_prompt"] = { await = dialog("text"), run = function(run_sequence) return run_sequence() end },
		["core.i18n.engine.i18n"] = { get = function(key)
			return key == "dialog.gestures.param_title" and "Value of {1}" or "<" .. key .. ">"
		end },
	}
	for name, double in pairs(modules or {}) do doubles[name] = double(world) end
	local names = { EDITOR }
	for name in pairs(doubles) do names[#names + 1] = name end
	local saved = {}
	for _, name in ipairs(names) do saved[name], package.loaded[name] = package.loaded[name], doubles[name] end
	local ok, failure = xpcall(function() run(require(EDITOR), world) end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

local MODES = { { value = "hidden", label = "<dialog.gestures.param_command_mode_hidden>" },
	{ value = "terminal", label = "<dialog.gestures.param_command_mode_terminal>" } }
local OUTPUTS = { { value = "none", label = "<dialog.gestures.param_output_none>" },
	{ value = "type", label = "<dialog.gestures.param_output_type>" },
	{ value = "copy", label = "<dialog.gestures.param_output_copy>" } }
local STORED = '{"version":1,"command":"ls -l","mode":"hidden","output":"copy"}'

helpers.describe("value prompt: a command (Linux)", function()
	helpers.it("asks for the command, how it runs and what its output does", function()
		with_editor({ "date", "hidden", "type" }, function(editor, world)
			helpers.assert_eq(editor.ask("command", "Title", "Run <what>?", STORED),
				'{"version":1,"command":"date","mode":"hidden","output":"type"}')
			helpers.assert_eq(world.asked, {
				{ "text", "Title", "Run &lt;what&gt;?", "ls -l" },
				{ "choice", "Title", "<dialog.gestures.param_command_mode>", MODES, "hidden" },
				{ "choice", "Title", "<dialog.gestures.param_output>", OUTPUTS, "copy" },
			})
		end)
	end)

	helpers.it("does not ask for the output of a terminal, which shows it", function()
		with_editor({ "top", "terminal" }, function(editor, world)
			helpers.assert_eq(editor.ask("command", "Title", "Run?", nil), '{"version":1,"command":"top","mode":"terminal","output":"none"}')
			helpers.assert_eq(#world.asked, 2)
			helpers.assert_eq({ world.asked[1][4], world.asked[2][5] == nil }, { "", true })
		end)
	end)

	helpers.it("gives a command that does not validate as it was typed, for the caller to refuse", function()
		with_editor({ "", "terminal" }, function(editor)
			helpers.assert_eq(editor.ask("command", "Title", "Run?", ""), '{"version":1,"command":"","mode":"terminal","output":"none"}')
		end)
	end)

	for step, answers in ipairs({ { false }, { "date", false }, { "date", "hidden", false } }) do
		helpers.it("gives nothing when dialog " .. step .. " is canceled", function()
			with_editor(answers, function(editor, world)
				helpers.assert_eq(editor.ask("command", "Title", "Run?", STORED), nil)
				helpers.assert_eq(#world.asked, step)
			end)
		end)
	end

	helpers.it("asks through the dialogs it is handed", function()
		with_editor({ "date", "terminal" }, function(editor, world)
			editor.ask_command("Title", "Run?", nil, { ask = world.dialog("own text"), pick = world.dialog("own choice") })
			helpers.assert_eq({ world.asked[1][1], world.asked[2][1] }, { "own text", "own choice" })
		end)
	end)
end)

helpers.describe("value prompt: a file or a folder (Linux)", function()
	--- The file picker's double: it records its call and answers from the list.
	local function chooser(world)
		return { pick_path = function(...)
			world.picked = { ... }
			return world.path, world.path == nil and "canceled" or nil
		end }
	end
	local PICKER = { ["apps.ui.chooser"] = chooser, ["core.process.adapters.shell_runner"] = function() return "the shell" end }

	for _, case in ipairs({
		{ kind = "file", folder = false, prior = "/etc/hosts", start = "/etc/hosts" },
		{ kind = "folder", folder = true, prior = "not absolute", start = HOME .. "/" },
	}) do
		helpers.it("picks a " .. case.kind .. " from where the stored value was", function()
			with_editor({ case.kind }, function(editor, world)
				world.path = "/srv/data"
				helpers.assert_eq(editor.ask("path", "Title", "Open?", case.prior), "/srv/data")
				helpers.assert_eq(world.asked, { { "choice", "Title", "Open?", {
					{ value = "file", label = "<dialog.gestures.param_path_kind_file>" },
					{ value = "folder", label = "<dialog.gestures.param_path_kind_folder>" } } } })
				helpers.assert_eq(world.picked, { "the shell", "Title", case.folder, case.start })
				helpers.assert_eq(world.lines, {})
			end, PICKER)
		end)
	end

	helpers.it("gives nothing when the picker is canceled, and logs why", function()
		with_editor({ "file" }, function(editor, world)
			helpers.assert_eq(editor.ask("path", "Title", "Open?", nil), nil)
			helpers.assert_eq(world.lines, { "info shortcuts.ui.user_action_editor No path chosen: canceled." })
		end, PICKER)
	end)

	helpers.it("opens no picker when the choice of a file or a folder is canceled", function()
		with_editor({ false }, function(editor, world)
			helpers.assert_eq(editor.ask("path", "Title", "Open?", nil), nil)
			helpers.assert_eq(world.picked, nil)
		end, PICKER)
	end)

	helpers.it("asks through the services it is handed", function()
		with_editor({ "file" }, function(editor, world)
			editor.ask_path("Title", "Open?", nil, { pick = world.dialog("own choice"), shell = "own shell", modal = "own modal" })
			helpers.assert_eq({ world.asked[1][1], world.picked[1], world.picked[5] }, { "own choice", "own shell", "own modal" })
		end, PICKER)
	end)
end)

helpers.describe("value prompt: a workflow (Linux)", function()
	local CHOICES = { { value = "wf_1", label = "Morning" } }

	--- The workflow module and the notifier, reading the case's own list.
	local MODULES = {
		["shortcuts.engine.workflows"] = function(world) return { choices = function() return world.choices end } end,
		["platform.focus.application_notifier"] = function(world)
			return { send = function(...) world.notice = { ... } end }
		end,
	}

	helpers.it("lists the user's workflows by name, the bound one chosen", function()
		with_editor({ "wf_1" }, function(editor, world)
			world.choices = CHOICES
			helpers.assert_eq(editor.ask("workflow", "Title", "Which?", "wf_0"), "wf_1")
			helpers.assert_eq(world.asked, { { "choice", "Title", "Which?", CHOICES, "wf_0" } })
			helpers.assert_eq(world.notice, nil)
		end, MODULES)
	end)

	helpers.it("says there is none yet, without a dialog", function()
		with_editor({ "wf_1" }, function(editor, world)
			world.choices = {}
			helpers.assert_eq(editor.ask("workflow", "Title", "Which?", nil), nil)
			helpers.assert_eq(world.notice, { "<workflows.none_defined>", { level = "info" } })
			helpers.assert_eq(world.lines, { "info shortcuts.ui.user_action_editor No workflow to assign: the user has none yet." })
			helpers.assert_eq(#world.asked, 0)
		end, MODULES)
	end)

	helpers.it("gives nothing when the workflows cannot be read", function()
		with_editor({ "wf_1" }, function(editor, world)
			helpers.assert_eq(editor.ask("workflow", "Title", "Which?", nil), nil)
			helpers.assert_eq({ #world.asked, world.notice == nil }, { 0, true })
		end, MODULES)
	end)

	helpers.it("asks through the services it is handed", function()
		with_editor({ "wf_2", "wf_2" }, function(editor, world)
			local told = {}
			local own = { pick = world.dialog("own choice"), notify = function(text) told[#told + 1] = text end,
				workflows = { choices = function() return CHOICES end } }
			helpers.assert_eq(editor.ask_workflow("Title", "Which?", nil, own), "wf_2")
			helpers.assert_eq(world.asked[1][1], "own choice")
			own.workflows = { choices = function() return {} end }
			editor.ask_workflow("Title", "Which?", nil, own)
			helpers.assert_eq({ told, world.notice == nil }, { { "<workflows.none_defined>" }, true })
		end, MODULES)
	end)
end)

helpers.describe("value prompt: the right question for each action (Linux)", function()
	helpers.it("raises for a kind it has no editor for, at its caller's line", function()
		with_editor({}, function(editor)
			local ok, failure = pcall(function() editor.ask("color", "Title", "Which?", nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "user_action_editor: no editor for parameter kind 'color'")
			helpers.assert_contains(failure, "test_")
		end)
	end)

	helpers.it("titles the question with the action's label, % signs included", function()
		with_editor({ "typed", "typed" }, function(editor, world)
			helpers.assert_eq(editor.collect(world.gestures, "text", "text", "old"), "typed")
			world.gestures.get_action_label = nil
			editor.collect(world.gestures, "text", "text", "")
			helpers.assert_eq(world.asked, { { "text", TITLE, "Which &lt;text&gt; &amp; more?", "old" },
				{ "text", "Value of text", "Which &lt;text&gt; &amp; more?", "" } })
		end)
	end)

	for kind, asked in pairs({ command = "text", path = "choice", workflow = "choice" }) do
		helpers.it("asks a " .. kind .. " with its own editor", function()
			with_editor({ false }, function(editor, world)
				helpers.assert_eq(editor.KINDS[kind], true)
				helpers.assert_eq(editor.collect(world.gestures, kind, kind, nil), nil)
				helpers.assert_eq({ world.asked[1][1], world.asked[1][2] }, { asked, TITLE })
			end, { ["shortcuts.engine.workflows"] = function()
				return { choices = function() return { { value = "wf_1", label = "Morning" } } end }
			end })
		end)
	end

	helpers.it("picks an application among those installed", function()
		with_editor({}, function(editor, world)
			world.app = "firefox"
			helpers.assert_eq(editor.collect(world.gestures, "app", "app", ""), "firefox")
			helpers.assert_eq(world.picked, { "the shell", "Which <app> & more?" })
			helpers.assert_eq(world.lines, {})
			world.app = nil
			helpers.assert_eq(editor.collect(world.gestures, "app", "app", ""), nil)
			helpers.assert_eq(world.lines, { "info shortcuts.ui.user_action_editor No application chosen for 'app': canceled." })
		end, {
			["apps.ui.chooser"] = function(world) return { pick = function(...)
				world.picked = { ... }
				return world.app, world.app == nil and "canceled" or nil
			end } end,
			["core.process.adapters.shell_runner"] = function() return "the shell" end,
		})
	end)

	helpers.it("picks an emulated layout by its name", function()
		with_editor({ "ergol" }, function(editor, world)
			helpers.assert_eq(editor.collect(world.gestures, "emulated_layout_choose", "emulated_layout", "bepo"), "ergol")
			helpers.assert_eq({ world.asked[1][1], #world.asked }, { "choice", 1 })
		end, { ["layouts.engine.emulation.switch"] = function()
			return { choices = function() return { { value = "bepo", label = "Bépo" }, { value = "ergol", label = "Ergo-L" } } end }
		end })
	end)

	helpers.it("lists the vision backends and the tray's rows with their own questions", function()
		with_editor({ "ollama", "debug/logs" }, function(editor, world)
			world.gestures.get_action_parameter_prompt = function(action)
				if action == "llm_vision" then error("a backend has no question to word") end
				return "Which row?"
			end
			helpers.assert_eq(editor.collect(world.gestures, "llm_vision", "llm_vision", "old"), "ollama")
			helpers.assert_eq(editor.collect(world.gestures, "menu_item", "menu_item", "old"), "debug/logs")
			helpers.assert_eq(world.asked, { { "vision", TITLE, "old" }, { "row", TITLE, "Which row?", "old" } })
		end, {
			["ai.ui.vision_parameter_prompt"] = function(world) return { ask = world.dialog("vision") } end,
			["menu.ui.command"] = function(world) return { ask = world.dialog("row") } end,
		})
	end)
end)

helpers.describe("value prompt: the value of a workflow step (Linux)", function()
	--- Asks for a step's value and answers what was handed over and told.
	local function ask_step(action, answer)
		local values, told, ran, lines = {}, {}, nil, nil
		with_editor({ answer }, function(editor, world)
			ran = editor.ask_step(world.gestures, action, "old", function(text) told[#told + 1] = text end,
				function(value) values[#values + 1] = value end)
			helpers.assert_eq(world.asked[1][4], "old")
			lines = world.lines
		end)
		return { values = values, told = told, ran = ran, lines = lines }
	end

	helpers.it("hands over a valid value once", function()
		helpers.assert_eq(ask_step("text", "typed"), { values = { "typed" }, told = {}, ran = true, lines = {} })
	end)

	helpers.it("hands over an empty value, except for a language, which has none", function()
		helpers.assert_eq(ask_step("text", "").values, { "" })
		helpers.assert_eq(ask_step("llm_language", ""), { values = {}, told = {}, ran = false, lines = {} })
		helpers.assert_eq(ask_step("llm_language", "fr").values, { "fr" })
	end)

	helpers.it("hands over nothing when the question is canceled", function()
		helpers.assert_eq(ask_step("text", false), { values = {}, told = {}, ran = false, lines = {} })
	end)

	helpers.it("tells a value the action refuses, and hands over nothing", function()
		helpers.assert_eq(ask_step("text", "invalid"), { values = {}, told = { "Bad &lt;text&gt;" }, ran = false,
			lines = { "warn shortcuts.ui.user_action_editor The value given for 'text' is not valid." } })
	end)
end)
