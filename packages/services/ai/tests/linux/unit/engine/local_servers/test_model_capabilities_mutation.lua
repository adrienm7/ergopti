--- tests/unit/ai/engine/local_servers/test_model_capabilities_mutation.lua

--- ==============================================================================
--- MODULE: Model Capabilities Boundaries
--- DESCRIPTION:
--- Pins configuration refusals, per dialect parsing, the lacking rules, the
--- listing cache and the logged checker of
--- ai.engine.local_servers.model_capabilities. The shared corpus is replayed by
--- tests/unit/ai/engine/vectors/test_model_capabilities_vectors.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Caps = require("ai.engine.local_servers.model_capabilities")





-- =====================================
-- =====================================
-- ======= 1/ Configuration ============
-- =====================================
-- =====================================

helpers.describe("model capabilities configuration", function()
	local function raw(overrides)
		local made = { ttl_hours = 2, providers = { open_router2 = "openrouter", claude = "anthropic", g = "gemini" },
			page_query = { anthropic = "limit=1000", gemini = "pageSize=500", _doc = 5 } }
		for key, value in pairs(overrides or {}) do made[key] = value end
		return made
	end

	helpers.it("exports the bound and the listing keys", function()
		helpers.assert_eq(Caps.MAX_MODELS, 2000)
		helpers.assert_eq(Caps.LISTINGS, { openrouter = "data", anthropic = "data", gemini = "models" })
	end)

	helpers.it("projects seconds, providers and queries", function()
		local config, reason = Caps.parse_config(raw())
		helpers.assert_eq(reason, nil)
		helpers.assert_eq(config, { ttl_sec = 7200,
			providers = { open_router2 = "openrouter", claude = "anthropic", g = "gemini" },
			page_query = { anthropic = "limit=1000", gemini = "pageSize=500" } })
		helpers.assert_eq(Caps.parse_config(raw({ ttl_hours = 1, page_query = {} })).ttl_sec, 3600)
	end)

	helpers.it("refuses each invalid section with its reason", function()
		local object = "capability_listing must be an object"
		local ttl = "capability_listing.ttl_hours must be a positive integer"
		local providers = "capability_listing.providers must be a non-empty object"
		local cases = {
			{ "x", object }, { { 1 }, object },
			{ raw({ ttl_hours = "2" }), ttl }, { raw({ ttl_hours = 0 }), ttl },
			{ raw({ ttl_hours = -1 }), ttl }, { raw({ ttl_hours = 1.5 }), ttl },
			{ raw({ providers = "x" }), providers }, { raw({ providers = {} }), providers },
			{ raw({ providers = { "openrouter" } }), providers },
			{ raw({ providers = { Bad = "openrouter" } }), "capability_listing.providers holds an invalid entry Bad" },
			{ raw({ providers = { ["a-b"] = "openrouter" } }), "capability_listing.providers holds an invalid entry a-b" },
			{ raw({ providers = { ok = "other" } }), "capability_listing.providers holds an invalid entry ok" },
			{ raw({ page_query = "x" }), "capability_listing.page_query must be an object" },
			{ raw({ page_query = { other = "a=1" } }), "capability_listing.page_query holds an invalid entry other" },
		}
		for _, query in ipairs({ 5, "limit=", "=1", "a1=2", "a=1&b=2", " a=1", "a=b" }) do
			cases[#cases + 1] = { raw({ page_query = { gemini = query } }),
				"capability_listing.page_query holds an invalid entry gemini" }
		end
		for index, case in ipairs(cases) do
			local config, reason = Caps.parse_config(case[1])
			helpers.assert_eq(config, nil, "case " .. index)
			helpers.assert_eq(reason, case[2], "case " .. index)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Listing ==================
-- =====================================
-- =====================================

helpers.describe("model capabilities listing", function()
	helpers.it("names unsupported dialects and unreadable bodies", function()
		helpers.assert_eq({ Caps.parse("other", { data = {} }) }, { nil, "unsupported" })
		for _, decoded in ipairs({ "x", {}, { data = "x" }, { models = {} } }) do
			helpers.assert_eq({ Caps.parse("openrouter", decoded) }, { nil, "unreadable" })
		end
		helpers.assert_eq({ Caps.parse("gemini", { data = {} }) }, { nil, "unreadable" })
		helpers.assert_eq({ Caps.parse("openrouter", nil) }, { nil, "unreadable" })
	end)

	helpers.it("keeps only complete OpenRouter rows, first id winning", function()
		local null = Json.decode_lossless('{"v":null}').v
		local records = Caps.parse("openrouter", { data = {
			"text",
			{ id = "a", supported_parameters = { "tools", "stop" } },
			{ id = "a", supported_parameters = {} },
			{ id = "nolist" }, { id = "bad", supported_parameters = { "x", 1 } },
			{ id = "null", supported_parameters = null }, { id = "scalar", supported_parameters = "x" },
			{ id = 5, supported_parameters = {} },
		} })
		helpers.assert_eq(records, { a = { params = { tools = true, stop = true } } })
	end)

	helpers.it("reads the Anthropic thinking and effort flags", function()
		local records = Caps.parse("anthropic", { data = {
			{ id = "full", capabilities = {
				thinking = { supported = true, types = { on = { supported = true }, off = { supported = false },
					vague = {}, odd = { supported = "no" }, [1] = { supported = false } } },
				effort = { supported = false, low = { supported = true }, high = { supported = false } } } },
			{ id = "bare", capabilities = { thinking = { types = "x" }, effort = {} } },
			{ id = "none", capabilities = { thinking = "x", effort = 1 } },
			{ id = "nocaps" }, { capabilities = {} },
		} })
		helpers.assert_eq(records, {
			full = { thinking = { supported = true, types = { on = true, off = false } },
				effort = { supported = false, levels = { low = true, high = false } } },
			bare = { thinking = { types = {} }, effort = { levels = {} } },
			none = {},
		})
	end)

	helpers.it("reads Gemini names without their leading prefix", function()
		local records = Caps.parse("gemini", { models = {
			{ name = "models/g1", thinking = true }, { name = "tuned/models/g2", thinking = false },
			{ name = "models/nothinking" }, { name = "models/odd", thinking = "yes" }, { thinking = true },
		} })
		helpers.assert_eq(records, { g1 = { gemini_thinking = true }, ["tuned/models/g2"] = { gemini_thinking = false } })
	end)

	helpers.it("counts only kept models against the bound", function()
		local limited = helpers.fresh_module("ai.engine.local_servers.model_capabilities")
		limited.MAX_MODELS = 2
		local function item(id) return { id = id, supported_parameters = {} } end
		local records = limited.parse("openrouter", { data = { item("a"), item("a"), {}, item("b"), item("c") } })
		helpers.assert_eq(records, { a = { params = {} }, b = { params = {} } })
	end)

	helpers.it("finds a record by exact id before the unprefixed one", function()
		local records = { m = { gemini_thinking = true }, ["models/m"] = { gemini_thinking = false } }
		helpers.assert_eq(Caps.record(records, "models/m"), { gemini_thinking = false })
		helpers.assert_eq(Caps.record({ m = 1 }, "models/m"), 1)
		helpers.assert_eq(Caps.record({ ["x/m"] = 1 }, "x/models/m"), nil)
		helpers.assert_eq(Caps.record(nil, "m"), nil)
		helpers.assert_eq(Caps.record(records, nil), nil)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Lacking controls =========
-- =====================================
-- =====================================

helpers.describe("model capabilities lacking rules", function()
	local function thinking(supported, types) return { thinking = { supported = supported, types = types or {} } } end
	local function effort(supported, levels) return { effort = { supported = supported, levels = levels or {} } } end

	helpers.it("answers per record kind", function()
		local cases = {
			{ nil, "x", nil, false }, { "x", "x", nil, false },
			{ { params = { a = true, b = true } }, "x", nil, false, { a = 1, b = 2 } },
			{ { params = { a = true } }, "x", nil, true, { a = 1, b = 2 } },
			{ { params = {} }, "gemini_budget", nil, false, {} },
			{ thinking(false), "anthropic_thinking", "on", true },
			{ thinking(true, { on = false }), "anthropic_thinking", "on", true },
			{ thinking(true, { on = true }), "anthropic_thinking", "on", false },
			{ thinking(nil), "anthropic_thinking", "on", false },
			{ thinking(false), "anthropic_effort", "on", false },
			{ effort(false), "anthropic_effort", "low", true },
			{ effort(true, { low = false }), "anthropic_effort", "low", true },
			{ effort(true, { high = false }), "anthropic_effort", "low", false },
			{ effort(nil), "anthropic_effort", "low", false },
			{ effort(false), "anthropic_thinking", "low", false },
			{ effort(false), "gemini_budget", nil, false },
			{ { gemini_thinking = false }, "gemini_budget", nil, true },
			{ { gemini_thinking = false }, "gemini_level", nil, true },
			{ { gemini_thinking = true }, "gemini_budget", nil, false },
			{ { gemini_thinking = true }, "gemini_level", nil, false },
			{ { gemini_thinking = false }, "other", nil, false },
			{ {}, "anthropic_thinking", "on", false }, { {}, "anthropic_effort", "low", false },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(Caps.lacks(case[1], case[2], case[3], case[5] or {}), case[4], "case " .. index)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Cache and checker ========
-- =====================================
-- =====================================

helpers.describe("model capabilities cache", function()
	helpers.it("needs a fetch when absent, expired or from the future", function()
		local function needs(entry) return Caps.needs_fetch({ p = entry }, "p", 100, 10) end
		helpers.assert_eq(needs(nil), true)
		helpers.assert_eq(needs({}), true)
		helpers.assert_eq(needs({ at = 90 }), true)
		helpers.assert_eq(needs({ at = 91 }), false)
		helpers.assert_eq(needs({ at = 100 }), false)
		helpers.assert_eq(needs({ at = 101 }), true)
		helpers.assert_eq(needs({ at = 0, pending = true }), false)
		helpers.assert_eq(needs({ pending = true }), false)
	end)

	helpers.it("marks and ends a fetch while keeping the old records on failure", function()
		local cache = {}
		Caps.begin(cache, "p")
		helpers.assert_eq(cache, { p = { pending = true } })
		Caps.finish(cache, "p", { m = 1 }, 5)
		helpers.assert_eq(cache, { p = { at = 5, records = { m = 1 } } })
		Caps.begin(cache, "p")
		helpers.assert_eq(cache.p, { at = 5, records = { m = 1 }, pending = true })
		Caps.finish(cache, "p", nil, 9)
		helpers.assert_eq(cache.p, { at = 9, records = { m = 1 } })
		Caps.finish(cache, "q", nil, 3)
		helpers.assert_eq(cache.q, { at = 3 })
		helpers.assert_eq(Caps.records(cache, "p"), { m = 1 })
		helpers.assert_eq(Caps.records(cache, "q"), nil)
		helpers.assert_eq(Caps.records(cache, "absent"), nil)
	end)

	helpers.it("builds a checker only for a listed model and logs each skip", function()
		local logs = {}
		local logger = { debug = function(...) logs[#logs + 1] = { ... } end }
		local config = { providers = { p = "gemini" } }
		local cache = { p = { records = { ["7"] = { gemini_thinking = false }, ok = { gemini_thinking = true } } },
			other = { records = { ok = {} } } }
		local function checker(cfg, provider, model)
			return Caps.lacks_checker(cfg, cache, provider, model, logger, "tag")
		end
		helpers.assert_eq(checker(nil, "p", "ok"), nil)
		helpers.assert_eq(checker(config, "other", "ok"), nil)
		helpers.assert_eq(checker(config, "p", "unknown"), nil)
		helpers.assert_eq(checker(config, "p", "ok")("gemini_budget", nil, {}), false)
		helpers.assert_eq(logs, {})
		helpers.assert_eq(checker(config, "p", 7)("gemini_level", nil, {}), true)
		helpers.assert_eq(logs, { { "tag",
			"Model %s of provider '%s' lacks the %s control (its listing): skipped.", "7", "p", "gemini_level" } })
	end)
end)
