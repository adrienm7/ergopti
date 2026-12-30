--- tests/unit/menu/ui/shortcuts/utils/test_menu_utils_picker_fields.lua

--- ==============================================================================
--- MODULE: Menu Picker Parameter Fields
--- DESCRIPTION:
--- What the action picker receives to edit a value itself: the marked rows, the
--- grayed ones with their reason, and the translated editor strings.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.menu_utils_fixture")

local FACADE_NAMES = {
	"get_action_parameter_spec", "get_action_parameter", "parameter_prompt", "parameter_error", "send_vocabulary",
	"llm_prompt_choices", "llm_prompt_default_count", "llm_vision_choices", "llm_language_choices",
}

local UNAVAILABLE = "platform_reason.program_runner_unavailable"

local KINDS = {
	type_text = "send_text", press = "send_key", chord = "send_shortcut", ask = "llm_prompt", see = "llm_vision",
	speak = "llm_language", run_program = "program", other_program = "program", web = "url",
}

--- A complete facade whose program admission answers yes.
local function facade(over)
	local gestures = {
		get_action_parameter_spec = function(id) return KINDS[id] end,
		get_action_parameter = function(binding, id) return binding .. "/" .. id end,
		parameter_prompt = function(id) return "prompt " .. id end,
		parameter_error = function(id) return "error " .. id end,
		send_vocabulary = function() return "vocabulary" end,
		llm_prompt_choices = function() return "prompts" end,
		llm_prompt_default_count = function() return 3 end,
		llm_vision_choices = function() return "visions" end,
		llm_language_choices = function() return "languages" end,
		program_admission_available = function() return true end,
		program_binding_supported = function(binding) return binding == "slot" end,
	}
	for name, value in pairs(over or {}) do gestures[name] = value end
	return gestures
end

local function row(id, kind) return { type = kind or "action", id = id } end

--- Stand-ins: a program runner that is ready, the AI on.
local function modules(options)
	options = options or {}
	return {
		["shortcuts.engine.ai_actions"] = { off = function() return options.ai_off == true end },
		["gestures.engine.actions_aux_owner"] = options.runner or { program_available = function() return true end },
		["_generated.action_catalogue"] = options.catalogue,
		["shortcuts.adapters.apple_shortcuts_native"] = {
			is_chosen_program = function(executable) return executable == "/usr/bin/reserved" end,
		},
	}
end

--- Runs picker_parameter_fields over the given rows.
local function fields(items, binding, gestures, options, body)
	Fixture.run({ modules = modules(options) }, function(U, seen)
		body(U.picker_parameter_fields(gestures, items, binding), seen)
	end)
end

helpers.describe("action picker editor fields", function()
	helpers.it("marks each parameterized row with its kind and the binding's value", function()
		local items = { row("web"), row("plain"), row("web", "group") }
		fields(items, "slot", facade(), nil, function()
			helpers.assert_eq(items[1], { type = "action", id = "web", parameter = "url", parameterValue = "slot/web" })
			helpers.assert_eq(items[2], { type = "action", id = "plain" })
			helpers.assert_eq(items[3], { type = "group", id = "web" })
		end)
		local unbound = { row("web") }
		fields(unbound, nil, facade(), nil, function()
			helpers.assert_eq(unbound[1].parameterValue, "")
			helpers.assert_nil(unbound[1].disabled, "only a program needs an admitted binding")
		end)
	end)

	helpers.it("sends the vocabulary, choices and translated editor strings", function()
		local ids = { "type_text", "press", "chord", "ask", "see", "speak", "run_program", "web" }
		local items = {}
		for index, id in ipairs(ids) do items[index] = row(id) end
		fields(items, "slot", facade(), nil, function(editor)
			helpers.assert_eq(editor.send_vocabulary, "vocabulary")
			helpers.assert_eq(editor.prompt_choices, "prompts")
			helpers.assert_eq(editor.default_count, 3)
			helpers.assert_eq(editor.vision_choices, "visions")
			helpers.assert_eq(editor.language_choices, "languages")
			helpers.assert_eq(editor.edit_current_label, "dialog.action_picker.edit_current")
			local strings = editor.parameter_strings
			local expected = {
				save = "button.save", back = "dialog.action_picker.back",
				captureKey = "dialog.action_picker.capture_key",
				captureShortcut = "dialog.action_picker.capture_shortcut",
				promptLabel = "dialog.action_picker.prompt_label", countLabel = "dialog.action_picker.count_label",
				countDefault = "dialog.action_picker.count_default",
				visionProviderLabel = "dialog.action_picker.vision_provider_label",
				visionModelLabel = "dialog.action_picker.vision_model_label",
				visionModelDefault = "dialog.action_picker.vision_model_default",
				visionModelRequired = "dialog.action_picker.vision_model_required",
				languageLabel = "dialog.action_picker.language_label",
				programExecutableLabel = "dialog.action_picker.program_executable",
				programArgumentsLabel = "dialog.action_picker.program_arguments",
				programAddLabel = "dialog.action_picker.program_add_argument",
				programRemoveLabel = "dialog.action_picker.program_remove_argument",
			}
			for key, value in pairs(expected) do helpers.assert_eq(strings[key], value, key) end
			helpers.assert_eq(strings.prompts, {
				send_text = "prompt type_text", send_key = "prompt press", send_shortcut = "prompt chord",
				llm_prompt = "prompt ask", llm_vision = "prompt see", llm_language = "prompt speak",
				program = "prompt run_program",
			}, "a kind the page does not edit gets no prompt")
			helpers.assert_eq(strings.errors.send_text, "error type_text")
			helpers.assert_eq(strings.errors.program, "error run_program")
			helpers.assert_nil(strings.errors.url)
		end)
	end)
end)

