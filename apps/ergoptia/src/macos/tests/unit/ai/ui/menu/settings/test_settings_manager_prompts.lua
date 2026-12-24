--- tests/unit/ai/ui/menu/settings/test_settings_manager_prompts.lua

--- ==============================================================================
--- MODULE: LLM Setting Prompts
--- DESCRIPTION:
--- Pins every numeric prompt's dialog content, parsing, unit conversion,
--- published transaction, rejection feedback and reset.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.support.ai.ui.settings_manager_harness")

--- Replaces the transaction owner so each published request is observed.
local function capture(env)
	local requests = {}
	env.manager.apply_setting_transaction = function(o) requests[#requests + 1] = o; return "published" end
	return requests
end

local function assert_request(request, key, value, setter)
	helpers.assert_eq(request.key, key)
	helpers.assert_eq(request.value, value)
	helpers.assert_eq(request.runtime_fn, setter)
	helpers.assert_eq(request.publish_setting, true)
end

--- Runs one prompt with a typed answer.
local function prompt(method, raw, options, body)
	options = options or {}
	options.raw = raw
	H.run(options, function(env)
		local requests = capture(env)
		local result = env.manager[method]()
		body(env, requests, result)
	end)
end

local function assert_dialog(env, title, message, default)
	local p = env.prompts[1]
	helpers.assert_eq(p.title, title)
	helpers.assert_eq(p.message, message)
	helpers.assert_eq(p.default, default)
	helpers.assert_eq(p.ok, "button.ok")
	helpers.assert_eq(p.cancel, "common.cancel")
end

local NUMERIC = {
	{ method = "set_debounce", title = "menu.settings.delay_title", message = "DELAY(350)", default = "500",
		key = "llm_debounce", setter = "set_llm_debounce", raw = "200", value = 0.2 },
	{ method = "set_min_request_interval", title = "menu.settings.min_interval_title", message = "INTERVAL(500)",
		default = "250", key = "llm_min_request_interval", setter = "set_llm_min_request_interval", raw = "750", value = 0.75 },
	{ method = "set_max_words", title = "menu.settings.max_words_title", message = "menu.llm.max_words_prompt",
		default = "7", key = "llm_max_words", setter = "set_llm_max_words", raw = "10000", value = 10000 },
	{ method = "set_min_words", title = "menu.settings.min_words_title", message = "menu.llm.min_words_prompt",
		default = "2", key = "llm_min_words", setter = "set_llm_min_words", raw = "20", value = 20 },
	{ method = "set_temperature", title = "menu.settings.temperature_title",
		message = "menu.llm.temperature_prompt RESET(0.1)", default = "0.2", key = "llm_temperature",
		setter = "set_llm_temperature", raw = "1.3", value = 1.3 },
	{ method = "set_context_length", title = "menu.settings.context_length_title",
		message = "menu.llm.context_length_prompt RESET(1500)", default = "300", key = "llm_context_length",
		setter = "set_llm_context_length", raw = "80", value = 80 },
}

helpers.describe("LLM numeric prompts", function()
	for _, route in ipairs(NUMERIC) do
		helpers.it(route.method .. " shows the current value and publishes the typed one", function()
			prompt(route.method, route.raw, nil, function(env, requests, result)
				assert_dialog(env, route.title, route.message, route.default)
				helpers.assert_eq(#requests, 1)
				assert_request(requests[1], route.key, route.value, route.setter)
				helpers.assert_eq(result, "published")
				helpers.assert_eq(#env.notes, 0)
			end)
		end)

		helpers.it(route.method .. " does nothing when cancelled or the dialog fails", function()
			prompt(route.method, route.raw, { button = "common.cancel" }, function(env, requests, result)
				helpers.assert_eq(#requests, 0)
				helpers.assert_eq(result, nil)
				env.behaviour.prompt = function() error("dialog") end
				helpers.assert_eq(env.manager[route.method](), nil)
				env.behaviour.prompt = function() return nil end
				helpers.assert_eq(env.manager[route.method](), nil)
				helpers.assert_eq(#requests, 0)
			end)
		end)
	end
end)

helpers.describe("LLM debounce prompt", function()
	local state = function(value) return { state = { llm_debounce = value } } end

	helpers.it("shows the default when unset and the never label when negative", function()
		prompt("set_debounce", "", state(nil), function(env) assert_dialog(env, "menu.settings.delay_title", "DELAY(350)", "350") end)
		prompt("set_debounce", "", state("x"), function(env) helpers.assert_eq(env.prompts[1].default, "350") end)
		prompt("set_debounce", "", state(-1), function(env) helpers.assert_eq(env.prompts[1].default, "Never") end)
		prompt("set_debounce", "", state(0), function(env) helpers.assert_eq(env.prompts[1].default, "0") end)
		prompt("set_debounce", "", state(1.2349), function(env) helpers.assert_eq(env.prompts[1].default, "1234") end)
	end)

	helpers.it("resets on a blank answer and reads the never word case-insensitively", function()
		prompt("set_debounce", "  ", nil, function(_, requests)
			assert_request(requests[1], "llm_debounce", 0.35, "set_llm_debounce")
		end)
		prompt("set_debounce", "NEVER", nil, function(_, requests)
			assert_request(requests[1], "llm_debounce", -1, "set_llm_debounce")
		end)
		prompt("set_debounce", "-1", nil, function(_, requests)
			assert_request(requests[1], "llm_debounce", -1, "set_llm_debounce")
		end)
		prompt("set_debounce", "50", nil, function(_, requests)
			assert_request(requests[1], "llm_debounce", 0.05, "set_llm_debounce")
		end)
	end)

	helpers.it("refuses a typed value outside the schema and publishes nothing", function()
		for _, raw in ipairs({ "49", "10001", "0", "abc" }) do
			prompt("set_debounce", raw, nil, function(env, requests, result)
				helpers.assert_eq(result, false, raw)
				helpers.assert_eq(#requests, 0)
				helpers.assert_eq(#env.notes, 1)
				helpers.assert_eq(env.notes[1].title, "menu.settings.delay_title")
				helpers.assert_eq(env.notes[1].kind, "warning")
			end)
		end
	end)

	helpers.it("rejects an out-of-range default with visible feedback", function()
		for _, default in ipairs({ -5, -1.5 }) do
			prompt("set_debounce", "", { defaults = { llm_debounce = default } }, function(env, requests, result)
				helpers.assert_eq(result, false)
				helpers.assert_eq(#requests, 0)
				helpers.assert_eq(env.notes[1].title, "menu.settings.delay_title")
				helpers.assert_eq(env.notes[1].body, "numeric_prompt.out_of_range")
				helpers.assert_eq(env.notes[1].kind, "warning")
				helpers.assert_true(env.logged("warn Invalid numeric input provided."))
			end)
		end
		prompt("set_debounce", "", { defaults = { llm_debounce = -1 } }, function(_, requests)
			assert_request(requests[1], "llm_debounce", -1, "set_llm_debounce")
		end)
	end)

	helpers.it("logs a refused or failing rejection notification", function()
		for _, answer in ipairs({ function() return false end, function() error("x") end, function() return nil end }) do
			prompt("set_debounce", "", { defaults = { llm_debounce = -5 } }, function(env)
				env.behaviour.notify = answer
				env.clear()
				helpers.assert_eq(env.manager.set_debounce(), false)
				helpers.assert_true(env.logged("warn Numeric input rejection notification was refused."))
				helpers.assert_eq(env.labels[1], "Numeric input rejection notification")
				env.clear()
				env.raw = "abc"
				helpers.assert_eq(env.manager.set_debounce(), false)
				helpers.assert_true(env.logged("warn Numeric input rejection notification was refused."))
				helpers.assert_true(env.logged("warn Numeric input for llm.trigger.debounce_ms refused (wrong_type)."))
				helpers.assert_eq(env.labels[1], "Numeric input rejection notification")
			end)
		end
		prompt("set_debounce", "abc", nil, function(env)
			helpers.assert_true(not env.logged("warn Numeric input rejection notification was refused."))
		end)
	end)
end)

helpers.describe("LLM minimum request interval prompt", function()
	helpers.it("shows the default when unset, in milliseconds", function()
		prompt("set_min_request_interval", "", { state = {} }, function(env, requests)
			helpers.assert_eq(env.prompts[1].default, "500")
			assert_request(requests[1], "llm_min_request_interval", 0.5, "set_llm_min_request_interval")
		end)
		prompt("set_min_request_interval", "x", { state = { llm_min_request_interval = 0.0009 } }, function(env)
			helpers.assert_eq(env.prompts[1].default, "0")
		end)
	end)

	helpers.it("refuses a typed value outside the schema", function()
		for _, raw in ipairs({ "10001", "-1", "abc" }) do
			prompt("set_min_request_interval", raw, nil, function(env, requests, result)
				helpers.assert_eq(result, false)
				helpers.assert_eq(#requests, 0)
				helpers.assert_eq(env.notes[1].title, "menu.settings.min_interval_title")
			end)
		end
	end)

	helpers.it("accepts a zero default and rejects a negative one", function()
		prompt("set_min_request_interval", "", { defaults = { llm_min_request_interval = 0 } }, function(_, requests)
			assert_request(requests[1], "llm_min_request_interval", 0, "set_llm_min_request_interval")
		end)
		prompt("set_min_request_interval", "", { defaults = { llm_min_request_interval = -1 } }, function(env, requests, result)
			helpers.assert_eq(result, false)
			helpers.assert_eq(#requests, 0)
			helpers.assert_eq(env.notes[1].title, "menu.settings.min_interval_title")
			helpers.assert_eq(env.notes[1].body, "numeric_prompt.out_of_range")
		end)
	end)
end)

helpers.describe("LLM word count prompts", function()
	helpers.it("shows the neutral count when unset or not positive", function()
		for _, case in ipairs({ { nil, "0", "1" }, { 0, "0", "1" }, { -3, "0", "1" }, { 1, "1", "1" }, { "x", "0", "1" } }) do
			prompt("set_max_words", "1", { state = { llm_max_words = case[1] } }, function(env)
				helpers.assert_eq(env.prompts[1].default, case[2])
			end)
			prompt("set_min_words", "1", { state = { llm_min_words = case[1] } }, function(env)
				helpers.assert_eq(env.prompts[1].default, case[3])
			end)
		end
		prompt("set_min_words", "1", { state = { llm_min_words = 5 } }, function(env)
			helpers.assert_eq(env.prompts[1].default, "5")
		end)
	end)

	helpers.it("refuses a blank or out-of-schema count without publishing", function()
		for _, case in ipairs({ { "set_max_words", "" }, { "set_max_words", "10001" }, { "set_min_words", "" },
			{ "set_min_words", "21" }, { "set_min_words", "0" } }) do
			prompt(case[1], case[2], nil, function(env, requests, result)
				helpers.assert_eq(result, false, case[1] .. " " .. case[2])
				helpers.assert_eq(#requests, 0)
				helpers.assert_eq(#env.notes, 1)
			end)
		end
		prompt("set_max_words", "0", nil, function(_, requests)
			assert_request(requests[1], "llm_max_words", 0, "set_llm_max_words")
		end)
	end)
end)

helpers.describe("LLM temperature and context prompts", function()
	helpers.it("falls back to the default, then zero, for an unset current value", function()
		prompt("set_temperature", "0.5", { state = {} }, function(env)
			helpers.assert_eq(env.prompts[1].default, "0.1")
		end)
		H.run({ state = { llm_temperature = "x" }, raw = "", defaults = { llm_temperature = "none" } }, function(env)
			local requests = capture(env)
			env.manager.set_temperature()
			helpers.assert_eq(env.prompts[1].default, "0")
			assert_request(requests[1], "llm_temperature", 0, "set_llm_temperature")
		end)
	end)

	helpers.it("resets to the default on a blank answer", function()
		prompt("set_temperature", " ", nil, function(_, requests)
			assert_request(requests[1], "llm_temperature", 0.1, "set_llm_temperature")
		end)
	end)

	helpers.it("refuses a context default beyond the retention limit before publishing", function()
		prompt("set_context_length", "", { defaults = { llm_context_length = 5000 } }, function(env, requests, result)
			helpers.assert_eq(result, false)
			helpers.assert_eq(#requests, 0)
			helpers.assert_eq(env.notes[1].title, "menu.settings.context_length_title")
			helpers.assert_eq(env.notes[1].body, "numeric_prompt.out_of_range")
		end)
	end)

	helpers.it("debug-logs the opening of the prompt", function()
		prompt("set_temperature", "0.5", nil, function(env)
			helpers.assert_true(env.logged("debug Opening numeric prompt for llm_temperature…"))
		end)
	end)
end)

helpers.describe("LLM setting resets", function()
	local routes = {
		{ "reset_debounce", "llm_debounce", 0.35, "set_llm_debounce" },
		{ "reset_min_request_interval", "llm_min_request_interval", 0.5, "set_llm_min_request_interval" },
		{ "reset_max_words", "llm_max_words", 20, "set_llm_max_words" },
		{ "reset_min_words", "llm_min_words", 4, "set_llm_min_words" },
		{ "reset_temperature", "llm_temperature", 0.1, "set_llm_temperature" },
		{ "reset_context_length", "llm_context_length", 1500, "set_llm_context_length" },
	}
	for _, route in ipairs(routes) do
		helpers.it(route[1] .. " publishes the shared default", function()
			H.run({}, function(env)
				local requests = capture(env)
				helpers.assert_eq(env.manager[route[1]](), "published")
				helpers.assert_eq(#env.prompts, 0)
				assert_request(requests[1], route[2], route[3], route[4])
			end)
		end)
	end

	helpers.it("debug-logs the reset", function()
		H.run({}, function(env)
			capture(env)
			env.manager.reset_max_words()
			helpers.assert_true(env.logged("debug Resetting llm_max_words to default value…"))
		end)
	end)
end)

helpers.describe("LLM prompt defaults and refusals", function()
	helpers.it("converts the shared defaults to whole milliseconds in the message", function()
		prompt("set_debounce", "", { defaults = { llm_debounce = 2 }, state = { llm_debounce = 3 } }, function(env)
			helpers.assert_eq(env.prompts[1].message, "DELAY(2000)")
			helpers.assert_eq(env.prompts[1].default, "3000")
		end)
		prompt("set_min_request_interval", "", { defaults = { llm_min_request_interval = 3 },
			state = { llm_min_request_interval = 2 } }, function(env)
			helpers.assert_eq(env.prompts[1].message, "INTERVAL(3000)")
			helpers.assert_eq(env.prompts[1].default, "2000")
		end)
	end)

	helpers.it("answers false with the prompt's own title when a typed value is refused", function()
		for _, case in ipairs({
			{ "set_temperature", "9", "menu.settings.temperature_title" },
			{ "set_context_length", "9999", "menu.settings.context_length_title" },
			{ "set_max_words", "10001", "menu.settings.max_words_title" },
			{ "set_min_words", "21", "menu.settings.min_words_title" },
		}) do
			prompt(case[1], case[2], nil, function(env, requests, result)
				helpers.assert_eq(result, false, case[1])
				helpers.assert_eq(#requests, 0)
				helpers.assert_eq(env.notes[1].title, case[3])
			end)
		end
	end)

	helpers.it("stays quiet when the rejection notification is delivered", function()
		prompt("set_debounce", "", { defaults = { llm_debounce = -5 } }, function(env)
			helpers.assert_true(not env.logged("warn Numeric input rejection notification was refused."))
		end)
	end)
end)
