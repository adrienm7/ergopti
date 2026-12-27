--- tests/unit/gestures/engine/actions/dispatch/test_parameter_texts.lua

--- ==============================================================================
--- MODULE: What a binding editor says about a value
--- DESCRIPTION:
--- Every kind of value has its own question and its own refusal, and accepts only
--- what its action can use. The choices offered for the prompts, the vision
--- backends and the languages come from their owners, in their order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local it, eq = Dispatch.it, helpers.assert_eq

local KEYS = "enter, tab, f1…f3"
local VOCABULARY = [[{ "text_max_code_points": 12, "modifiers": [ { "id": "cmd" } ],
	"keys": [ { "id": "enter" }, { "id": "tab" }, { "id": "f1" }, { "id": "f2" }, { "id": "f3" } ] }]]

--- Where a translation places the detail: first, inside, or nowhere.
local TEMPLATES = {
	{ "first", function(key) return "{1} for " .. key end, function(key, detail) return detail .. " for " .. key end },
	{ "inside", function(key) return key .. " (%s): {1}." end, function(key, detail) return key .. " (%s): " .. detail .. "." end },
	{ "nowhere", function(key) return key end, function(key, detail) return key .. "\n" .. detail end },
}

--- Replaces the shared vocabulary file and counts its reads.
local function use_vocabulary(world, text)
	local files = package.loaded["core.fs.adapters.file_system"]
	world.vocabulary, world.reads = text, 0
	files.read = function(path)
		if not path:find("shortcuts/data/actions/send_keys.json", 1, true) then return nil end
		world.reads = world.reads + 1
		return world.vocabulary
	end
end

--- Installs the AI owners the choices are read from.
local function use_ai_owners()
	package.loaded["ai.engine"] = {
		BUILTIN_PROFILES = { { id = "rewrite", label = "Rewrite {n}" }, { id = "fix", label = "Fix" } },
		get_user_profiles = function()
			return { { id = "mine", label = "Mine {n}" }, { id = 5, label = "Numbered" }, { id = "nameless" } }
		end,
	}
	package.loaded["ai.ui.menu.profile_label"] = {
		format = function(label, count) return (label:gsub("{n}", tostring(count))) end,
	}
	package.loaded["ai.engine.prediction.engine"] = {
		get_llm_runtime_setting = function(key) return key == "llm_num_predictions", 3 end,
	}
	package.loaded["ai.engine.api.remote"] = {
		PROVIDER_ORDER = { "claude", "words_only", "other" },
		PROVIDERS = {
			claude = { format = "anthropic", label = "Claude" }, other = { format = "openai", label = "Other" },
			words_only = { format = "backboard", label = "Words" }, studio = { format = "openai", label = "Studio" },
		},
	}
	package.loaded["ai.engine.local_servers.local_servers"] = { detected = function() return { "studio" } end }
	package.loaded["ai.engine.prediction.screen_answer"] = {
		config = function() return { default_models = { ["local"] = "eyes", claude = "sonnet" } } end,
	}
	package.loaded["ai.engine.prediction.selection_translation"] = {
		config = function() return { max_language_bytes = 64 } end,
		is_valid = function(value) return value == "fr" end,
		choices = function() return { { value = "ui", label = "Interface" } } end,
	}
	package.loaded["menu.engine.manifest_menu"] = {
		resolve_menu_ref = function(value) return value == "script.reload" and {} or nil end,
	}
end

local PROMPTS = "rewrite — Rewrite 3\nfix — Fix\nmine — Mine 3\nnameless — menu.profiles.custom_profile_label 3"
local VISION = "local — llm.vision.local_backend\nstudio — Studio\nclaude — Claude\nother — Other"
local COMMAND = '{"version":1,"command":"ls","mode":"hidden","output":"none"}'
local SHORTCUT = '{"version":1,"id":"11111111-1111-1111-1111-111111111111","name":"A","input":"none","output":"none"}'

