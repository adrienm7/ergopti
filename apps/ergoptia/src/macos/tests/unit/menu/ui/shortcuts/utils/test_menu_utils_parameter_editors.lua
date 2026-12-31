--- tests/unit/menu/ui/shortcuts/utils/test_menu_utils_parameter_editors.lua

--- ==============================================================================
--- MODULE: Menu Parameter Editors
--- DESCRIPTION:
--- The native editors that ask for an action's value: what each one shows, the
--- stored choice it offers first, the value it answers and what a cancel or an
--- unavailable list leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.menu_utils_fixture")
local Json = require("core.text.engine.json")

--- A gestures facade that only answers the editor prompt.
local GESTURES = { parameter_prompt = function(action) return "Value of " .. action end }

--- The stored spelling of a versioned value, as a decoded table.
local function decoded(value) return value and Json.decode(value) or value end





-- ===================================
-- ===================================
-- ======= 1/ Vision Backend =========
-- ===================================
-- ===================================

local VISION = { llm_vision_choices = function()
	return {
		{ value = "local", label = "Local", defaultModel = "llava" },
		{ value = "openai", label = "OpenAI", defaultModel = "gpt-4o-mini" },
		{ value = "custom", label = "Custom" },
	}
end }

local VISION_TEXTS = {
	["dialog.action_picker.vision_model_default"] = "Empty = {1}",
	["dialog.action_picker.vision_model_required"] = "A model is required",
}

