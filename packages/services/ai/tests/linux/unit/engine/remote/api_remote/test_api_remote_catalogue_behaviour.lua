--- tests/unit/ai/engine/remote/api_remote/test_api_remote_catalogue_behaviour.lua

--- ==============================================================================
--- MODULE: Remote Provider Catalogue Validation
--- DESCRIPTION:
--- Drives parse_catalogue with documents at every validation boundary (provider
--- descriptors, per-model extras, connectivity probes) and checks which uses
--- and typed-question routes a provider of each format offers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

--- A valid descriptor, overridden field by field.
--- @param overrides table|nil A false value removes the field.
--- @return table
local function descriptor(overrides)
	local desc = { label = "Label", base_url = "https://host.example/v1", default_model = "model-a", format = "openai" }
	for key, value in pairs(overrides or {}) do
		desc[key] = value
		if value == false then desc[key] = nil end
	end
	return desc
end

--- Parses a catalogue of the given providers, in order.
--- @param remote table
--- @param order table
--- @param providers table
--- @param extra table|nil Other root keys.
--- @return table catalogue, boolean admitted
local function parse(remote, order, providers, extra)
	local root = { provider_order = order, providers = providers }
	for key, value in pairs(extra or {}) do root[key] = value end
	return remote.parse_catalogue(Json.encode(root))
end

--- Whether one descriptor under one id is admitted.
--- @param remote table
--- @param id string
--- @param desc table
--- @return boolean
local function admits(remote, id, desc)
	local catalogue = parse(remote, { id }, { [id] = desc })
	return catalogue.providers[id] ~= nil
end

