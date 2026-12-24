--- tests/unit/ai/engine/remote/test_remote_catalogue_validation.lua

--- ==============================================================================
--- MODULE: Remote Provider Catalogue Validation (macOS)
--- DESCRIPTION:
--- Loads the remote backend over catalogues written for each case and checks
--- which providers, prices and Test-API probes it publishes, and what it
--- refuses. A malformed file publishes no cloud provider and never stops the
--- local servers from loading.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

--- A complete provider descriptor, changed by the given fields.
local function provider(changes)
	local descriptor = { label = "Alpha", base_url = "https://alpha.example/v1", default_model = "alpha-1", format = "openai" }
	for key, value in pairs(changes or {}) do
		if value == "ABSENT" then descriptor[key] = nil else descriptor[key] = value end
	end
	return descriptor
end

--- A complete catalogue, changed by the given top-level fields.
local function catalogue(changes)
	local root = {
		provider_order = { "alpha" },
		providers = { alpha = provider() },
		model_prices = { ["alpha-1"] = { ["in"] = 2, out = 6 } },
		test_request = { system_prompt = "Probe", user_text = "ping", temperature = 0, max_tokens = 16 },
		decisions_test = { state = "state", questions = { ok = { type = "text" } } },
	}
	for key, value in pairs(changes or {}) do
		if value == "ABSENT" then root[key] = nil else root[key] = value end
	end
	return require("core.text.engine.json").encode(root)
end

local function load(source, check) World.with({ catalogue = source }, check) end

--- Loads one provider beside a valid one and tells whether it was published.
local function publishes(id, descriptor, check)
	load(catalogue({ provider_order = { id, "witness" },
		providers = { [id] = descriptor, witness = provider({ label = "Witness" }) } }), function(world)
		helpers.assert_eq(world.remote.PROVIDERS.witness.label, "Witness", "a refused neighbour never hides a valid provider")
		check(world, world.remote.PROVIDERS[id], table.concat(world.remote.PROVIDER_ORDER, ","))
	end)
end




-- =========================================
-- =========================================
-- ======= 1/ File And Structure ===========
-- =========================================
-- =========================================