-- Per action: its question, the detail it names, its refusal, the detail it
-- names, a value it takes and one it refuses.
local KINDS = {
	{ "open_url", "param_link", nil, "param_err_url", nil, "https://a.example", "a.example" },
	{ "open_app", "param_app", nil, "param_err_app", nil, "com.apple.Safari", "" },
	{ "run_program", "param_program", nil, "param_err_program", nil,
		'{"version":1,"executable":"/bin/ls","arguments":[]}', "ls" },
	{ "menu_command", "param_menu_item", nil, "param_err_menu_item", nil, "script.reload", "script.gone" },
	{ "run_command", "param_command", nil, "param_err_command", "4096", COMMAND, "ls" },
	{ "open_path", "param_path", nil, "param_err_path", nil, "/tmp", "tmp" },
	{ "run_apple_shortcut", "param_apple_shortcut", nil, "param_err_apple_shortcut", nil, SHORTCUT, "A" },
	{ "run_workflow", "param_workflow", nil, "param_err_workflow", nil, "morning", "in the morning" },
	{ "send_text", "param_text", "12", "param_err_text", "12", "hello", "more than twelve letters" },
	{ "send_key", "param_key", KEYS, "param_err_key", "12", "tab", "nowhere" },
	{ "send_shortcut", "param_shortcut", KEYS, "param_err_shortcut", "12", "cmd+tab", "tab" },
	{ "llm_prompt_prediction", "param_llm_prompt", PROMPTS, "param_err_llm_prompt", nil, "rewrite|2", "" },
	{ "llm_screen_full", "param_llm_vision", VISION, "param_err_llm_vision", nil, "local", "" },
	{ "llm_translate_selection", "param_llm_language", "64", "param_err_llm_language", nil, "fr", "nowhere" },
	{ "wrap_selection", "param_wrap_pair", "(…)   «…»", "param_err_wrap_pair", nil, "(", "no pair" },
}

helpers.describe("each kind of value", function()
	for _, template in ipairs(TEMPLATES) do
		it("has its own question and refusal, the detail placed " .. template[1], function(world)
			use_vocabulary(world, VOCABULARY)
			use_ai_owners()
			-- The plain texts hold no {1}; only a text with a detail is a template.
			local with_detail = {}
			for _, kind in ipairs(KINDS) do
				with_detail["dialog.gestures." .. kind[2]] = kind[3] ~= nil
				with_detail["dialog.gestures." .. kind[4]] = kind[5] ~= nil
			end
			package.loaded["core.i18n.engine.i18n"].get = function(key)
				return with_detail[key] and template[2](key) or key
			end
			for _, kind in ipairs(KINDS) do
				local question, refusal = "dialog.gestures." .. kind[2], "dialog.gestures." .. kind[4]
				eq(world.actions.parameter_prompt(kind[1]), kind[3] and template[3](question, kind[3]) or question)
				eq(world.actions.parameter_error(kind[1]), kind[5] and template[3](refusal, kind[5]) or refusal)
			end
			eq(world.actions.parameter_prompt("search_web"), "dialog.gestures.param_search_url")
			eq(world.actions.parameter_error("search_web"),
				"dialog.gestures.param_err_url dialog.gestures.param_err_many_placeholders")
		end)
	end

	it("takes only the values its action can use", function(world)
		use_vocabulary(world, VOCABULARY)
		use_ai_owners()
		for _, kind in ipairs(KINDS) do
			eq(world.actions.validate_action_parameter(kind[1], kind[6]), true, kind[1])
			eq(world.actions.validate_action_parameter(kind[1], kind[7]), false, kind[1])
			eq(world.actions.validate_action_parameter(kind[1], nil), false, kind[1])
		end
		eq(world.actions.validate_action_parameter("search_web", "https://a.example/?q=%s"), true)
		eq(world.actions.validate_action_parameter("search_web", "https://a.example/"), false)
	end)

	it("stops at a kind no driver code knows", function(world)
		package.loaded["_generated.action_catalogue"].actions.open_url.parameter = "mystery"
		local ok, reason = pcall(world.actions.parameter_prompt, "open_url")
		eq(ok, false)
		helpers.assert_contains(reason, "gestures/actions: no prompt for parameter kind 'mystery'.")
		ok, reason = pcall(world.actions.validate_action_parameter, "open_url", "https://a.example")
		eq(ok, false)
		helpers.assert_contains(reason, "gestures/actions: no validator for parameter kind 'mystery'.")
	end)
end)

