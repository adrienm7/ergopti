--- tests/unit/gestures/engine/config/test_manager_picker_fields.lua

--- ==============================================================================
--- MODULE: Gesture Picker Parameter Fields
--- DESCRIPTION:
--- What the action picker receives for one binding: which rows ask for a
--- parameter, which of them the binding may not run, and every text the page
--- shows while it asks.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local I18N = "core.i18n.engine.i18n"
local COMBINATIONS = "shortcuts.engine.key_combinations"
local PROGRAM = '{"version":1,"executable":"/usr/bin/true","arguments":[]}'
local UNAVAILABLE = "platform_reason.program_runner_unavailable"

--- A translator answering each key with itself.
local KEYS = { get = function(key) return key end, get_locale = function() return "en" end }

--- A pair owner whose only configurable domain is the pair's own.
local PAIRS = { configuration_domain = function(binding)
	return binding == "combination__pair" and "combination" or "tap"
end }

--- Runs a case over the fields the picker asks for.
local function with_picker(body)
	Fixture.with_manager({ stubs = { [I18N] = KEYS, [COMBINATIONS] = PAIRS } }, body)
end

--- The single program row the picker shows for a binding.
local function program_row(manager, binding)
	local item = { type = "action", id = "run_program" }
	manager.get_picker_parameter_fields({ item }, binding)
	return item
end

--- One declared action of a parameter kind, the first by name.
local function action_of(manager, kind)
	local names = {}
	for name, spec in pairs(manager.ACTION_PARAMETER_SPECS) do
		if spec == kind then names[#names + 1] = name end
	end
	table.sort(names)
	return assert(names[1], "no action takes a " .. kind)
end

helpers.describe("gestures picker: which bindings may run a program", function()
	for _, binding in ipairs({ "tap_3", "keyboard__ctrl_k", "script__pause", "tap_key__a", "combination__pair" }) do
		helpers.it("offers the program to " .. binding, function()
			with_picker(function(manager)
				local item = program_row(manager, binding)
				helpers.assert_nil(item.disabled)
				helpers.assert_nil(item.hint)
				helpers.assert_eq(item.parameter, "program")
			end)
		end)
	end

	for _, binding in ipairs({ "unknown_slot", "combination__other", 7, false }) do
		helpers.it("grays the program with its reason for " .. tostring(binding), function()
			with_picker(function(manager)
				local item = program_row(manager, binding or nil)
				helpers.assert_eq(item.disabled, true)
				helpers.assert_eq(item.hint, UNAVAILABLE)
			end)
		end)
	end

	helpers.it("grays no other parameter for an unknown binding", function()
		with_picker(function(manager)
			local item = { type = "action", id = "open_url" }
			manager.get_picker_parameter_fields({ item }, "unknown_slot")
			helpers.assert_nil(item.disabled)
			helpers.assert_nil(item.hint)
		end)
	end)
end)

helpers.describe("gestures picker: what each row carries", function()
	helpers.it("fills a parameter row with the value its binding stores", function()
		with_picker(function(manager)
			assert(manager.set_action_parameter("tap_3", "run_program", PROGRAM))
			local stored = program_row(manager, "tap_3")
			helpers.assert_eq(stored.parameter, "program")
			helpers.assert_eq(stored.parameterValue, PROGRAM)
			helpers.assert_eq(program_row(manager, "tap_4").parameterValue, "")
			helpers.assert_eq(program_row(manager, nil).parameterValue, "")
		end)
	end)

	helpers.it("leaves a row without a parameter, or not an action, as it was", function()
		with_picker(function(manager)
			local plain = { type = "action", id = "enter" }
			local header = { type = "header", id = "open_url" }
			manager.get_picker_parameter_fields({ plain, header }, "tap_3")
			helpers.assert_eq(plain, { type = "action", id = "enter" })
			helpers.assert_eq(header, { type = "header", id = "open_url" })
		end)
	end)

	local CHECKED = { "text", "key", "shortcut", "llm_prompt", "llm_vision", "program" }
	for _, kind in ipairs(CHECKED) do
		helpers.it("sends the prompt and the refusal of a " .. kind .. " parameter", function()
			with_picker(function(manager)
				local action = action_of(manager, kind)
				local fields = manager.get_picker_parameter_fields({ { type = "action", id = action } }, "tap_3")
				helpers.assert_eq(fields.parameter_strings.prompts,
					{ [kind] = manager.get_action_parameter_prompt(action) })
				helpers.assert_eq(fields.parameter_strings.errors,
					{ [kind] = manager.get_action_parameter_error(action) })
			end)
		end)
	end

	for _, action in ipairs({ "open_url", "llm_translate_selection" }) do
		helpers.it("sends no prompt for the parameter of " .. action .. ", which the native prompt asks for", function()
			with_picker(function(manager)
				local fields = manager.get_picker_parameter_fields({ { type = "action", id = action } }, "tap_3")
				helpers.assert_eq(fields.parameter_strings.prompts, {})
				helpers.assert_eq(fields.parameter_strings.errors, {})
				helpers.assert_nil(fields.language_choices)
			end)
		end)
	end

	helpers.it("words every control of the page", function()
		with_picker(function(manager)
			local fields = manager.get_picker_parameter_fields({}, "tap_3")
			helpers.assert_eq(fields.edit_current_label, "dialog.action_picker.edit_current")
			local strings = fields.parameter_strings
			strings.prompts, strings.errors = nil, nil
			helpers.assert_eq(strings, {
				save = "button.save",
				back = "dialog.action_picker.back",
				captureKey = "dialog.action_picker.capture_key",
				captureShortcut = "dialog.action_picker.capture_shortcut",
				promptLabel = "dialog.action_picker.prompt_label",
				countLabel = "dialog.action_picker.count_label",
				countDefault = "dialog.action_picker.count_default",
				visionProviderLabel = "dialog.action_picker.vision_provider_label",
				visionModelLabel = "dialog.action_picker.vision_model_label",
				visionModelDefault = "dialog.action_picker.vision_model_default",
				visionModelRequired = "dialog.action_picker.vision_model_required",
				programExecutableLabel = "dialog.action_picker.program_executable",
				programArgumentsLabel = "dialog.action_picker.program_arguments",
				programAddLabel = "dialog.action_picker.program_add_argument",
				programRemoveLabel = "dialog.action_picker.program_remove_argument",
			})
		end)
	end)
end)
