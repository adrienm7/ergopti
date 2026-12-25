--- tests/unit/ai/engine/local_servers/test_auth_keys_mutation.lua

--- ==============================================================================
--- MODULE: Local API Discovered Keys, Views And Receipts
--- DESCRIPTION:
--- Pins which scanned key reaches which entry, which configured entries become
--- views and which models responses are admitted by ai.engine.local_servers.auth.
--- ==============================================================================

local helpers = require("tests.helpers")
local Auth = require("ai.engine.local_servers.auth")

local URL = "http://127.0.0.1:8181/v1"

--- Builds one scan verdict holding a key.
--- @param overrides table|nil
--- @return table
local function scan(overrides)
	local result = { running = true, base_url = URL, api_key = "k" }
	for key, value in pairs(overrides or {}) do result[key] = value end
	return result
end





-- =====================================
-- =====================================
-- ======= 1/ Discovered keys ==========
-- =====================================
-- =====================================

helpers.describe("local auth discovered key", function()
	local servers = { omlx = {}, vllm = {} }

	helpers.it("answers empty for malformed inputs", function()
		helpers.assert_eq(Auth.discovered_key(nil, "", { omlx = scan() }, servers), "")
		helpers.assert_eq(Auth.discovered_key("omlx", "", nil, servers), "")
		helpers.assert_eq(Auth.discovered_key("omlx", "", { omlx = scan() }, nil), "")
	end)

	helpers.it("hands a catalogue provider its own scanned key", function()
		local scans = { omlx = scan({ api_key = "mine" }) }
		helpers.assert_eq(Auth.discovered_key("omlx", "", scans, servers), "mine")
		helpers.assert_eq(Auth.discovered_key("omlx", nil, scans, servers), "mine")
		helpers.assert_eq(Auth.discovered_key("omlx", 5, scans, servers), "mine")
		helpers.assert_eq(Auth.discovered_key("omlx", "http://localhost:8181/v1", scans, servers), "mine")
	end)

	helpers.it("refuses a typed URL that is remote or elsewhere", function()
		local scans = { omlx = scan() }
		helpers.assert_eq(Auth.discovered_key("omlx", "http://192.168.0.2:8181/v1", scans, servers), "")
		helpers.assert_eq(Auth.discovered_key("omlx", "http://127.0.0.1:9999/v1", scans, servers), "")
	end)

	helpers.it("ignores scans that hold no usable key", function()
		local unusable = {
			{}, { omlx = "text" }, { omlx = scan({ running = false }) }, { omlx = scan({ running = "yes" }) },
			{ omlx = scan({ api_key = 5 }) }, { omlx = scan({ api_key = "" }) },
			{ omlx = { running = true, base_url = URL } },
			{ omlx = scan({ base_url = "http://10.0.0.1:8181/v1" }) },
		}
		for index, scans in ipairs(unusable) do
			helpers.assert_eq(Auth.discovered_key("omlx", "", scans, servers), "", "case " .. index)
		end
	end)

	helpers.it("never lends another row's key to a catalogue provider", function()
		helpers.assert_eq(Auth.discovered_key("vllm", "", { omlx = scan() }, servers), "")
		helpers.assert_eq(Auth.discovered_key("vllm", URL, { omlx = scan() }, servers), "")
	end)

	helpers.it("serves a generic provider only at its typed loopback endpoint", function()
		local scans = { omlx = scan() }
		helpers.assert_eq(Auth.discovered_key("openai", URL, scans, servers), "k")
		helpers.assert_eq(Auth.discovered_key("openai_compat", URL, scans, servers), "k")
		helpers.assert_eq(Auth.discovered_key("openai", "", scans, servers), "")
		helpers.assert_eq(Auth.discovered_key("anthropic", URL, scans, servers), "")
	end)

	helpers.it("picks the first server id in sorted order that holds a key", function()
		local many = { b = {}, a = {}, c = {}, d = {} }
		local scans = { a = scan({ api_key = "" }), b = scan({ api_key = "bee" }), c = scan({ api_key = "sea" }),
			d = scan({ api_key = "dee" }) }
		helpers.assert_eq(Auth.discovered_key("openai", URL, scans, many), "bee")
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Configured views =========
-- =====================================
-- =====================================

helpers.describe("local auth configured views", function()
	local servers = { omlx = { base_url = "http://127.0.0.1:8000/v1", address_default = "omlx" } }
	local providers = {
		openai = { label = "OpenAI" }, openai_compat = { label = "Compatible" },
		anthropic = { label = "Anthropic" }, nolabel = {},
	}
	local function entry(overrides)
		local made = { id = "e1", provider = "openai_compat", token = "", base_url = URL }
		for key, value in pairs(overrides or {}) do made[key] = value end
		return made
	end

	helpers.it("publishes exact public fields without credentials or models", function()
		local order, views = Auth.configured_views(
			{ entry({ token = "secret", model = "m" }), entry({ id = "e2", provider = "openai" }) }, servers, providers)
		helpers.assert_eq(order, { "configured:e1", "configured:e2" })
		helpers.assert_eq(views, {
			["configured:e1"] = { id = "configured:e1", entry_id = "e1", provider = "openai_compat",
				label = "Compatible", base_url = URL },
			["configured:e2"] = { id = "configured:e2", entry_id = "e2", provider = "openai",
				label = "OpenAI", base_url = URL },
		})
	end)

	helpers.it("skips every entry that cannot be a generic loopback view", function()
		local rejected = {
			"text", entry({ id = 5 }), entry({ id = "" }), entry({ token = false }),
			entry({ provider = "unknown" }), entry({ provider = "nolabel" }), entry({ provider = "anthropic" }),
			entry({ base_url = "https://remote/v1" }),
		}
		for index, bad in ipairs(rejected) do
			local order, views = Auth.configured_views({ bad }, servers, providers)
			helpers.assert_eq(order, {}, "case " .. index)
			helpers.assert_eq(views, {}, "case " .. index)
		end
	end)

	helpers.it("requires a non-empty provider label on a generic provider", function()
		for _, label in ipairs({ "", 4 }) do
			local order = Auth.configured_views({ entry() }, servers, { openai_compat = { label = label } })
			helpers.assert_eq(order, {})
		end
	end)

	helpers.it("leaves canonical endpoints to their catalogue row and keeps the first duplicate id", function()
		local order, views = Auth.configured_views({
			entry({ id = "canon", base_url = "http://localhost:8000/v1/" }),
			entry({ id = "dup" }), entry({ id = "dup", base_url = "http://127.0.0.1:9/v1" }),
		}, servers, providers)
		helpers.assert_eq(order, { "configured:dup" })
		helpers.assert_eq(views["configured:dup"].base_url, URL)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Models receipt ===========
-- =====================================
-- =====================================

helpers.describe("local auth models receipt", function()
	local function receipt(body, overrides)
		local result = { ok = true, status = 200, body = body }
		for key, value in pairs(overrides or {}) do result[key] = value end
		return Auth.models_receipt(result)
	end

	helpers.it("admits ids in server order, including none", function()
		local ids, reason = receipt('{"data":[{"id":"b"},{"id":"a"}]}')
		helpers.assert_eq(ids, { "b", "a" })
		helpers.assert_eq(reason, nil)
		helpers.assert_eq(receipt('{"data":[]}'), {})
		helpers.assert_eq(receipt('{"data":[{"id":"a"}]}', { body_truncated = false }), { "a" })
	end)

	helpers.it("reports a transport failure", function()
		local good = '{"data":[]}'
		for index, result in ipairs({ "x", { ok = false, status = 200, body = good },
			{ ok = 1, status = 200, body = good }, { ok = true, status = 201, body = good },
			{ ok = true, status = "200", body = good } }) do
			local ids, reason = Auth.models_receipt(result)
			helpers.assert_eq(ids, nil, "case " .. index)
			helpers.assert_eq(reason, "http_failure", "case " .. index)
		end
		local ids, reason = Auth.models_receipt(nil)
		helpers.assert_eq(ids, nil)
		helpers.assert_eq(reason, "http_failure")
	end)

	helpers.it("reports invalid models bodies", function()
		local bodies = {
			"not json", "[]", "1", '{"data":{}}', '{"data":"x"}', '{}', '{"data":[1]}', '{"data":[[]]}',
			'{"data":[{"id":1}]}', '{"data":[{"id":""}]}', '{"data":[{}]}', '{"data":[null]}',
			'{"data":[{"id":"a"},{"name":"b"}]}',
		}
		for _, body in ipairs(bodies) do
			local ids, reason = receipt(body)
			helpers.assert_eq(ids, nil, body)
			helpers.assert_eq(reason, "invalid_models", body)
		end
		for _, overrides in ipairs({ { body = 5 }, { body_truncated = true } }) do
			local ids, reason = receipt('{"data":[]}', overrides)
			helpers.assert_eq(ids, nil)
			helpers.assert_eq(reason, "invalid_models")
		end
	end)
end)