helpers.describe("the send-input vocabulary", function()
	it("is read once", function(world)
		use_vocabulary(world, VOCABULARY)
		local first = world.actions.send_vocabulary()
		eq(first.text_max_code_points, 12)
		eq(rawequal(world.actions.send_vocabulary(), first), true)
		eq(world.reads, 1)
	end)

	it("stops the action with the file to repair, until the file is repaired", function(world)
		for _, broken in ipairs({ false, "{ broken", "42", (VOCABULARY:gsub('"keys"', '"other"')),
			(VOCABULARY:gsub('"modifiers"', '"other"')), (VOCABULARY:gsub("12", '"12"')) }) do
			use_vocabulary(world, broken or nil)
			local ok, reason = pcall(world.actions.send_vocabulary)
			eq(ok, false, tostring(broken))
			helpers.assert_contains(reason, "the send-input vocabulary is unreadable at ")
			helpers.assert_contains(reason, "shortcuts/data/actions/send_keys.json")
		end
		use_vocabulary(world, VOCABULARY)
		eq(#world.actions.send_vocabulary().keys, 5)
	end)
end)

helpers.describe("the wrap pairs", function()
	it("resolve a catalogue symbol to its two sides", function(world)
		eq({ world.actions.wrap_pair_for("»") }, { "« ", " »" })
		eq({ world.actions.wrap_pair_for("<<|>>") }, { "<<", ">>" })
	end)

	for _, case in ipairs({ { "cannot be loaded" }, { "is not a table", "broken owner" }, { "is a number", 42 },
		{ "has no pairs", {} } }) do
		it("keep only custom pairs, and say why, when the text owner " .. case[1], function(world)
			local name = "shortcuts.engine.actions.text"
			package.loaded[name] = case[2]
			package.preload[name] = function() error("missing text owner") end
			local catalogue, custom = world.actions.wrap_pair_for("("), world.actions.wrap_pair_for("<<|>>")
			local question = world.actions.parameter_prompt("wrap_selection")
			package.preload[name] = nil
			eq({ catalogue or "none", custom }, { "none", "<<" })
			eq(question, "dialog.gestures.param_wrap_pair\n")
			eq(world.logged("error", "wrap-pair catalogue is unavailable",
				case[2] == nil and "missing text owner" or tostring(case[2])), 3)
		end)
	end
end)

helpers.describe("the choices offered", function()
	it("are the AI menu's prompts, with its count", function(world)
		use_ai_owners()
		eq(world.actions.llm_prompt_choices(), {
			{ value = "rewrite", label = "Rewrite 3" }, { value = "fix", label = "Fix" },
			{ value = "mine", label = "Mine 3" },
			{ value = "nameless", label = "menu.profiles.custom_profile_label 3" },
		})
	end)

	for _, case in ipairs({ { "is unknown", false, 3 }, { "is not a number", true, "3" } }) do
		it("stop when the prediction count " .. case[1], function(world)
			use_ai_owners()
			package.loaded["ai.engine.prediction.engine"].get_llm_runtime_setting = function()
				return case[2], case[3]
			end
			local ok, reason = pcall(world.actions.llm_prompt_default_count)
			eq(ok, false)
			helpers.assert_contains(reason, "the prediction engine has no prediction count")
		end)
	end

	it("are the vision backends that answer, each with its default model", function(world)
		use_ai_owners()
		local expected = {
			{ value = "local", label = "llm.vision.local_backend", defaultModel = "eyes" },
			{ value = "studio", label = "Studio", defaultModel = "" },
			{ value = "claude", label = "Claude", defaultModel = "sonnet" },
			{ value = "other", label = "Other", defaultModel = "" },
		}
		eq(world.actions.llm_vision_choices(), expected)
		package.loaded["ai.engine.prediction.screen_answer"].config = function() return { default_models = {} } end
		eq(world.actions.llm_vision_choices()[1].defaultModel, "")
	end)

	it("are the translation owner's languages", function(world)
		use_ai_owners()
		eq(world.actions.llm_language_choices(), { { value = "ui", label = "Interface" } })
	end)
end)
