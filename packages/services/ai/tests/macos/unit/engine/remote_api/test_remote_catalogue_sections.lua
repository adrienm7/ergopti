--- tests/unit/ai/engine/remote_api/test_remote_catalogue_sections.lua

--- ==============================================================================
--- MODULE: Remote Catalogue Sections (macOS)
--- DESCRIPTION:
--- Checks the optional sections of the provider catalogue: the per-model body
--- fields, the two Test-API probes with their bounds, and the local servers
--- registered beside the cloud providers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local provider, catalogue = Cases.provider, Cases.catalogue

local function load(source, check) World.with({ catalogue = source }, check) end




-- =========================================
-- =========================================
-- ======= 1/ Model Extras =================
-- =========================================
-- =========================================

helpers.describe("remote catalogue: model extras", function()
	helpers.it("keeps scalar fields of named models only", function()
		World.with(nil, function(world)
			local normalize = world.remote.__normalize_model_extras_for_test
			helpers.assert_eq(normalize({
				model = { text = "low", number = 2, _private = "kept", flag = true, nested = {}, ["bad-name"] = 1, ["9x"] = 1, [1] = "x" },
				only_bad = { flag = true },
				_comment = { text = "doc" },
				[""] = { text = "unnamed" },
				scalar = "text",
				[3] = { text = "indexed" },
			}), { model = { text = "low", number = 2, _private = "kept" } })
		end)
	end)

	helpers.it("reads a missing or scalar section as no extras", function()
		World.with(nil, function(world)
			helpers.assert_eq(world.remote.__normalize_model_extras_for_test(nil), {})
			helpers.assert_eq(world.remote.__normalize_model_extras_for_test("text"), {})
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Test-API Probes ==============
-- =========================================
-- =========================================

--- A test_request section, changed by the given fields.
local function probe(changes)
	local spec = { system_prompt = "Probe", user_text = "ping", temperature = 0, max_tokens = 16 }
	for key, value in pairs(changes) do
		if value == "ABSENT" then spec[key] = nil else spec[key] = value end
	end
	return spec
end

helpers.describe("remote catalogue: Test-API probes", function()
	for _, case in ipairs({
		{ "a scalar section", "text", "must be an object" },
		{ "an absent section", "ABSENT", "must be an object" },
		{ "a missing system prompt", probe({ system_prompt = "ABSENT" }), "non-empty system_prompt" },
		{ "an empty system prompt", probe({ system_prompt = "" }), "non-empty system_prompt" },
		{ "a missing user text", probe({ user_text = "ABSENT" }), "non-empty system_prompt" },
		{ "an empty user text", probe({ user_text = "" }), "non-empty system_prompt" },
		{ "a text temperature", probe({ temperature = "hot" }), "0..2" },
		{ "a negative temperature", probe({ temperature = -0.5 }), "0..2" },
		{ "a temperature over 2", probe({ temperature = 2.5 }), "0..2" },
		{ "a text budget", probe({ max_tokens = "many" }), "1..64" },
		{ "a fractional budget", probe({ max_tokens = 1.5 }), "1..64" },
		{ "an empty budget", probe({ max_tokens = 0 }), "1..64" },
		{ "a budget over 64", probe({ max_tokens = 65 }), "1..64" },
	}) do
		helpers.it("refuses " .. case[1] .. " and keeps the providers", function()
			load(catalogue({ test_request = case[2] }), function(world)
				helpers.assert_nil(world.remote.TEST_REQUEST)
				helpers.assert_nil(world.remote.get_test_request_spec())
				helpers.assert_eq(world.logged("error", case[3]), 1)
				helpers.assert_eq(world.remote.PROVIDER_ORDER, { "alpha" })
			end)
		end)
	end

	helpers.it("accepts the bounds of the temperature and of the budget", function()
		for _, spec in ipairs({ probe({ temperature = 2, max_tokens = 64 }), probe({ temperature = 0, max_tokens = 1 }) }) do
			load(catalogue({ test_request = spec }), function(world)
				helpers.assert_eq(world.remote.get_test_request_spec(), spec)
				helpers.assert_true(rawequal(world.remote.get_test_request_spec(), world.remote.TEST_REQUEST))
			end)
		end
	end)

	for _, case in ipairs({
		{ "a scalar section", "text" },
		{ "an absent section", "ABSENT" },
		{ "a missing state", { questions = { ok = "?" } } },
		{ "an empty state", { state = "", questions = { ok = "?" } } },
		{ "missing questions", { state = "s" } },
		{ "scalar questions", { state = "s", questions = "ok?" } },
	}) do
		helpers.it("refuses " .. case[1] .. " as the decisions probe", function()
			load(catalogue({ decisions_test = case[2] }), function(world)
				helpers.assert_nil(world.remote.DECISIONS_TEST)
				helpers.assert_eq(world.logged("error", "decisions_test must hold"), 1)
				helpers.assert_eq(world.remote.PROVIDER_ORDER, { "alpha" })
			end)
		end)
	end

	helpers.it("refuses empty questions as the decisions probe", function()
		local source = catalogue({ decisions_test = { state = "s", questions = "SLOT" } }):gsub('"SLOT"', "{}")
		load(source, function(world) helpers.assert_nil(world.remote.DECISIONS_TEST) end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Local Servers ================
-- =========================================
-- =========================================

helpers.describe("remote catalogue: local servers", function()
	helpers.it("registers each local server as a keyless openai provider outside the order", function()
		World.with(nil, function(world)
			local servers = require("ai.engine.local_servers.local_servers")
			helpers.assert_true(#servers.ORDER > 0)
			for _, id in ipairs(servers.ORDER) do
				local registered = world.remote.PROVIDERS[id]
				helpers.assert_eq(registered.label, servers.SERVERS[id].label)
				helpers.assert_eq(registered.base_url, servers.SERVERS[id].base_url)
				helpers.assert_eq(registered.default_model, "")
				helpers.assert_eq(registered.format, "openai")
				helpers.assert_eq(registered.model_extras, {})
				helpers.assert_eq(registered.local_server, true)
				helpers.assert_true(rawequal(registered.request_fields, servers.REQUEST_FIELDS))
				helpers.assert_true(rawequal(registered.thinking_dialect, servers.THINKING_DIALECT))
				helpers.assert_eq(world.remote.is_local_server(id), true)
				for _, listed in ipairs(world.remote.PROVIDER_ORDER) do helpers.assert_true(listed ~= id) end
			end
			helpers.assert_eq(world.remote.is_local_server("openai"), false)
			helpers.assert_eq(world.remote.is_local_server("unknown"), false)
			helpers.assert_eq(world.remote.is_local_server(nil), false)
			helpers.assert_eq(world.remote.provider_config_receipt().published, true)
			servers.SERVERS.lmstudio.auth = "required"
			helpers.assert_eq(world.remote.is_local_server("lmstudio"), false, "only a server with optional keys is keyless")
		end)
	end)

	helpers.it("grants no publication authority while the local catalogue is unpublished", function()
		World.with({ prepare = function()
			require("ai.engine.local_servers.local_servers").config_catalogue_published = function() return false end
		end }, function(world)
			helpers.assert_eq(world.remote.provider_config_receipt().published, false)
		end)
	end)

	helpers.it("keeps the cloud provider when a local server has the same id", function()
		load(catalogue({ provider_order = { "lmstudio" }, providers = { lmstudio = provider({ label = "Cloud" }) } }), function(world)
			helpers.assert_eq(world.remote.PROVIDERS.lmstudio.label, "Cloud")
			helpers.assert_eq(world.remote.is_local_server("lmstudio"), false)
			helpers.assert_eq(world.logged("error", "'lmstudio' is already a provider"), 1)
			helpers.assert_eq(world.remote.provider_config_receipt().published, false)
		end)
	end)
end)
