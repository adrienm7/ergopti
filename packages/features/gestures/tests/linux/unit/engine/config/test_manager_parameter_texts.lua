--- tests/unit/gestures/engine/config/test_manager_parameter_texts.lua

--- ==============================================================================
--- MODULE: Gesture Parameter Texts
--- DESCRIPTION:
--- Each parameter kind asks and refuses with its own text, holds only a value
--- of that kind and shows it in the binding's label.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local URL = "https://example.org"

--- Doubles for the owners of the parameter vocabularies, over translations that
--- answer their key, so a text shows which entry it asked for.
local function doubles(texts)
	return {
		["core.i18n.engine.i18n"] = { get = function(key) return (texts or {})[key] or ("<" .. key .. ">") end },
		["shortcuts.engine.manager"] = {
			resolve_wrap_pair = function(value) return value == "()" and {} or nil end,
			get_wrap_pair_list = function() return {} end,
			parse_send_input = function(spec, value) return value == "good " .. spec and {} or nil end,
			send_vocabulary = function() return { text_max_code_points = 42 } end,
		},
		["keyboard.engine.wrap_pair"] = { describe = function() return "100% (a)" end },
		["platform.input.send_input"] = { describe_keys = function() return "Enter, Tab" end },
		["ai.engine.settings.profile_settings"] = {
			choices = function() return { { value = "a", label = "A" }, { value = "b", label = "B" } } end,
		},
		["ai.engine.prediction.vision_request"] = {
			backend_choices = function() return { { value = "v", label = "V" } } end,
		},
		["ai.engine.prediction.translation"] = {
			is_valid = function(target) return target == "fr" end,
			data = function() return { config = { max_language_bytes = 64 } } end,
		},
		["menu.engine.manifest_menu"] = {
			resolve_menu_ref = function(value) return value == "row" and {} or nil end,
		},
	}
end

local function with_texts(texts, body)
	Fixture.with_manager({ stubs = doubles(texts) }, body)
end

