--- tests/unit/ai/engine/prediction/pipeline/test_prompt_builder_request_shape.lua

--- ==============================================================================
--- MODULE: Prompt Builder Request Shape
--- DESCRIPTION:
--- The macOS adapter renames the shared builder's fields for the prediction
--- engine and refuses a context that cannot be asked about. A setting dropped or
--- crossed on the way would silently change every request.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local BUILDER = "ai.engine.prediction.prompt_builder"
local LOGGER = "core.logger.engine.logger"

--- Loads the real builder over the real shared module and a recording logger.
--- @param callback function Receives the builder and the recorded lines.
local function with_builder(callback)
	helpers.with_fresh_modules({ BUILDER, LOGGER }, function()
		local logger, lines = LogFixture.new()
		package.loaded[LOGGER] = logger
		callback(require(BUILDER), lines)
	end)
end

--- One configuration whose every value differs from the shared defaults.
--- @param overrides table|nil Values to replace.
--- @return table config
local function config(overrides)
	local base = { max_words = 7, min_words = 3, num_predictions = 4, temperature = 0.35,
		auto_raise_temperature = false, language = "de", context_window_chars = 0 }
	for key, value in pairs(overrides or {}) do base[key] = value end
	return base
end

helpers.describe("prompt builder request shape", function()
	helpers.it("maps every request field the engine reads", function()
		with_builder(function(Prompt)
			local values = table.pack(Prompt.build("one two three four five six", config(), nil, false))
			helpers.assert_eq(values.n, 3)
			helpers.assert_eq(values[1], {
				tail = "two three four five six",
				context_buffer = "one two three four five six",
				max_tokens = 52,
				req_temperature = 0.35,
				num_preds = 4,
			})
			helpers.assert_nil(values[2])
			helpers.assert_eq(values[3], "one two three four five six\ntwo three four five six")
		end)
	end)

	helpers.it("raises the temperature only when the setting asks for it", function()
		with_builder(function(Prompt)
			local raised = Prompt.build("one two", config({ auto_raise_temperature = true, num_predictions = 3,
				temperature = 0.25 }), nil, false)
			helpers.assert_eq(raised.req_temperature, 0.45)
			local kept = Prompt.build("one two", config({ num_predictions = 3, temperature = 0.25 }), nil, false)
			helpers.assert_eq(kept.req_temperature, 0.25)
		end)
	end)

	helpers.it("caps the context to the configured window but signs the whole buffer", function()
		with_builder(function(Prompt)
			local params, _, signature = Prompt.build("alpha beta gamma",
				config({ context_window_chars = 5 }), nil, false)
			helpers.assert_eq(params.context_buffer, "gamma")
			helpers.assert_eq(params.tail, "alpha beta gamma")
			helpers.assert_eq(signature, "alpha beta gamma\nalpha beta gamma")
		end)
	end)
end)

helpers.describe("prompt builder settings hand-over", function()
	helpers.it("hands the word floor and the language to the shared builder", function()
		-- Neither comes back in the engine shape, so the shared port is the only
		-- place a dropped setting shows. The real builder still computes the answer.
		local Core = require("ai.engine.prediction.prompt_builder_core")
		local real, received = Core.build_params, nil
		local ok, err = pcall(function()
			Core.build_params = function(buffer, settings)
				received = settings
				return real(buffer, settings)
			end
			with_builder(function(Prompt) Prompt.build("one two", config(), nil, false) end)
		end)
		Core.build_params = real
		if not ok then error(err, 0) end
		helpers.assert_eq(received, { max_words = 7, min_words = 3, num_predictions = 4, temperature = 0.35,
			auto_raise_temp = false, language = "de", context_window_chars = 0 })
	end)
end)

helpers.describe("prompt builder refusals", function()
	helpers.it("refuses an empty context with its reason and no signature", function()
		with_builder(function(Prompt, lines)
			for _, buffer in ipairs({ "", "  \n" }) do
				local values = table.pack(Prompt.build(buffer, config(), nil, false))
				helpers.assert_eq(values.n, 3)
				helpers.assert_nil(values[1])
				helpers.assert_eq(values[2], "empty buffer")
				helpers.assert_nil(values[3])
			end
			helpers.assert_eq(#lines, 0, "a refused request is not announced as accepted")
		end)
	end)

	helpers.it("refuses a context that is not valid UTF-8", function()
		with_builder(function(Prompt)
			local params, reason, signature = Prompt.build("abc\xff\xfe", config(), nil, false)
			helpers.assert_nil(params)
			helpers.assert_eq(reason, "context is not valid UTF-8")
			helpers.assert_nil(signature)
		end)
	end)

	helpers.it("returns no signature with a too short or unchanged context", function()
		with_builder(function(Prompt)
			local short = table.pack(Prompt.build("a", config(), nil, false))
			helpers.assert_eq({ short.n, short[2], short[3] == nil }, { 3, "context too short (1 chars)", true })
			local same = table.pack(Prompt.build("one two", config(), "one two\none two", false))
			helpers.assert_eq({ same.n, same[2], same[3] == nil }, { 3, "buffer unchanged (freshness)", true })
		end)
	end)

	helpers.it("accepts the shortest context that says something, counted in characters", function()
		with_builder(function(Prompt)
			helpers.assert_not_nil(Prompt.build("ab", config(), nil, false))
			helpers.assert_nil(Prompt.build("é", config(), nil, false), "two bytes are one character")
		end)
	end)

	helpers.it("accepts an edit made before an unchanged tail", function()
		with_builder(function(Prompt)
			local _, _, before = Prompt.build("A one two three four five", config(), nil, false)
			local params = Prompt.build("B one two three four five", config(), before, false)
			helpers.assert_not_nil(params, "only the tail is the same: the context changed")
		end)
	end)
end)

helpers.describe("prompt builder forced requests", function()
	helpers.it("lets a forced request through every guard and still signs it", function()
		with_builder(function(Prompt, lines)
			local params, reason, signature = Prompt.build("", config(), "\n", true)
			helpers.assert_eq(params.context_buffer, "")
			helpers.assert_eq(params.tail, "")
			helpers.assert_nil(reason)
			helpers.assert_eq(signature, "\n")
			-- The diagnostic must tell a forced request from one the guards admitted.
			Prompt.build("one two", config(), nil, false)
			local tag = "ai.engine.prediction.prompt_builder_core"
			helpers.assert_eq(lines, {
				{ level = "debug", tag = tag, text = "Force-trigger: freshness guard bypassed." },
				{ level = "debug", tag = tag, text = "Request signature accepted." },
			})
		end)
	end)
end)