helpers.describe("api_remote catalogue: provider descriptors", function()

	helpers.it("refuses a missing or non-string field and a blank label or unknown format", function()
		World.run(function(remote)
			helpers.assert_eq(admits(remote, "p", descriptor()), true)
			for _, key in ipairs({ "label", "base_url", "default_model", "format" }) do
				helpers.assert_eq(admits(remote, "p", descriptor({ [key] = false })), false, key .. " is required")
				helpers.assert_eq(admits(remote, "p", descriptor({ [key] = 7 })), false, key .. " must be text")
			end
			helpers.assert_eq(admits(remote, "p", descriptor({ label = "  " })), false)
			helpers.assert_eq(admits(remote, "p", descriptor({ format = "soap" })), false)
		end)
	end)

	helpers.it("needs a URL and a model except for the generic entry and account templates", function()
		World.run(function(remote)
			helpers.assert_eq(admits(remote, "p", descriptor({ base_url = " " })), false)
			helpers.assert_eq(admits(remote, "p", descriptor({ default_model = " " })), false)
			helpers.assert_eq(admits(remote, "openai_compat", descriptor({ base_url = "", default_model = "" })), true)
			helpers.assert_eq(admits(remote, "p",
				descriptor({ base_url = "https://{account}.example/v1", default_model = "" })), true)
		end)
	end)

	helpers.it("refuses a malformed template, a non-HTTP address and a bad optional address", function()
		World.run(function(remote)
			helpers.assert_eq(admits(remote, "p", descriptor({ base_url = "https://{Account.example/v1" })), false)
			helpers.assert_eq(admits(remote, "p", descriptor({ base_url = "ftp://host.example" })), false)
			helpers.assert_eq(admits(remote, "p", descriptor({ base_url = "https://ho st/v1" })), false)
			helpers.assert_eq(admits(remote, "p", descriptor({ optional_address = { field = "x" } })), false)
			local optional = { field = "w", template = "https://{w}/v1", host_suffix = ".example.com" }
			local catalogue = parse(remote, { "p" }, { p = descriptor({ optional_address = optional }) })
			helpers.assert_eq(catalogue.providers.p.optional_address.host_suffix, ".example.com")
		end)
	end)

	helpers.it("keeps the first of a repeated id and publishes every field of a provider", function()
		World.run(function(remote)
			local catalogue, admitted = parse(remote, { "p", "p", "q", "absent", 5 },
				{ p = descriptor(), q = descriptor({ label = "Q" }) })
			helpers.assert_eq(table.concat(catalogue.order, ","), "p,q")
			helpers.assert_eq(admitted, true)
			local p = catalogue.providers.p
			helpers.assert_eq(p.id, "p")
			helpers.assert_eq(p.label, "Label")
			helpers.assert_eq(p.base_url, "https://host.example/v1")
			helpers.assert_eq(p.default_model, "model-a")
			helpers.assert_eq(p.format, "openai")
		end)
	end)

	helpers.it("refuses a whole provider with an invalid thinking dialect or auth block", function()
		World.run(function(remote, world)
			local catalogue = parse(remote, { "a", "b" }, {
				a = descriptor({ thinking_dialect = { nonsense = {} } }),
				b = descriptor({ auth = { kind = "other" } }),
			})
			helpers.assert_eq(#catalogue.order, 0)
			helpers.assert_true(World.logged(world, "error", "providers.a.thinking_dialect is invalid"))
			helpers.assert_true(World.logged(world, "error", "providers.b.auth is invalid"))
		end)
	end)

end)

helpers.describe("api_remote catalogue: provider descriptors (2)", function()

	helpers.it("admits nothing from a document missing its providers or order", function()
		World.run(function(remote)
			for _, text in ipairs({ "[1]", "nope", '{"providers":{}}', '{"provider_order":[]}',
				'{"providers":{},"provider_order":[]}' }) do
				local catalogue, admitted = remote.parse_catalogue(text)
				helpers.assert_eq(admitted, false, text)
				helpers.assert_eq(#catalogue.order, 0, text)
			end
			local catalogue, admitted = remote.parse_catalogue(nil)
			helpers.assert_eq(admitted, false)
			helpers.assert_eq(type(catalogue.providers), "table")
		end)
	end)

end)

helpers.describe("api_remote catalogue: model extras and prices", function()

	helpers.it("keeps only scalar fields with safe names, for named models", function()
		World.run(function(remote)
			local catalogue = parse(remote, { "p" }, { p = descriptor({ model_extras = {
				["m"] = { reasoning_effort = "low", top_k = 3, flag = true, nested = {}, ["bad name"] = "x", ["9x"] = "y" },
				["_comment"] = { reasoning_effort = "low" },
				[""] = { reasoning_effort = "low" },
				["empty"] = { flag = true },
				["scalar"] = "text",
			} }) })
			local extras = catalogue.providers.p.model_extras
			helpers.assert_eq(extras.m.reasoning_effort, "low")
			helpers.assert_eq(extras.m.top_k, 3)
			helpers.assert_nil(extras.m.flag)
			helpers.assert_nil(extras.m.nested)
			helpers.assert_nil(extras.m["bad name"])
			helpers.assert_nil(extras.m["9x"])
			for _, model in ipairs({ "_comment", "", "empty", "scalar" }) do
				helpers.assert_nil(extras[model], "no extras for '" .. model .. "'")
			end
			local none = parse(remote, { "p" }, { p = descriptor({ model_extras = "no" }) })
			helpers.assert_eq(next(none.providers.p.model_extras), nil)
		end)
	end)

	helpers.it("keeps the priced models and warns about the others", function()
		World.run(function(remote, world)
			local catalogue = parse(remote, { "p" }, { p = descriptor() },
				{ model_prices = { good = { ["in"] = 1, ["out"] = 2 }, broken = { ["in"] = 1 } } })
			helpers.assert_eq(catalogue.prices.good.out, 2)
			helpers.assert_nil(catalogue.prices.broken)
			helpers.assert_true(World.logged(world, "warn", "model_prices.broken skipped"))
		end)
	end)

end)

--- The parsed chat probe after one field of a valid one is replaced.
--- @param remote table
--- @param key string|nil
--- @param value any false removes the field.
--- @return table|nil
local function chat_probe(remote, key, value)
	local probe = { system_prompt = "S", user_text = "U", temperature = 1, max_tokens = 8 }
	if key then probe[key] = value end
	if value == false then probe[key] = nil end
	return parse(remote, {}, {}, { test_request = probe }).test_request
end

helpers.describe("api_remote catalogue: connectivity probes", function()

	helpers.it("reads the chat probe whole", function()
		World.run(function(remote)
			local probe = chat_probe(remote)
			helpers.assert_eq(probe.system_prompt, "S")
			helpers.assert_eq(probe.user_text, "U")
			helpers.assert_eq(probe.temperature, 1)
			helpers.assert_eq(probe.max_tokens, 8)
		end)
	end)

	helpers.it("bounds the chat probe's texts, temperature and token budget", function()
		World.run(function(remote)
			for _, key in ipairs({ "system_prompt", "user_text" }) do
				for _, value in ipairs({ "", 3, false }) do
					helpers.assert_nil(chat_probe(remote, key, value), key .. " " .. tostring(value))
				end
			end
			for _, value in ipairs({ -0.1, 2.1, "1", false }) do
				helpers.assert_nil(chat_probe(remote, "temperature", value), "temperature " .. tostring(value))
			end
			for _, value in ipairs({ 0, 2 }) do
				helpers.assert_eq(chat_probe(remote, "temperature", value).temperature, value)
			end
			for _, value in ipairs({ 0, 65, 1.5, "8", false }) do
				helpers.assert_nil(chat_probe(remote, "max_tokens", value), "max_tokens " .. tostring(value))
			end
			for _, value in ipairs({ 1, 64 }) do
				helpers.assert_eq(chat_probe(remote, "max_tokens", value).max_tokens, value)
			end
		end)
	end)

	helpers.it("accepts a text or object state with at least one question", function()
		World.run(function(remote)
			local function decisions(state, questions)
				return parse(remote, {}, {}, { decisions_test = { state = state, questions = questions } }).decisions_test
			end
			local questions = { q = { type = "noul" } }
			helpers.assert_eq(decisions("ping", questions).state, "ping")
			helpers.assert_eq(decisions("ping", questions).questions.q.type, "noul")
			helpers.assert_eq(decisions({ a = 1 }, questions).state.a, 1)
			helpers.assert_nil(decisions("", questions))
			helpers.assert_nil(decisions(4, questions))
			helpers.assert_nil(decisions("ping", nil))
			helpers.assert_nil(decisions("ping", "q"))
			helpers.assert_nil(decisions("ping", Json.decode("{}")))
		end)
	end)

end)

helpers.describe("api_remote catalogue: what each provider serves", function()

	helpers.it("offers each use by wire format", function()
		World.run(function(remote)
			local expected = {
				openai = "chat,vision,system1", anthropic = "chat,vision,system1", gemini = "chat,vision,system1",
				perplexity = "chat,system1", backboard = "chat,system1", typesafe = "system1",
			}
			for id, uses in pairs(expected) do
				local served = {}
				for _, use in ipairs({ "chat", "vision", "system1" }) do
					if remote.serves(id, use) then served[#served + 1] = use end
				end
				helpers.assert_eq(table.concat(served, ","), uses, id)
			end
			helpers.assert_eq(remote.serves("nobody", "chat"), false)
			local vision = remote.providers_for("vision")
			helpers.assert_true(#vision > 0)
			for _, provider in ipairs(vision) do helpers.assert_eq(remote.serves(provider.id, "vision"), true) end
		end)
	end)

	helpers.it("routes System 1 to Jev for decisions providers and TypeSafe models of Backboard", function()
		World.run(function(remote)
			helpers.assert_eq(remote.is_decision_entry({ provider = "typesafe" }), true)
			helpers.assert_eq(remote.is_decision_entry({ provider = "backboard" }), false)
			helpers.assert_eq(remote.is_decision_entry({ provider = "backboard", model = "" }), false)
			helpers.assert_eq(remote.is_decision_entry({ provider = "backboard", model = "typesafe/jev-1" }), true)
			helpers.assert_eq(remote.is_decision_entry({ provider = "backboard", model = "openai/typesafe/x" }), false)
			helpers.assert_eq(remote.is_decision_entry({ provider = "openai", model = "typesafe/jev-1" }), false)
			helpers.assert_eq(remote.is_decision_entry({ provider = "nobody" }), false)
			helpers.assert_eq(remote.is_decision_entry(nil), false)
		end)
	end)

	helpers.it("publishes providers in order and the local servers after the cloud ones", function()
		World.run(function(remote)
			local providers = remote.providers()
			helpers.assert_eq(providers[1].id, "openai")
			local index, local_index = {}, nil
			for position, provider in ipairs(providers) do index[provider.id] = position end
			for position, provider in ipairs(providers) do
				if provider.default_model == "" and provider.request_fields then local_index = local_index or position end
			end
			helpers.assert_true(local_index > index.openai_compat, "local servers follow the cloud providers")
			local server = providers[local_index]
			helpers.assert_eq(server.format, "openai")
			helpers.assert_eq(remote.provider(server.id), server)
			helpers.assert_eq(type(server.label), "string")
			helpers.assert_true(server.base_url:match("^http://") ~= nil)
			local receipt = remote.provider_config_receipt()
			helpers.assert_eq(receipt.published, true)
			helpers.assert_eq(receipt.ids.openai, true)
			helpers.assert_eq(receipt.ids[server.id], true)
		end)
	end)

end)