helpers.describe("action picker editor fields, part 2", function()
	helpers.it("grays a program row unless every admission condition holds", function()
		local healthy = { row("other_program") }
		fields(healthy, "slot", facade(), nil, function()
			helpers.assert_nil(healthy[1].disabled)
			helpers.assert_nil(healthy[1].hint)
		end)
		local cases = {
			runner = { options = { runner = { program_available = function() return "yes" end } } },
			broken = { options = { runner = { program_available = function() error("x") end } } },
			no_admission = { over = { program_admission_available = false } },
			admission = { over = { program_admission_available = function() return "yes" end } },
			no_support = { over = { program_binding_supported = false } },
			binding = { binding = "elsewhere" },
		}
		for name, case in pairs(cases) do
			local items = { row("other_program") }
			fields(items, case.binding or "slot", facade(case.over), case.options, function()
				helpers.assert_eq(items[1].disabled, true, name)
				helpers.assert_eq(items[1].hint, UNAVAILABLE, name)
			end)
		end
	end)

	helpers.it("explains a reserved program already bound to run_program", function()
		local value = '{"version":1,"executable":"/usr/bin/reserved","arguments":[]}'
		local items = { row("run_program"), row("other_program"), row("run_program") }
		local gestures = facade({ get_action_parameter = function() return value end })
		fields(items, "slot", gestures, nil, function()
			helpers.assert_eq(items[1].hint, UNAVAILABLE)
			helpers.assert_nil(items[1].disabled, "the program can still be replaced")
			helpers.assert_nil(items[2].hint)
		end)
		local kept = { row("run_program") }
		fields(kept, "slot", facade({ get_action_parameter = function() return "none" end,
			program_admission_available = false }), nil, function()
			helpers.assert_eq(kept[1].hint, UNAVAILABLE)
		end)
	end)

	helpers.it("gives nothing and says which port is missing", function()
		for _, name in ipairs(FACADE_NAMES) do
			local gestures = facade()
			gestures[name] = nil
			fields({ row("web") }, "slot", gestures, nil, function(editor, seen)
				helpers.assert_eq(editor, {}, name)
				helpers.assert_true(Fixture.logged(seen, "error", "The gestures facade has no " .. name), name)
			end)
		end
		for _, gestures in ipairs({ false, "facade" }) do
			fields({}, "slot", gestures, nil, function(editor) helpers.assert_eq(editor, {}) end)
		end
	end)
end)

helpers.describe("action picker rows that need the AI", function()
	local CATALOGUE = { actions = {
		agent = { requires = { "clipboard", "ai:on" } }, plain = { requires = { "clipboard" } }, bare = {},
	} }

	--- Marks three actions and a same-named group, with the AI on or off.
	local function marked(options, body)
		local items = { row("agent"), row("plain"), row("bare"), row("agent", "group"), row("unknown") }
		fields(items, "slot", facade(), options, function() body(items) end)
	end

	helpers.it("grays them with the reason while the AI is off", function()
		marked({ ai_off = true, catalogue = CATALOGUE }, function(items)
			helpers.assert_eq(items[1].disabled, true)
			helpers.assert_eq(items[1].hint, "dialog.action_picker.requires_ai")
			for index = 2, 5 do
				helpers.assert_nil(items[index].disabled, "row " .. index)
				helpers.assert_nil(items[index].hint, "row " .. index)
			end
		end)
	end)

	helpers.it("leaves them alone while the AI is on", function()
		marked({ catalogue = CATALOGUE }, function(items) helpers.assert_nil(items[1].disabled) end)
	end)

	helpers.it("grays nothing without a readable catalogue", function()
		for _, catalogue in ipairs({ true, {}, { actions = false } }) do
			marked({ ai_off = true, catalogue = catalogue }, function(items)
				helpers.assert_nil(items[1].disabled)
			end)
		end
	end)
end)