helpers.describe("vision backend editor", function()
	helpers.it("lists the backends then asks the model with its default shown", function()
		Fixture.run({ script = { choose = { 2 }, text = { { "save", "" } } }, texts = VISION_TEXTS }, function(U, seen)
			helpers.assert_eq(U.ask_vision_parameter(VISION, "Title", nil), "openai")
			helpers.assert_eq(seen.choose, { { title = "Title", message = "dialog.action_picker.vision_provider_label",
				labels = { "Local", "OpenAI", "Custom" }, cancel = "button.cancel", ok = "button.save" } })
			helpers.assert_eq(seen.text, { { title = "Title",
				message = "dialog.action_picker.vision_model_label\nEmpty = gpt-4o-mini", prior = "",
				ok = "button.save", cancel = "button.cancel" } })
		end)
	end)

	helpers.it("says a model is required and keeps the stored model only for its own backend", function()
		local script = { choose = { 3 }, text = { { "save", "my-model" } } }
		Fixture.run({ script = script, texts = VISION_TEXTS }, function(U, seen)
			helpers.assert_eq(U.ask_vision_parameter(VISION, "T", "openai|gpt-4o"), "custom|my-model")
			helpers.assert_eq(seen.choose[1].labels, { "OpenAI", "Local", "Custom" }, "stored backend first")
			helpers.assert_eq(seen.text[1].message, "dialog.action_picker.vision_model_label\nA model is required")
			helpers.assert_eq(seen.text[1].prior, "")
		end)
		Fixture.run({ script = { choose = { 1 }, text = { { "save", "gpt-4o" } } } }, function(U, seen)
			helpers.assert_eq(U.ask_vision_parameter(VISION, "T", "openai|gpt-4o"), "openai|gpt-4o")
			helpers.assert_eq(seen.text[1].prior, "gpt-4o")
		end)
	end)

	helpers.it("answers nothing on a canceled or failed dialog", function()
		for name, script in pairs({
			list = { choose = { false } },
			model = { choose = { 1 }, text = { { "cancel", "x" } } },
			raise = { choose = { 1 }, text = { { "raise" } } },
		}) do
			Fixture.run({ script = script }, function(U)
				helpers.assert_nil(U.ask_vision_parameter(VISION, "T", ""), name)
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Command Editor ==========
-- ====================================
-- ====================================

local STORED_COMMAND = '{"version":1,"command":"ls -l","mode":"terminal","output":"none"}'

--- Runs the command editor over scripted answers.
local function command(script, prior, body)
	Fixture.run({ script = script }, function(U, seen)
		body(U.ask_command_parameter(GESTURES, "run_command", "T", prior), seen)
	end)
end

helpers.describe("run command editor", function()
	helpers.it("asks the command, the mode and, hidden, the output", function()
		command({ text = { { "save", "uptime" } }, choose = { 1, 3 } }, "", function(value, seen)
			helpers.assert_eq(decoded(value), { version = 1, command = "uptime", mode = "hidden", output = "copy" })
			helpers.assert_eq(seen.text, { { title = "T", message = "Value of run_command", prior = "",
				ok = "button.save", cancel = "button.cancel" } })
			helpers.assert_eq(seen.choose[1], { title = "T", message = "dialog.gestures.param_command_mode",
				labels = { "dialog.gestures.param_command_mode_hidden", "dialog.gestures.param_command_mode_terminal" },
				cancel = "button.cancel", ok = "button.save" })
			helpers.assert_eq(seen.choose[2].message, "dialog.gestures.param_output")
			helpers.assert_eq(seen.choose[2].labels, { "dialog.gestures.param_output_none",
				"dialog.gestures.param_output_type", "dialog.gestures.param_output_copy" })
		end)
	end)

	helpers.it("offers the stored command, mode and output first", function()
		command({ text = { { "save", "ls" } }, choose = { 1 } }, STORED_COMMAND, function(value, seen)
			helpers.assert_eq(decoded(value), { version = 1, command = "ls", mode = "terminal", output = "none" })
			helpers.assert_eq(seen.text[1].prior, "ls -l")
			helpers.assert_eq(seen.choose[1].labels[1], "dialog.gestures.param_command_mode_terminal")
			helpers.assert_eq(#seen.choose, 1, "a terminal shows its own output")
		end)
		local typed = '{"version":1,"command":"date","mode":"hidden","output":"type"}'
		command({ text = { { "save", "date" } }, choose = { 1, 1 } }, typed, function(value, seen)
			helpers.assert_eq(decoded(value).output, "type")
			helpers.assert_eq(seen.choose[2].labels, { "dialog.gestures.param_output_type",
				"dialog.gestures.param_output_none", "dialog.gestures.param_output_copy" })
		end)
	end)

	helpers.it("hands an invalid command to the validator as typed", function()
		command({ text = { { "save", "  " } }, choose = { 1, 1 } }, "", function(value)
			helpers.assert_eq(decoded(value), { version = 1, command = "  ", mode = "hidden", output = "none" })
		end)
	end)

	helpers.it("answers nothing when any step is canceled or fails", function()
		for name, script in pairs({
			cancel = { text = { { "cancel", "x" } } },
			raise = { text = { { "raise" } } },
			number = { text = { { "save", 3 } } },
			mode = { text = { { "save", "x" } }, choose = { false } },
			output = { text = { { "save", "x" } }, choose = { 1, false } },
		}) do
			command(script, "", function(value) helpers.assert_nil(value, name) end)
		end
	end)
end)





-- =============================================
-- =============================================
-- ======= 3/ Shortcuts and Workflows ==========
-- =============================================
-- =============================================

local ID_A = "11111111-1111-1111-1111-111111111111"
local ID_B = "22222222-2222-2222-2222-222222222222"

--- A Shortcuts library stand-in answering fixed rows.
local function library(rows, reason)
	return { ["shortcuts.adapters.apple_shortcuts_cli"] = { list_blocking = function() return rows, reason end } }
end

local ROWS = { { id = ID_A, name = "Alpha" }, { id = ID_B, name = "Beta" } }

helpers.describe("Shortcuts library editor", function()
	local function apple(script, prior, modules, body)
		Fixture.run({ script = script, modules = modules }, function(U, seen)
			body(U.ask_apple_shortcut_parameter(GESTURES, "run_apple_shortcut", "T", prior), seen)
		end)
	end

	helpers.it("lists the library, then the input and the output", function()
		apple({ choose = { 2, 2, 2 } }, "", library(ROWS), function(value, seen)
			helpers.assert_eq(decoded(value), { version = 1, id = ID_B, name = "Beta", input = "selection", output = "type" })
			helpers.assert_eq(seen.choose[1], { title = "T", message = "Value of run_apple_shortcut",
				labels = { "Alpha", "Beta" }, cancel = "button.cancel", ok = "button.save" })
			helpers.assert_eq(seen.choose[2].message, "dialog.gestures.param_shortcut_input")
			helpers.assert_eq(seen.choose[2].labels, { "dialog.gestures.param_output_none",
				"dialog.gestures.param_shortcut_input_selection" })
			helpers.assert_eq(seen.choose[3].message, "dialog.gestures.param_output")
			helpers.assert_eq(#seen.alerts, 0)
		end)
	end)

	helpers.it("offers the stored shortcut, input and output first", function()
		local prior = '{"version":1,"id":"' .. ID_B .. '","name":"Old","input":"selection","output":"copy"}'
		apple({ choose = { 1, 1, 1 } }, prior, library(ROWS), function(value, seen)
			helpers.assert_eq(seen.choose[1].labels, { "Beta", "Alpha" })
			helpers.assert_eq(decoded(value), { version = 1, id = ID_B, name = "Beta", input = "selection", output = "copy" })
		end)
	end)

	helpers.it("keeps the value of a row the parser refuses spelled for the validator", function()
		apple({ choose = { 1, 1, 1 } }, "", library({ { id = "short", name = "Odd" } }), function(value)
			helpers.assert_eq(decoded(value), { version = 1, id = "short", name = "Odd", input = "none", output = "none" })
		end)
	end)

	helpers.it("answers nothing when a step is canceled", function()
		for name, choose in pairs({ list = { false }, input = { 1, false }, output = { 1, 1, false } }) do
			apple({ choose = choose }, "", library(ROWS), function(value) helpers.assert_nil(value, name) end)
		end
	end)

	helpers.it("says whether the library is unavailable or empty", function()
		for _, case in ipairs({
			{ rows = nil, reason = "no tool", text = "user_actions.shortcuts_unavailable", log = ": no tool." },
			{ rows = {}, text = "dialog.gestures.param_shortcuts_empty", log = ": empty." },
		}) do
			apple({}, "", library(case.rows, case.reason), function(value, seen)
				helpers.assert_nil(value)
				helpers.assert_eq(seen.alerts, { { title = "dialog.gestures.param_error_title", message = case.text,
					button = "button.ok", style = "warning" } })
				helpers.assert_true(Fixture.logged(seen, "warn", "could not be listed for an editor" .. case.log), case.log)
				helpers.assert_eq(#seen.choose, 0)
			end)
		end
	end)
end)

helpers.describe("emulated layout editor", function()
	helpers.it("lists the layouts by name with the stored one first and answers its id", function()
		local switch = { choices = function() return { { value = "none", label = "None" }, { value = "bepo", label = "Bépo" } } end }
		Fixture.run({ script = { choose = { 2, false } }, modules = { ["layouts.engine.emulation.switch"] = switch } },
			function(U, seen)
				local function ask() return U.ask_parameter_value(GESTURES, "emulated_layout_choose", "emulated_layout", "T", "bepo") end
				helpers.assert_eq(ask(), "none")
				helpers.assert_eq(seen.choose[1].labels, { "Bépo", "None" })
				helpers.assert_nil(ask(), "canceled")
			end)
	end)
end)

helpers.describe("workflow editor", function()
	local CHOICES = { { value = "one", label = "One" }, { value = "two", label = "Two" } }
	local function owner(choices) return { choices = function() return choices end } end

	helpers.it("lists the workflows with the stored one first and answers its id", function()
		Fixture.run({ script = { choose = { 2 } } }, function(U, seen)
			helpers.assert_eq(U.ask_workflow_parameter(GESTURES, "run_workflow", "T", "two", owner(CHOICES)), "one")
			helpers.assert_eq(seen.choose, { { title = "T", message = "Value of run_workflow", labels = { "Two", "One" },
				cancel = "button.cancel", ok = "button.save" } })
		end)
		Fixture.run({ script = { choose = { false } }, modules = { ["shortcuts.engine.workflows"] = owner(CHOICES) } },
			function(U, seen)
				helpers.assert_nil(U.ask_workflow_parameter(GESTURES, "run_workflow", "T", nil))
				helpers.assert_eq(seen.choose[1].labels, { "One", "Two" })
			end)
	end)

	helpers.it("tells a user without workflows, and nothing when they cannot be read", function()
		Fixture.run({}, function(U, seen)
			helpers.assert_nil(U.ask_workflow_parameter(GESTURES, "run_workflow", "T", nil, owner({})))
			helpers.assert_eq(seen.alerts, { { title = "dialog.gestures.param_error_title",
				message = "workflows.none_defined", button = "button.ok", style = "informational" } })
			helpers.assert_true(Fixture.logged(seen, "info", "No workflow to assign"))
			helpers.assert_eq(#seen.choose, 0)
		end)
		Fixture.run({}, function(U, seen)
			helpers.assert_nil(U.ask_workflow_parameter(GESTURES, "run_workflow", "T", nil, owner(nil)))
			helpers.assert_eq(#seen.alerts, 0)
			helpers.assert_eq(#seen.choose, 0)
		end)
	end)
end)
