--- tests/unit/ai/engine/backends/test_local_servers_catalogue_admission.lua

--- ==============================================================================
--- MODULE: Local Servers Catalogue Admission Tests
--- DESCRIPTION:
--- What ai/engine/local_servers/local_servers.lua does with a missing, broken or
--- partly unsupported local_servers.json: what it lists, whether it claims the
--- inventory, and what it logs; then the request-failure classes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.local_servers_fixture")
local Json = require("core.text.engine.json")

--- Requires an empty, unpublished catalogue and one error naming the cause.
local function refused(options, needle)
	Fixture.run(options, function(Servers, world)
		helpers.assert_eq(Servers.ORDER, {})
		helpers.assert_eq(Servers.SERVERS, {})
		helpers.assert_eq(Servers.DISCOVERY, {})
		helpers.assert_eq(Servers.REQUEST_FIELDS, {})
		helpers.assert_eq(Servers.THINKING_DIALECT, {})
		helpers.assert_eq(Servers.IDENTITIES, {})
		helpers.assert_eq(Servers.config_catalogue_published(), false)
		helpers.assert_eq(world.logged("error", needle), 1, needle)
	end)
end

helpers.describe("Local server catalogue admission", function()
	helpers.it("logs an unreadable file with its path and status", function()
		refused({ status = "error" }, "unreadable at /shared/local_servers.json (error)")
		refused({ path = false }, "unreadable at nil (error)")
		refused({ raw = false }, "unreadable at /shared/local_servers.json (ok)")
	end)

	for _, case in ipairs({
		{ "that is not JSON", { raw = "{" } },
		{ "whose decoder raises", { decode = function() error("decoder") end } },
		{ "that is a scalar", { raw = "4" } },
		{ "without server_order", { catalogue = { servers = {} } } },
		{ "without servers", { catalogue = { server_order = { "alpha" } } } },
		{ "whose servers is a scalar", { catalogue = { server_order = { "alpha" }, servers = 1 } } },
		{ "whose server_order is a scalar", { catalogue = { server_order = 1, servers = {} } } },
	}) do
		helpers.it("lists nothing from a file " .. case[1], function()
			refused(case[2], "is malformed")
		end)
	end

	helpers.it("publishes a complete catalogue, an empty one included", function()
		Fixture.run({}, function(Servers, world)
			helpers.assert_eq(Servers.ORDER, { "alpha", "beta" })
			helpers.assert_eq(Servers.config_catalogue_published(), true)
			helpers.assert_eq(Servers.is_local("alpha"), true)
			helpers.assert_eq(Servers.is_local("gamma"), false)
			helpers.assert_eq(Servers.is_local(nil), false)
			helpers.assert_eq(#world.logs, 0, "a sound catalogue logs nothing")
		end)
		Fixture.run({ raw = '{"server_order":[],"servers":{}}' }, function(Servers)
			helpers.assert_eq(Servers.config_catalogue_published(), true)
		end)
	end)

	for _, raw in ipairs({ '{"server_order":{},"servers":{}}', '{"server_order":[],"servers":[]}' }) do
		helpers.it("does not claim the inventory of a wrongly shaped " .. raw, function()
			Fixture.run({ raw = raw }, function(Servers)
				helpers.assert_eq(Servers.config_catalogue_published(), false)
			end)
		end)
	end
end)

helpers.describe("Local server catalogue rows", function()
	helpers.it("logs a row it cannot support and withholds the inventory claim", function()
		local catalogue = Fixture.catalogue()
		catalogue.servers.beta.auth = "required"
		Fixture.run({ catalogue = catalogue }, function(Servers, world)
			helpers.assert_eq(Servers.ORDER, { "alpha" })
			helpers.assert_eq(Servers.config_catalogue_published(), false)
			helpers.assert_eq(world.logged("error", "unsupported or duplicate"), 1)
		end)
	end)

	helpers.it("keeps a row without a discovery descriptor, never probed, and says so", function()
		local catalogue = Fixture.catalogue()
		catalogue.servers.beta.discovery = nil
		Fixture.run({ catalogue = catalogue }, function(Servers, world)
			helpers.assert_eq(Servers.ORDER, { "alpha", "beta" })
			helpers.assert_not_nil(Servers.DISCOVERY.alpha)
			helpers.assert_nil(Servers.DISCOVERY.beta)
			helpers.assert_eq(world.logged("error", "server 'beta' has no discovery object; that server is never probed"), 1)
		end)
	end)

	helpers.it("drops an invalid thinking dialect and says only request fields apply", function()
		local catalogue = Fixture.catalogue()
		catalogue.thinking_dialect = "loud"
		catalogue.request_fields = { temperature_hint = 1 }
		Fixture.run({ catalogue = catalogue }, function(Servers, world)
			helpers.assert_eq(Servers.THINKING_DIALECT, {})
			helpers.assert_eq(Servers.REQUEST_FIELDS, { temperature_hint = 1 })
			helpers.assert_eq(world.logged("error", "thinking_dialect is invalid"), 1)
		end)
	end)

	helpers.it("logs a fingerprint it cannot use", function()
		local catalogue = Fixture.catalogue()
		catalogue.servers.beta.fingerprint = { model_field = "owned_by", equals = "beta" }
		Fixture.run({ catalogue = catalogue }, function(Servers, world)
			helpers.assert_eq(world.logged("error", "that row is not fingerprinted"), 1)
			helpers.assert_eq(Servers.ORDER, { "alpha", "beta" })
		end)
	end)
end)

helpers.describe("Local server request failures", function()
	for _, case in ipairs({
		{ nil, nil, "not_running" }, { 0, nil, "not_running" }, { "text", nil, "not_running" },
		{ "401", nil, "needs_key" }, { 403, nil, "needs_key" }, { 404, nil, "model_missing" },
		{ 400, "model X not found", "model_missing" }, { 400, "Model is NOT LOADED", "model_missing" },
		{ 400, "model x does not exist", "model_missing" }, { 400, "No model selected", "model_missing" },
		{ 400, "file not found", nil }, { 400, "model too large", nil }, { 400, nil, nil },
		{ 500, "model not found", nil },
	}) do
		helpers.it("classes HTTP " .. tostring(case[1]) .. " " .. tostring(case[2]) .. " as " .. tostring(case[3]), function()
			Fixture.run({}, function(Servers)
				helpers.assert_eq(Servers.classify_failure(case[1], case[2]), case[3])
			end)
		end)
	end

	helpers.it("tells what answered a probe", function()
		Fixture.run({}, function(Servers)
			local status, models = Servers.classify(Fixture.listing("m"))
			helpers.assert_eq(status, Servers.STATUS_UP)
			helpers.assert_eq(models, { "m" })
			helpers.assert_eq(Servers.classify({ ok = false, status = 403 }), Servers.STATUS_NEEDS_KEY)
			helpers.assert_eq(Servers.classify(nil), Servers.STATUS_DOWN)
			helpers.assert_eq(Servers.classify({ ok = false, status = 0, probe_error = true }),
				Servers.STATUS_UNAVAILABLE)
			helpers.assert_eq({ Servers.STATUS_UP, Servers.STATUS_NEEDS_KEY, Servers.STATUS_DOWN, Servers.STATUS_UNAVAILABLE },
				{ "up", "needs_key", "down", "unavailable" })
		end)
	end)

	helpers.it("reads the model ids of a models answer in order, or nothing", function()
		Fixture.run({}, function(Servers)
			helpers.assert_eq(Servers.models_from_body(Json.encode({ data = { { id = "b" }, { id = "a" } } })), { "b", "a" })
			helpers.assert_nil(Servers.models_from_body("<html>"))
			helpers.assert_eq(select("#", Servers.models_from_body("<html>")), 1)
		end)
	end)
end)