helpers.describe("gestures: each parameter kind asks and refuses with its own text", function()
	local PLAIN = {
		open_url = { "param_link", "param_err_url" },
		open_app = { "param_app", "param_err_app" },
		run_program = { "param_program", "param_err_program" },
		menu_command = { "param_menu_item", "param_err_menu_item" },
		open_path = { "param_path", "param_err_path" },
		run_workflow = { "param_workflow", "param_err_workflow" },
	}
	helpers.it("answers one prompt and one refusal per plain kind", function()
		with_texts(nil, function(manager)
			for action, keys in pairs(PLAIN) do
				helpers.assert_eq(manager.get_action_parameter_prompt(action), "<dialog.gestures." .. keys[1] .. ">")
				helpers.assert_eq(manager.get_action_parameter_error(action), "<dialog.gestures." .. keys[2] .. ">")
			end
			helpers.assert_eq(manager.get_action_parameter_prompt("search_web"), "<dialog.gestures.param_search_url>")
			helpers.assert_eq(manager.get_action_parameter_error("search_web"),
				"<dialog.gestures.param_err_url> <dialog.gestures.param_err_many_placeholders>")
			for action, key in pairs({ wrap_selection = "wrap_pair", llm_prompt_prediction = "llm_prompt",
				llm_screen_full = "llm_vision", llm_translate_selection = "llm_language" }) do
				helpers.assert_eq(manager.get_action_parameter_error(action), "<dialog.gestures.param_err_" .. key .. ">")
			end
			helpers.assert_eq(manager.get_action_parameter_prompt("run_command"), "<dialog.gestures.param_command>")
		end)
	end)

	helpers.it("puts the limit or the list in place of the placeholder", function()
		local texts = {}
		for _, key in ipairs({ "param_text", "param_key", "param_shortcut", "param_err_text", "param_err_key",
			"param_err_shortcut", "param_llm_prompt", "param_llm_vision", "param_llm_language",
			"param_err_command", "param_wrap_pair" }) do
			texts["dialog.gestures." .. key] = key .. " [{1}] 50%"
		end
		with_texts(texts, function(manager)
			local prompt, refusal = manager.get_action_parameter_prompt, manager.get_action_parameter_error
			helpers.assert_eq(prompt("send_text"), "param_text [42] 50%")
			helpers.assert_eq(prompt("send_key"), "param_key [Enter, Tab] 50%")
			helpers.assert_eq(prompt("send_shortcut"), "param_shortcut [Enter, Tab] 50%")
			helpers.assert_eq(refusal("send_text"), "param_err_text [42] 50%")
			helpers.assert_eq(refusal("send_shortcut"), "param_err_shortcut [42] 50%")
			helpers.assert_eq(prompt("llm_prompt_prediction"), "param_llm_prompt [a — A\nb — B] 50%")
			helpers.assert_eq(prompt("llm_screen_full"), "param_llm_vision [v — V] 50%")
			helpers.assert_eq(prompt("llm_translate_selection"), "param_llm_language [64] 50%")
			local limit = require("shortcuts.engine.actions.user_action_parameter").MAX_COMMAND_BYTES
			helpers.assert_eq(refusal("run_command"), "param_err_command [" .. limit .. "] 50%")
			helpers.assert_eq(prompt("wrap_selection"), "param_wrap_pair [100% (a)] 50%")
		end)
	end)

	helpers.it("keeps a text without a placeholder, listing the pairs under it", function()
		with_texts({ ["dialog.gestures.param_wrap_pair"] = "Pick a pair",
			["dialog.gestures.param_text"] = "Type" }, function(manager)
			helpers.assert_eq(manager.get_action_parameter_prompt("wrap_selection"), "Pick a pair\n100% (a)")
			helpers.assert_eq(manager.get_action_parameter_prompt("send_text"), "Type")
		end)
	end)

	helpers.it("raises for an action that takes no parameter", function()
		with_texts(nil, function(manager)
			local ok, failure = pcall(manager.get_action_parameter_prompt, "enter")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("no prompt for parameter kind 'nil'", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("gestures: a value fits its action's kind", function()
	helpers.it("admits and refuses per kind through the owner of that vocabulary", function()
		with_texts(nil, function(manager)
			local fits = manager.validate_action_parameter
			helpers.assert_eq(fits("enter", "anything"), true, "no parameter, nothing to check")
			for action, value in pairs({ wrap_selection = "()", send_text = "good text", send_key = "good key",
				send_shortcut = "good shortcut", menu_command = "row", llm_translate_selection = "fr",
				open_url = URL, search_web = URL .. "/?q=%s" }) do
				helpers.assert_eq(fits(action, value), true, action)
				helpers.assert_eq(fits(action, "bad"), false, action)
			end
		end)
	end)

	helpers.it("refuses rather than guesses when the shortcuts manager is missing", function()
		local stubs = doubles()
		stubs["shortcuts.engine.manager"] = {}
		Fixture.with_manager({ stubs = stubs }, function(manager, logs)
			helpers.assert_eq(manager.validate_action_parameter("wrap_selection", "()"), false)
			helpers.assert_eq(manager.validate_action_parameter("send_text", "good text"), false)
			helpers.assert_true(Fixture.logged(logs, "error", "The wrap-pair catalogue is unavailable"))
			local ok, failure = pcall(manager.get_action_parameter_prompt, "send_text")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("send-input vocabulary is unavailable", 1, true) ~= nil)
		end)
	end)

	helpers.it("splits a stored key at its action, keeping the binding's own separators", function()
		with_texts(nil, function(manager)
			local split = manager.split_action_parameter_key
			helpers.assert_eq({ split("keyboard__ctrl_k__open_url") }, { "keyboard__ctrl_k", "open_url" })
			helpers.assert_eq({ split("tap_3__search_web") }, { "tap_3", "search_web" })
			helpers.assert_eq({ split("tap_3__enter") }, {})
			helpers.assert_eq({ split(7) }, {})
		end)
	end)
end)

helpers.describe("gestures: the row and the label of a stored value", function()
	helpers.it("builds a row only for a current binding, a parameter action and a valid value", function()
		with_texts(nil, function(manager)
			local update = manager.action_parameter_update
			helpers.assert_eq(update("tap_3", "open_url", URL),
				{ section = "gesture_parameters", key = "tap_3__open_url", value = URL })
			helpers.assert_eq(update("keyboard__physical_ctrl_KeyA", "open_url", URL).key,
				"keyboard__physical_ctrl_KeyA__open_url")
			for _, refused in ipairs({ { "", "open_url", URL }, { "Tap 3", "open_url", URL },
				{ "removed_slot", "open_url", URL }, { "tap_3", "enter", URL }, { "tap_3", "open_url", "bad" },
				{ "tap_3", "open_url", 4 }, { "tap_3", 4, URL }, { 4, "open_url", URL } }) do
				helpers.assert_nil(update(refused[1], refused[2], refused[3]), tostring(refused[1]))
			end
			helpers.assert_eq(manager.get_all_action_parameters(), {}, "building a row changes nothing")
		end)
	end)

	helpers.it("shows a binding's value in its label, never a program's", function()
		with_texts({ ["sg_actions.open_url"] = "Open [link]", ["sg_actions.run_program"] = "Run [program]" },
			function(manager)
				local url_label = manager.get_action_label("open_url")
				local program_label = manager.get_action_label("run_program")
				helpers.assert_eq(manager.get_action_display_label("tap_9"), manager.get_action_label("none"))
				manager.set_action("tap_3", "open_url")
				helpers.assert_eq(manager.get_action_display_label("tap_3"), url_label)
				manager.set_action("tap_4", "run_program")
				manager.set_action_parameter("tap_4", "run_program",
					'{"version":1,"executable":"/usr/bin/true","arguments":[]}')
				helpers.assert_eq(manager.get_action_display_label("tap_4"), program_label)
				manager.set_action_parameter("tap_3", "open_url", URL)
				if url_label:find("%]$") then
					helpers.assert_eq(manager.get_action_display_label("tap_3"), (url_label:gsub("%[.-%]$", "[" .. URL .. "]")))
				end
			end)
	end)

	helpers.it("answers nothing for a binding since retired and offers its value for cleanup", function()
		local Outdated = require("settings.engine.migration.outdated")
		with_texts(nil, function(manager)
			local FAMILIES = { "tap_key__a", "keyboard__a", "script__a", "combination__a" }
			for _, binding in ipairs(FAMILIES) do
				manager.action_parameter_binding_fits = function() return nil end
				helpers.assert_eq(manager.set_action_parameter(binding, "open_url", URL), true)
				helpers.assert_eq(manager.get_action_parameter(binding, "open_url"), URL, "an unjudged binding keeps it")
				manager.action_parameter_binding_fits = function() return false, "retired here" end
				local reported = Outdated.collect_reports(function()
					helpers.assert_eq(manager.get_action_parameter(binding, "open_url"), "", binding)
					helpers.assert_eq(manager.get_action_parameter(binding, "search_web"), "", binding)
				end)
				helpers.assert_eq(reported, { ["gesture_parameters." .. binding .. "__open_url"] = true },
					"only a stored value is reported")
			end
		end)
	end)
end)