helpers.describe("remote catalogue: file and structure", function()
	helpers.it("publishes every declared field of a valid provider, its order and its prices", function()
		local optional = { field = "host", template = "https://{host}/v1", host_suffix = ".alpha.example" }
		local auth = { kind = "token_exchange", token_url = "https://iam.example/token", body = { apikey = "{key}" },
			token_field = "access_token", expires_field = "expires_in", default_expires_seconds = 3600, refresh_margin_seconds = 300 }
		load(catalogue({
			provider_order = { "alpha", "beta" },
			providers = {
				alpha = provider({ optional_address = optional, auth = auth,
					model_extras = { ["alpha-1"] = { reasoning_format = "hidden" } },
					thinking_dialect = { effort = { reasoning_effort = "$level" } } }),
				beta = provider({ label = "Beta", format = "gemini" }),
			},
		}), function(world)
			local remote = world.remote
			helpers.assert_eq(remote.PROVIDER_ORDER, { "alpha", "beta" })
			local alpha = remote.PROVIDERS.alpha
			helpers.assert_eq(alpha.label, "Alpha")
			helpers.assert_eq(alpha.base_url, "https://alpha.example/v1")
			helpers.assert_eq(alpha.default_model, "alpha-1")
			helpers.assert_eq(alpha.format, "openai")
			helpers.assert_eq(alpha.model_extras, { ["alpha-1"] = { reasoning_format = "hidden" } })
			helpers.assert_eq(alpha.optional_address, optional)
			helpers.assert_eq(alpha.thinking_dialect, { effort = { reasoning_effort = "$level" } })
			helpers.assert_eq(alpha.auth.token_url, "https://iam.example/token")
			helpers.assert_eq(remote.PROVIDERS.beta.format, "gemini")
			helpers.assert_nil(remote.PROVIDERS.beta.auth)
			helpers.assert_eq(remote.__estimate_cost_for_test("alpha-1", 1000000, 500000), 5)
			helpers.assert_eq(remote.TEST_REQUEST,
				{ system_prompt = "Probe", user_text = "ping", temperature = 0, max_tokens = 16 })
			helpers.assert_eq(remote.DECISIONS_TEST, { state = "state", questions = { ok = { type = "text" } } })
			helpers.assert_eq(remote.provider_config_receipt().published, true)
			helpers.assert_eq(world.logged("warn", "") + world.logged("error", ""), 0, "a valid catalogue is silent")
		end)
	end)

	for _, case in ipairs({
		{ name = "a path that cannot be resolved", source = "no_path", level = "warn", text = "not found via Paths" },
		{ name = "an absent file", source = false, level = "error", text = "unreadable at" },
		{ name = "text that is not JSON", source = "{ broken", level = "error", text = "parse failed" },
		{ name = "a JSON scalar", source = "12", level = "error", text = "parse failed" },
		{ name = "a scalar provider_order", source = catalogue({ provider_order = "alpha" }), level = "error", text = "invalid top-level" },
		{ name = "an empty provider_order", source = [[{"provider_order":[],"providers":{},"model_prices":{}}]],
			level = "error", text = "invalid top-level" },
		{ name = "scalar providers", source = catalogue({ providers = "alpha" }), level = "error", text = "invalid top-level" },
		{ name = "scalar model_prices", source = catalogue({ model_prices = "free" }), level = "error", text = "invalid top-level" },
	}) do
		helpers.it("publishes no cloud provider from " .. case.name, function()
			load(case.source, function(world)
				local remote = world.remote
				helpers.assert_eq(remote.PROVIDER_ORDER, {})
				helpers.assert_nil(remote.PROVIDERS.alpha)
				helpers.assert_eq(remote.PROVIDERS.lmstudio.local_server, true, "local servers still load")
				helpers.assert_nil(remote.TEST_REQUEST)
				helpers.assert_nil(remote.DECISIONS_TEST)
				helpers.assert_nil(remote.get_test_request_spec())
				helpers.assert_eq(remote.provider_config_receipt().published, false)
				helpers.assert_eq(remote.__estimate_cost_for_test("alpha-1", 1000000, 1000000), 0)
				helpers.assert_eq(world.logged(case.level, case.text), 1)
			end)
		end)
	end

	helpers.it("survives an unexpected failure while reading the file", function()
		local real_open = io.open
		local ran, failure = pcall(World.with, { catalogue = catalogue(), prepare = function(world)
			io.open = function(path, mode)
				local handle, err = real_open(path, mode)
				if path ~= world.catalogue_file or not handle then return handle, err end
				return { read = function() handle:close(); error("disk exploded") end }
			end
		end }, function(world)
			io.open = real_open
			helpers.assert_eq(world.remote.PROVIDER_ORDER, {})
			helpers.assert_nil(world.remote.TEST_REQUEST)
			helpers.assert_nil(world.remote.DECISIONS_TEST)
			helpers.assert_eq(world.remote.PROVIDERS.lmstudio.local_server, true)
			helpers.assert_eq(world.logged("error", "disk exploded"), 1)
			helpers.assert_eq(world.remote.provider_config_receipt().published, false)
		end)
		io.open = real_open
		if not ran then error(failure, 0) end
	end)

	helpers.it("skips an empty, non-string or repeated provider id and keeps the others", function()
		load(catalogue({ provider_order = { "", 7, "alpha", "alpha", "beta" },
			providers = { alpha = provider(), beta = provider(), [""] = provider() } }), function(world)
			helpers.assert_eq(world.remote.PROVIDER_ORDER, { "alpha", "beta" })
			helpers.assert_nil(world.remote.PROVIDERS[""])
			helpers.assert_eq(world.logged("warn", "invalid provider_order entry"), 2)
			helpers.assert_eq(world.logged("warn", "duplicate provider_order entry 'alpha'"), 1)
			helpers.assert_eq(world.remote.provider_config_receipt().published, false, "a skipped id is no complete publication")
		end)
	end)

	for _, field in ipairs({ "providers", "model_prices" }) do
		helpers.it("grants no publication authority to " .. field .. " written as an array", function()
			local source = catalogue({ [field] = "SLOT" }):gsub('"SLOT"', "[]")
			load(source, function(world)
				helpers.assert_eq(world.remote.provider_config_receipt().published, false)
			end)
		end)
	end

	helpers.it("skips an incomplete price and names its model", function()
		load(catalogue({ model_prices = { good = { ["in"] = 1, out = 1 }, bad = { ["in"] = 1 } } }), function(world)
			helpers.assert_eq(world.remote.__estimate_cost_for_test("good", 1000000, 0), 1)
			helpers.assert_eq(world.remote.__estimate_cost_for_test("bad", 1000000, 0), 0)
			helpers.assert_eq(world.logged("warn", "model_prices.bad skipped"), 1)
			helpers.assert_eq(world.logged("warn", "skipped"), 1)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Provider Descriptors =========
-- =========================================
-- =========================================

helpers.describe("remote catalogue: provider descriptors", function()
	for _, format in ipairs({ "openai", "anthropic", "gemini", "perplexity_agent", "backboard", "decisions" }) do
		helpers.it("accepts the format " .. format, function()
			publishes("tested", provider({ format = format }), function(_, published, order)
				helpers.assert_eq(published.format, format)
				helpers.assert_eq(order, "tested,witness")
			end)
		end)
	end

	for _, case in ipairs({
		{ "an unknown format", { format = "soap" } },
		{ "a missing label", { label = "ABSENT" } },
		{ "a missing address", { base_url = "ABSENT" } },
		{ "a missing default model", { default_model = "ABSENT" } },
		{ "a missing format", { format = "ABSENT" } },
		{ "an empty label", { label = "" } },
		{ "a blank label", { label = "   " } },
		{ "an empty address", { base_url = "" } },
		{ "an empty default model at a fixed address", { default_model = "" } },
		{ "a blank default model at a fixed address", { default_model = "  " } },
		{ "an address of another scheme", { base_url = "ftp://alpha.example" } },
		{ "an address holding a space", { base_url = "https://alpha.example/a b" } },
		{ "an address after another word", { base_url = "x https://alpha.example" } },
		{ "a stray brace in its address", { base_url = "https://{Region.example/v1" } },
		{ "a malformed optional address", { optional_address = { field = "host" } } },
	}) do
		helpers.it("refuses " .. case[1], function()
			publishes("tested", provider(case[2]), function(world, published, order)
				helpers.assert_nil(published)
				helpers.assert_eq(order, "witness")
				helpers.assert_eq(world.logged("warn", "providers.tested has an invalid descriptor"), 1)
				helpers.assert_eq(world.remote.provider_config_receipt().published, false)
			end)
		end)
	end

	helpers.it("refuses a descriptor that is not an object, or is absent", function()
		publishes("tested", "text", function(world, published)
			helpers.assert_nil(published)
			helpers.assert_eq(world.logged("warn", "providers.tested has an invalid descriptor"), 1)
		end)
		publishes("tested", nil, function(_, published) helpers.assert_nil(published) end)
	end)

	helpers.it("lets a per-account address leave its model to the user, and accepts plain http", function()
		publishes("tested", provider({ base_url = "https://{region}.alpha.example/v1", default_model = "" }),
			function(_, published) helpers.assert_eq(published.default_model, "") end)
		publishes("tested", provider({ base_url = "http://alpha.example" }),
			function(_, published) helpers.assert_eq(published.base_url, "http://alpha.example") end)
	end)

	helpers.it("lets only the generic compatible provider carry no address and no model", function()
		publishes("openai_compat", provider({ base_url = "", default_model = "" }), function(_, published)
			helpers.assert_eq(published.base_url, "")
			helpers.assert_eq(published.default_model, "")
		end)
		publishes("openai_compat", provider({ base_url = "nowhere" }), function(_, published)
			helpers.assert_nil(published, "an address it does carry is still checked")
		end)
	end)

	helpers.it("refuses a provider whole over an invalid auth or thinking_dialect block", function()
		publishes("tested", provider({ auth = { kind = "basic" } }), function(world, published, order)
			helpers.assert_nil(published)
			helpers.assert_eq(order, "witness")
			helpers.assert_eq(world.logged("error", "providers.tested.auth is invalid (auth.kind must be token_exchange)"), 1)
		end)
		publishes("tested", provider({ thinking_dialect = { telepathy = {} } }), function(world, published, order)
			helpers.assert_nil(published)
			helpers.assert_eq(order, "witness")
			helpers.assert_eq(world.logged("error",
				"providers.tested.thinking_dialect is invalid (thinking_dialect has an unknown kind telepathy)"), 1)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Model Extras =================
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
-- ======= 4/ Test-API Probes ==============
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
-- ======= 5/ Local Servers ================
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
