--- _shared/tests/lua/ai/prediction/vision_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Screen Reading Behaviour Contract
--- DESCRIPTION:
--- States what the shared screen-reading logic promises to both Lua drivers: the
--- binding syntax it admits, the request body each API dialect receives, the
--- answer it reads back, and the calls it refuses. Expected values are literals.
--- ==============================================================================

local M = {}
local Vision = require("ai.engine.prediction.vision")

--- Builds a request spec with an image, then applies the overrides.
--- @param overrides table|nil Fields to replace; the string "absent" removes one.
--- @return table spec
local function spec_of(overrides)
	local spec = {
		model = "m1", system = "sys", text = "look", image = "QUJD", mime = "image/png",
		max_tokens = 77, think = "low",
	}
	for key, value in pairs(overrides or {}) do
		if value == "absent" then spec[key] = nil else spec[key] = value end
	end
	return spec
end

--- Registers the binding syntax cases.
--- @param helpers table Driver assertions and case registration.
local function run_binding(helpers)
	helpers.describe("Screen reading binding", function()
		helpers.it("admits a backend, optionally followed by a model", function()
			local cases = {
				{ "local", { backend = "local" } },
				{ "a1_b", { backend = "a1_b" } },
				{ "openai|gpt-4o mini", { backend = "openai", model = "gpt-4o mini" } },
				{ "local|x", { backend = "local", model = "x" } },
				{ "local|" .. string.rep("m", 200), { backend = "local", model = string.rep("m", 200) } },
			}
			for _, case in ipairs(cases) do
				local parsed, err = Vision.parse(case[1])
				helpers.assert_eq(parsed, case[2], case[1])
				helpers.assert_eq(err, nil, case[1] .. " has no reason")
				helpers.assert_eq(Vision.is_valid(case[1]), true, case[1])
			end
			helpers.assert_eq(Vision.LOCAL_BACKEND, "local", "the local server's id")
		end)

		helpers.it("refuses anything else and says why", function()
			local cases = {
				{ "no value", nil, "string" }, { "a number", 4, "string" },
				{ "empty", "", "backend" }, { "a leading digit", "1abc", "backend" },
				{ "a capital", "Local", "backend" }, { "a dash", "a-b", "backend" },
				{ "no backend", "|model", "backend" },
				{ "an empty model", "local|", "length" },
				{ "a 201 byte model", "local|" .. string.rep("m", 201), "length" },
				{ "a second separator", "local|a|b", "model name" },
				{ "a control byte", "local|a\1b", "model name" },
				{ "a leading space", "local| a", "model name" },
				{ "a trailing space", "local|a ", "model name" },
			}
			for _, case in ipairs(cases) do
				local parsed, err = Vision.parse(case[2])
				helpers.assert_eq(parsed, nil, case[1])
				helpers.assert_contains(tostring(err), case[3], case[1])
				helpers.assert_eq(Vision.is_valid(case[2]), false, case[1])
			end
		end)

		helpers.it("composes the value an editor collected", function()
			local cases = {
				{ "a typed model is trimmed", "openai", "  gpt-x ", "gpt-4o", "openai|gpt-x" },
				{ "a typed number is a model", "openai", 5, nil, "openai|5" },
				{ "empty keeps the default", "openai", "   ", "gpt-4o", "openai" },
				{ "nothing typed keeps the default", "openai", nil, "gpt-4o", "openai" },
				{ "no default needs a model", "groq", "", nil, "groq|" },
				{ "an empty default is none", "groq", "", "", "groq|" },
				{ "a default that is no name is none", "groq", "", 7, "groq|" },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(Vision.compose_parameter(case[2], case[3], case[4]), case[5], case[1])
			end
		end)

		helpers.it("runs the bound model, else the backend's default, else none", function()
			local config = { default_models = { ["local"] = "qwen" } }
			local cases = {
				{ "bound model wins", { backend = "local", model = "mine" }, config, "mine" },
				{ "a bound model needs no configuration", { backend = "local", model = "mine" }, nil, "mine" },
				{ "default of the backend", { backend = "local" }, config, "qwen" },
				{ "a backend without a default", { backend = "groq" }, config, nil },
				{ "no configuration", { backend = "local" }, nil, nil },
				{ "a configuration without defaults", { backend = "local" }, {}, nil },
				{ "defaults that are no table", { backend = "len" }, { default_models = "abc" }, nil },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(Vision.resolve_model(case[2], case[3]), case[4], case[1])
			end
		end)
	end)
end

--- Registers the request body of each dialect.
--- @param helpers table Driver assertions and case registration.
local function run_bodies(helpers)
	helpers.describe("Screen reading request bodies", function()
		local image_url = { url = "data:image/png;base64,QUJD" }
		local cases = {
			{ "openai with a screenshot", "openai", {}, {
				model = "m1", max_tokens = 77, stream = false, messages = {
					{ role = "system", content = "sys" },
					{ role = "user", content = {
						{ type = "text", text = "look" }, { type = "image_url", image_url = image_url },
					} },
				} } },
			{ "openai text only", "openai", { image = "absent" }, {
				model = "m1", max_tokens = 77, stream = false, messages = {
					{ role = "system", content = "sys" }, { role = "user", content = "look" },
				} } },
			{ "anthropic puts the screenshot first", "anthropic", {}, {
				model = "m1", max_tokens = 77, system = "sys", messages = { { role = "user", content = {
					{ type = "image", source = { type = "base64", media_type = "image/png", data = "QUJD" } },
					{ type = "text", text = "look" },
				} } } } },
			{ "anthropic text only", "anthropic", { image = "absent" }, {
				model = "m1", max_tokens = 77, system = "sys",
				messages = { { role = "user", content = { { type = "text", text = "look" } } } } } },
			{ "gemini puts the screenshot first", "gemini", {}, {
				system_instruction = { parts = { { text = "sys" } } },
				contents = { { role = "user", parts = {
					{ inline_data = { mime_type = "image/png", data = "QUJD" } }, { text = "look" },
				} } },
				generationConfig = { maxOutputTokens = 77 } } },
			{ "gemini text only", "gemini", { image = "absent" }, {
				system_instruction = { parts = { { text = "sys" } } },
				contents = { { role = "user", parts = { { text = "look" } } } },
				generationConfig = { maxOutputTokens = 77 } } },
			{ "ollama with a screenshot", "ollama", {}, {
				model = "m1", stream = false, think = "low", options = { num_predict = 77 },
				messages = {
					{ role = "system", content = "sys" },
					{ role = "user", content = "look", images = { "QUJD" } },
				} } },
			{ "ollama text only with thinking off", "ollama", { image = "absent", think = false }, {
				model = "m1", stream = false, think = false, options = { num_predict = 77 },
				messages = { { role = "system", content = "sys" }, { role = "user", content = "look" } } } },
			{ "the Agent API takes text", "perplexity_agent", { image = "absent", think = "absent" }, {
				model = "m1", input = "look", instructions = "sys", max_output_tokens = 77, stream = false } },
		}
		for _, case in ipairs(cases) do
			helpers.it(case[1], function()
				helpers.assert_eq(Vision.build_request(case[2], spec_of(case[3])), case[4])
				helpers.assert_eq(Vision.FORMATS[case[2]], true, case[2] .. " is listed")
			end)
		end

		helpers.it("only ollama needs a think value", function()
			for _, format in ipairs({ "openai", "anthropic", "gemini" }) do
				local body = Vision.build_request(format, spec_of({ think = "absent" }))
				helpers.assert_eq(type(body), "table", format)
			end
		end)
	end)
end

--- Registers the calls build_request() refuses.
--- @param helpers table Driver assertions and case registration.
local function run_refusals(helpers)
	helpers.describe("Screen reading refused requests", function()
		local cases = {
			{ "an unknown dialect", "mistral", {}, "unknown format mistral" },
			{ "no dialect", nil, {}, "unknown format nil" },
			{ "ollama without think", "ollama", { think = "absent" }, "think value" },
			{ "ollama with an empty think", "ollama", { think = "" }, "think value" },
			{ "ollama with think on", "ollama", { think = true }, "think value" },
			{ "an image that is no string", "openai", { image = 5 }, "base64 data" },
			{ "a false image", "openai", { image = false }, "base64 data" },
			{ "an empty image", "openai", { image = "" }, "base64 data" },
			{ "an image without mime type", "openai", { mime = "absent" }, "mime type" },
			{ "a screenshot for the Agent API", "perplexity_agent", {}, "carries no image" },
		}
		for _, case in ipairs(cases) do
			helpers.it("refuses " .. case[1], function()
				local ok, err = pcall(Vision.build_request, case[2], spec_of(case[3]))
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "vision.build_request: ")
				helpers.assert_contains(tostring(err), case[4])
			end)
		end
	end)
end

--- Registers the prompts sent and the answers read back.
--- @param helpers table Driver assertions and case registration.
local function run_text(helpers)
	helpers.describe("Screen reading prompts and answers", function()
		helpers.it("fills every language slot literally", function()
			helpers.assert_eq(Vision.fill_language("In {language}, {language}!", "100% %1"),
				"In 100% %1, 100% %1!")
		end)

		helpers.it("labels the transcription and asks for it", function()
			helpers.assert_eq(Vision.answer_user_text("a\nb"), "SCREEN:\na\nb")
			helpers.assert_eq(Vision.READ_USER_TEXT, "Transcribe this screenshot.")
		end)

		helpers.it("reads what follows the tag", function()
			local cases = {
				{ "several lines, trimmed", "intro\nSCREEN:  one\ntwo \n", "SCREEN:", "one\ntwo" },
				{ "any case", "Screen: x", "sCREEN:", "x" },
				{ "a tag is plain text", "A.: no (x): yes", "(x):", "yes" },
				{ "a dot is no wildcard", "AB: no A.: yes", "A.:", "yes" },
				{ "a bold label loses its closing marker", "**SCREEN:** hi", "SCREEN:", "hi" },
				{ "a bold label later in the block", "ok\n**SCREEN:**hi", "SCREEN:", "hi" },
				{ "bold content survives a plain label", "SCREEN:** hi", "SCREEN:", "** hi" },
				{ "a bold answer survives", "SCREEN: **hi**", "SCREEN:", "**hi**" },
				{ "a bold label keeps other markers", "**SCREEN: a**", "SCREEN:", "a**" },
				{ "no tag", "nothing here", "SCREEN:", nil },
				{ "nothing after the tag", "SCREEN:  \n ", "SCREEN:", nil },
				{ "no block", nil, "SCREEN:", nil },
				{ "a block that is no string", 12, "SCREEN:", nil },
				{ "no tag given", "text", nil, nil },
				{ "a tag that is no string", "a 5 b", 5, nil },
				{ "an empty tag", "text", "", nil },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(Vision.extract(case[2], case[3]), case[4], case[1])
			end
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	run_binding(helpers)
	run_bodies(helpers)
	run_refusals(helpers)
	run_text(helpers)
end

return M
