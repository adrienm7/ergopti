--- tests/unit/core/network/adapters/client_ports/test_http_client_ports.lua

--- ==============================================================================
--- MODULE: Managed HttpClient, What Each Port Hands On
--- DESCRIPTION:
--- The managed suites drive core/network/adapters/http_client.lua over its real
--- coordinator. Here the coordinator and the curl engine are recorders, so each
--- port's own work is pinned:
--- 1. the one coordinator built, and every refusal that never reaches it;
--- 2. the request captured from the caller's options, and what is stripped;
--- 3. the preparation run under the reservation of an owned request;
--- 4. the ports after a stop.
--- ==============================================================================

local helpers = require("tests.helpers")

local URL = "https://destination.example/x"
local TOKEN, PREPARED = { "token" }, { ["x-prepared"] = "1" }

--- Loads the client over recorders.
--- @param config table|nil { policy = false, preflight = function, on_policy, on_new, no_coordinator }
--- @return table client, table seen
local function load(config)
	config = config or {}
	local seen = { starts = {}, preflights = {}, errors = 0, warnings = 0, loads = 0, shutdowns = 0 }
	local modules = {
		["core.network.adapters.curl_http_client"] = {
			HAS_ASYNC = "async marker", dispatch_owned = function() end, rebind_prepared_headers = function() end,
			default_timeout_ms = function() return 4321 end,
			preflight = function(url, headers, body, request)
				seen.preflights[#seen.preflights + 1] = { url = url, headers = headers, body = body, request = request }
				if config.preflight then return config.preflight(request) end
				return true, nil, TOKEN, PREPARED, true
			end,
		},
		["core.network.engine.http_output_target"] = { "output" }, ["core.network.adapters.system_proxy"] = { "proxy" },
		["core.network.engine.proxy_policy"] = {
			environment = function() end,
			load = function()
				seen.loads = seen.loads + 1
				if config.on_policy then config.on_policy(seen.client) end
				if config.policy == false then return nil, "proxy-policy-unavailable" end
				return "policy"
			end,
		},
		["core.network.engine.managed_redirect_policy"] = { load = function() end },
		["core.network.engine.managed_http"] = { new = function(ports)
			seen.ports = ports
			if config.on_new then config.on_new(seen.client) end
			if config.no_coordinator then return nil, "coordinator refused" end
			return {
				start = function(...) seen.starts[#seen.starts + 1] = { ... }; return { started = "operation " .. #seen.starts } end,
				cancel = function(owner) seen.cancelled = owner; return "cancel answer" end,
				is_active = function(owner) seen.active = owner; return "active answer" end,
				shutdown = function() seen.shutdowns = seen.shutdowns + 1; return "shutdown answer" end,
			}
		end },
		["core.logger.engine.monotonic"] = { now_ms = function() return 1000 end },
		["core.network.engine.managed_http_deadline"] = { start = function(...) seen.pause = { ... }; return "pause" end },
		["core.network.engine.managed_http_resume"] = { new = function(ports) seen.resume = ports; return "resume" end },
		["core.logger.engine.shim"] = {
			error = function(tag) assert(tag == "core.network.adapters.http_client"); seen.errors = seen.errors + 1 end,
			warn = function(tag) assert(tag == "core.network.adapters.http_client"); seen.warnings = seen.warnings + 1 end,
		},
	}
	local names = {}
	for name in pairs(modules) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, value in pairs(modules) do package.loaded[name] = value end
	local ok, client = pcall(helpers.fresh_module, "core.network.adapters.http_client")
	restore()
	if not ok then error(client, 0) end
	seen.client, seen.modules = client, modules
	return client, seen
end

--- The refusal envelope of a message.
local function refusal(message) return { ok = false, status = 0, body = "", error = message } end

--- Records every call of a callback.
local function recorder()
	local got = {}
	return function(...) got[#got + 1] = { ... } end, got
end

local function yes() return true end

helpers.describe("http client ports: the coordinator", function()
	helpers.it("(http-client-ports) builds it once, on the first request, from the driver's bindings", function()
		local client, seen = load()
		helpers.assert_eq(client.HAS_ASYNC, "async marker")
		helpers.assert_eq({ client.isActive("a"), client.cancel("a"), seen.loads }, { false, true, 0 })
		client.get(URL, {}, nil, function() end)
		client.get(URL, {}, nil, function() end)
		helpers.assert_eq(seen.loads, 1)
		local curl, policy = seen.modules["core.network.adapters.curl_http_client"], seen.modules["core.network.engine.proxy_policy"]
		local output = seen.modules["core.network.engine.http_output_target"]
		local expected = { policy = "policy", proxy = seen.modules["core.network.adapters.system_proxy"], curl = curl.dispatch_owned,
			redirect = seen.modules["core.network.engine.managed_redirect_policy"].load, output = output,
			clock = seen.modules["core.logger.engine.monotonic"].now_ms, deadline = seen.modules["core.network.engine.managed_http_deadline"].start,
			environment = policy.environment, prepare_headers = curl.rebind_prepared_headers, resume = "resume" }
		for key, value in pairs(expected) do helpers.assert_true(rawequal(seen.ports[key], value), key) end
		helpers.assert_true(rawequal(seen.resume.output, output))
		seen.ports.report("fault"); seen.resume.warn("interrupted")
		helpers.assert_eq({ seen.errors, seen.warnings }, { 1, 1 })
		local elapsed = function() end
		helpers.assert_eq(seen.resume.pause(250, elapsed), "pause")
		helpers.assert_eq(seen.pause, { 1250, elapsed })
		helpers.assert_eq({ client.isActive(""), seen.active }, { "active answer", "default" })
		helpers.assert_eq({ client.cancel(7), seen.cancelled }, { "cancel answer", "default" })
		helpers.assert_eq({ client.isActive("a"), seen.active, client.cancel("b"), seen.cancelled }, { "active answer", "a", "cancel answer", "b" })
	end)

	helpers.it("(http-client-ports) takes the shipped retry policy, and refuses an unreadable one", function()
		local client, seen = load()
		client.get(URL, {}, nil, function() end)
		helpers.assert_type(seen.resume.policy(), "table")
		local restore = helpers.keep_loaded({ "core.fs.engine.paths" })
		package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
		local ok, err = pcall(seen.resume.policy)
		restore()
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "the shipped download retry policy is unreadable")
	end)

	helpers.it("(http-client-ports) keeps its first failure for every later request", function()
		for reason, config in pairs({ ["proxy-policy-unavailable"] = { policy = false }, ["coordinator refused"] = { no_coordinator = true } }) do
			local client, seen = load(config)
			for _ = 1, 2 do
				local callback, got = recorder()
				local started, operation = client.get(URL, {}, nil, callback)
				helpers.assert_eq(started, false)
				helpers.assert_eq(got, { { refusal(reason) } })
				helpers.assert_eq(operation:settled_result(), refusal(reason))
			end
			local callback, got = recorder()
			helpers.assert_eq(client.get_owned(URL, {}, nil, callback):settled_result(), refusal(reason))
			helpers.assert_eq(got, {}, "an owned refusal is read from its operation")
			helpers.assert_eq(seen.loads, 1)
			helpers.assert_eq(client.shutdown(), true)
		end
	end)

	helpers.it("(http-client-ports) abandons a coordinator built while the client stops", function()
		local function stop(client) client.shutdown() end
		for index, config in ipairs({ { on_policy = stop }, { on_new = stop }, { on_new = stop, no_coordinator = true } }) do
			for _, port in ipairs({ "get", "get_owned" }) do
				local client, seen = load(config)
				local callback, got = recorder()
				local first, second = client[port](URL, {}, nil, callback)
				helpers.assert_eq((second or first):settled_result(), refusal("HTTP client stopped"), port .. index)
				helpers.assert_eq(got, {}, "a stop delivers nothing")
				helpers.assert_eq(seen.ports ~= nil, index > 1, port .. index)
				helpers.assert_eq(seen.shutdowns, index == 2 and 1 or 0, port .. index)
				helpers.assert_eq(#seen.starts, 0)
			end
		end
	end)
end)

helpers.describe("http client ports: a refusal", function()
	helpers.it("(http-client-ports) is a settled operation that isolates its callbacks", function()
		local client, seen = load()
		local callback, got = recorder()
		local started, operation = client.get(URL, {}, { timeout_ms = 0 }, callback)
		helpers.assert_eq({ started, operation.started, operation:is_settled(), operation:cancel() }, { false, false, true, true })
		helpers.assert_eq(operation:settled_result(), refusal("HTTP timeout is invalid"))
		helpers.assert_eq(got, { { refusal("HTTP timeout is invalid") } })
		local listener, heard = recorder()
		helpers.assert_eq({ operation:on_settled(listener), operation:on_settled("x"), #heard }, { true, false, 1 })
		helpers.assert_eq(seen.errors, 0)
		helpers.assert_eq(operation:on_settled(error), true)
		helpers.assert_eq(seen.errors, 1)
		client.get(URL, {}, { timeout_ms = 0 }, error)
		helpers.assert_eq(seen.errors, 2)
		client.get(URL, {}, { timeout_ms = 0 }, nil)
		helpers.assert_eq(seen.errors, 2)
	end)

	helpers.it("(http-client-ports) names the curl engine's own refusal, or its missing headers", function()
		local cases = {
			{ function() return false, "HTTP URL is invalid" end, "HTTP URL is invalid" },
			{ function() return true, nil, nil, PREPARED, true end, "HTTP prepared headers unavailable" },
			{ function() return true, nil, TOKEN, nil, true end, "HTTP prepared headers unavailable" },
			{ function() return true, nil, TOKEN, PREPARED, nil end, "HTTP redirect admission unavailable" },
		}
		for index, case in ipairs(cases) do
			local client, seen = load({ preflight = case[1] })
			local callback, got = recorder()
			client.get(URL, {}, { follow_redirects = true }, callback)
			helpers.assert_eq(got, { { refusal(case[2]) } }, "case " .. index)
			helpers.assert_eq({ #seen.starts, seen.loads }, { 0, 0 }, "case " .. index)
			client.get_owned(URL, {}, { follow_redirects = true }, function() end)
			helpers.assert_eq({ seen.starts[1][7].prepare() }, { nil, case[2] }, "case " .. index)
		end
	end)
end)

helpers.describe("http client ports: the redirect ownership", function()
	helpers.it("(http-client-ports) refuses redirect and ETag options the port cannot own", function()
		local AFFINITY, OWNERSHIP = "HTTP ETag affinity ownership is unavailable", "HTTP managed redirect ownership is unavailable"
		local etag = { follow_redirects = true, etag_affinity = true, etag_save = "/s", etag_compare = "/c" }
		local managed = { follow_redirects = true, managed_redirects = true }
		--- One option set with some fields replaced; false removes a field.
		local function with(base, overrides)
			local value = {}
			for key, field in pairs(base) do value[key] = field end
			for key, field in pairs(overrides) do value[key] = field ~= "none" and field or nil end
			return value
		end
		local cases = {
			{ etag, nil }, { with(etag, { etag_compare = "none" }), nil }, { with(etag, { etag_affinity = "yes" }), "HTTP ETag affinity option is invalid" },
			{ with(etag, { follow_redirects = "none" }), AFFINITY }, { with(etag, { etag_save = "none" }), AFFINITY },
			{ with(etag, { output_path = "/o" }), AFFINITY }, { with(etag, { output_target = {} }), AFFINITY },
			{ { etag_affinity = false, etag_save = "/s" }, nil },
			{ managed, nil }, { with(managed, { managed_redirects = 1 }), "HTTP managed redirect option is invalid" },
			{ with(managed, { follow_redirects = "none" }), OWNERSHIP }, { with(managed, { output_path = "/o" }), OWNERSHIP },
			{ with(managed, { output_target = {} }), OWNERSHIP }, { with(managed, { etag_save = "/s" }), OWNERSHIP },
			{ with(managed, { etag_compare = "/c" }), OWNERSHIP }, { with(managed, { etag_compare = "/c", etag_save = "/s" }), nil },
			{ { managed_redirects = false, etag_save = "/s" }, nil },
		}
		local client, seen = load()
		for index, case in ipairs(cases) do
			client.get_owned(URL, {}, case[1], function() end)
			local prepared, err = seen.starts[#seen.starts][7].prepare()
			helpers.assert_eq({ prepared ~= nil, err }, { case[2] == nil, case[2] }, "case " .. index)
		end
		local _, legacy = client.get(URL, {}, managed, function() end)
		helpers.assert_eq(legacy:settled_result().error, OWNERSHIP, "only an owned port walks its redirects")
		for options, reason in pairs({ [etag] = AFFINITY, [managed] = OWNERSHIP }) do
			client.post_stream_owned(URL, {}, "", options, function() end, function() end)
			helpers.assert_eq({ seen.starts[#seen.starts][7].prepare() }, { nil, reason })
			local callback, got = recorder()
			client.post(URL, {}, "", callback, options)
			helpers.assert_eq(got[1][1].error, reason)
			client.delete_owned(URL, {}, nil, with(options, { authorized = yes }), function() end)
			helpers.assert_eq({ seen.starts[#seen.starts][7].prepare() }, { nil, reason })
			client.download_output_owned(URL, {}, {}, with(options, { authorized = yes }), function() end)
			helpers.assert_eq({ seen.starts[#seen.starts][7].prepare() }, { nil, reason })
		end
	end)
end)

helpers.describe("http client ports: the legacy requests", function()
	helpers.it("(http-client-ports) captures the options without their private fields", function()
		local client, seen = load()
		local options = { owner = "o", timeout_ms = "250", max_body_bytes = 9, single_hop_redirect = true, single_hop_receipt_bytes = 1,
			single_hop_url_bytes = 2, prepared_headers = {}, owned_api = true, method = "PUT" }
		local headers, callback = { a = "b" }, function() end
		helpers.assert_eq({ client.get(URL, headers, options, callback) }, { "operation 1", { started = "operation 1" } })
		local request = { owner = "o", timeout_ms = 250, max_body_bytes = 9, method = "GET", buffered = true, owned_api = false,
			prepared_headers = TOKEN }
		helpers.assert_eq(seen.starts[1], { URL, PREPARED, nil, request, nil, callback })
		helpers.assert_true(rawequal(seen.preflights[1].headers, headers))
		helpers.assert_eq(options.timeout_ms, "250", "the caller's table is left alone")
		client.get(URL, "headers", "options", callback)
		helpers.assert_eq(seen.preflights[2].headers, {})
		helpers.assert_eq({ seen.starts[2][4].owner, seen.starts[2][4].timeout_ms }, { "default", 4321 })
		for index, value in ipairs({ -1, 0, 1.5 }) do
			local _, operation = client.get(URL, {}, { timeout_ms = value }, nil)
			helpers.assert_eq(operation:settled_result().error, "HTTP timeout is invalid", "timeout " .. index)
		end
		client.get(URL, {}, { timeout_ms = 1 }, nil)
		helpers.assert_eq(seen.starts[3][4].timeout_ms, 1)
	end)

	helpers.it("(http-client-ports) never shows curl a caller's own prepared headers", function()
		local client, seen
		client, seen = load({ preflight = function(request)
			seen.prepared = request.prepared_headers ~= nil
			return true, nil, TOKEN, PREPARED, true
		end })
		client.get(URL, {}, { prepared_headers = { "forged" } }, nil)
		helpers.assert_eq(seen.prepared, false)
		client.get_owned(URL, {}, { prepared_headers = { "forged" } }, nil)
		seen.starts[2][7].prepare()
		helpers.assert_eq(seen.prepared, false)
	end)

	helpers.it("(http-client-ports) follows redirects natively only as far as curl admitted them", function()
		for _, admitted in ipairs({ true, false }) do
			local client, seen = load({ preflight = function() return true, nil, TOKEN, PREPARED, admitted end })
			client.get(URL, {}, { follow_redirects = true }, nil)
			helpers.assert_eq(seen.starts[1][4].follow_redirects, admitted)
			client.get(URL, {}, {}, nil)
			helpers.assert_nil(seen.starts[2][4].follow_redirects)
			client.get_owned(URL, {}, { follow_redirects = true }, nil)
			helpers.assert_eq(seen.starts[3][7].prepare().follow_redirects, admitted)
			client.get_owned(URL, {}, { follow_redirects = true, managed_redirects = true }, nil)
			helpers.assert_eq(seen.starts[4][7].prepare().follow_redirects, true, "managed hops keep the caller's request")
		end
	end)

	helpers.it("(http-client-ports) sends each method with its body and callbacks", function()
		local client, seen = load()
		local function chunk() end
		local function done() end
		helpers.assert_eq(client.post(URL, nil, nil, done, { owner = "p" }), "operation 1")
		helpers.assert_eq(client.postStream(URL, {}, "body", nil, chunk, done), "operation 2")
		helpers.assert_eq({ client.download(URL, nil, "/tmp/target", { owner = "d", follow_redirects = false, output_path = "/x" }, done) },
			{ "operation 3", { started = "operation 3" } })
		client.post(URL, {}, "text", done)
		local function brief(index)
			local start = seen.starts[index]
			local request = start[4]
			return { body = start[3], method = request.method, buffered = request.buffered, owned = request.owned_api, owner = request.owner,
				follow = request.follow_redirects, path = request.output_path, chunk = start[5] == chunk, done = start[6] == done }
		end
		helpers.assert_eq(brief(1), { body = "", method = "POST", buffered = true, owned = false, owner = "p", chunk = false, done = true })
		helpers.assert_eq(brief(2), { body = "body", method = "POST", buffered = false, owned = false, owner = "default", chunk = true, done = true })
		helpers.assert_eq(brief(3), { method = "GET", buffered = true, owned = false, owner = "d", follow = true, path = "/tmp/target",
			chunk = false, done = true })
		helpers.assert_eq(brief(4).body, "text")
		client.postStream(URL, "x", 7, nil, chunk, done)
		helpers.assert_eq({ seen.preflights[5].headers, seen.preflights[5].body }, { {}, "" })
		for index, destination in ipairs({ "relative", "", 7 }) do
			local callback, got = recorder()
			local started, operation = client.download(URL, {}, destination, nil, callback)
			helpers.assert_eq({ started, operation:settled_result() }, { false, refusal("invalid download path") }, "path " .. index)
			helpers.assert_eq(got, { { refusal("invalid download path") } }, "path " .. index)
		end
	end)
end)

helpers.describe("http client ports: the owned requests", function()
	helpers.it("(http-client-ports) reserves the owner before preparing anything", function()
		local client, seen = load()
		local function done() end
		local options = { owner = "o", timeout_ms = "250", absolute_deadline_ms = 0, failure_log_level = "warn", authorized = yes,
			single_hop_redirect = true, single_hop_receipt_bytes = 1, single_hop_url_bytes = 2, prepared_headers = {}, max_body_bytes = 9 }
		helpers.assert_eq(client.get_owned(URL, { a = "b" }, options, done), { started = "operation 1" })
		local start = seen.starts[1]
		helpers.assert_eq({ start[1], start[2], start[3], start[4], start[5], start[6] }, { URL, { a = "b" }, nil, { owner = "o", timeout_ms = 250,
			method = "GET", buffered = true, owned_api = true, absolute_deadline_ms = 0, failure_log_level = "warn" }, nil, done })
		helpers.assert_eq(#seen.preflights, 0)
		helpers.assert_true(start[7].authorized == yes)
		local captured, err, prepared = start[7].prepare()
		helpers.assert_eq(captured, { owner = "o", timeout_ms = 250, absolute_deadline_ms = 0, failure_log_level = "warn", authorized = yes,
			method = "GET", buffered = true, owned_api = true, prepared_headers = TOKEN, max_body_bytes = 9 })
		helpers.assert_nil(err)
		helpers.assert_true(prepared == PREPARED)
		helpers.assert_eq({ seen.preflights[1].url, seen.preflights[1].headers, seen.preflights[1].body }, { URL, { a = "b" } })
		client.get_owned(URL, "x", nil, done)
		helpers.assert_eq(seen.starts[2][2], {})
		helpers.assert_eq(seen.starts[2][4], { owner = "default", timeout_ms = 4321, method = "GET", buffered = true, owned_api = true,
			failure_log_level = "error" })
		helpers.assert_nil(seen.starts[2][7].authorized)
	end)

	helpers.it("(http-client-ports) refuses an unusable authorization or log level at once", function()
		local client, seen = load()
		local callback, got = recorder()
		helpers.assert_eq(client.get_owned(URL, {}, { authorized = "yes" }, callback):settled_result().error, "owned request authorization is invalid")
		helpers.assert_eq(client.get_owned(URL, {}, { failure_log_level = "debug" }, callback):settled_result().error, "HTTP failure log level is invalid")
		helpers.assert_eq({ got, seen.loads }, { {}, 0 })
		for _, level in ipairs({ "error", "warn", "info", "caller" }) do
			client.get_owned(URL, {}, { failure_log_level = level }, callback)
			helpers.assert_eq(seen.starts[#seen.starts][4].failure_log_level, level)
		end
	end)

	helpers.it("(http-client-ports) refuses an unusable time bound under the reservation", function()
		local client, seen = load()
		for index, value in ipairs({ -1, 0, 1.5, math.huge }) do
			client.get_owned(URL, {}, { timeout_ms = value }, nil)
			local start = seen.starts[#seen.starts]
			helpers.assert_eq(start[4].timeout_ms, 0, "timeout " .. index)
			helpers.assert_eq({ start[7].prepare() }, { nil, "HTTP timeout is invalid" }, "timeout " .. index)
		end
		client.get_owned(URL, {}, { timeout_ms = 1 }, nil)
		helpers.assert_eq(seen.starts[#seen.starts][7].prepare().timeout_ms, 1)
		for index, value in ipairs({ -1, 0 / 0, math.huge, "9" }) do
			client.get_owned(URL, {}, { absolute_deadline_ms = value }, nil)
			local start = seen.starts[#seen.starts]
			helpers.assert_nil(start[4].absolute_deadline_ms, "deadline " .. index)
			helpers.assert_eq({ start[7].prepare() }, { nil, "HTTP absolute deadline is invalid" }, "deadline " .. index)
		end
		helpers.assert_eq(#seen.preflights, 1)
	end)
end)

helpers.describe("http client ports: the owned methods", function()
	helpers.it("(http-client-ports) streams a POST that needs no authorization of its own", function()
		local client, seen = load()
		local function chunk() end
		local function done() end
		client.post_stream_owned(URL, nil, 7, nil, chunk, done)
		local start = seen.starts[1]
		helpers.assert_eq({ start[2], start[3], start[4].method, start[4].buffered, start[5] == chunk, start[6] == done },
			{ {}, "", "POST", false, true, true })
		helpers.assert_eq(start[7].authorized(), true)
		helpers.assert_true(rawequal(start[7].prepare().authorized, start[7].authorized), "the request is prepared with the authorization it was given")
		helpers.assert_eq(start[7].prepare().buffered, false)
		client.post_stream_owned(URL, {}, "body", { authorized = yes }, chunk, done)
		helpers.assert_eq(seen.starts[2][3], "body")
		helpers.assert_true(seen.starts[2][7].authorized == yes)
	end)

	helpers.it("(http-client-ports) deletes only with the caller's authorization and a text body", function()
		local client, seen = load()
		local callback, got = recorder()
		for _, options in ipairs({ {}, { authorized = true }, "none" }) do
			helpers.assert_eq(client.delete_owned(URL, {}, "{}", options, callback):settled_result().error, "owned DELETE authorization unavailable")
		end
		helpers.assert_eq(client.delete_owned(URL, {}, {}, { authorized = yes }, callback):settled_result().error, "HTTP DELETE body is invalid")
		helpers.assert_eq({ got, seen.loads }, { {}, 0 })
		client.delete_owned(URL, { a = "b" }, "{}", { authorized = yes }, callback)
		client.delete_owned(URL, nil, nil, { authorized = yes }, callback)
		local start = seen.starts[1]
		helpers.assert_eq({ start[2], start[3], start[4].method, start[4].buffered, start[5], start[6] == callback },
			{ { a = "b" }, "{}", "DELETE", true, nil, true })
		helpers.assert_eq({ seen.starts[2][2], seen.starts[2][3] }, { {}, nil })
	end)

	helpers.it("(http-client-ports) downloads an archive into the caller's target, walking redirects itself", function()
		local client, seen = load()
		local target, callback = { "target" }, function() end
		for _, options in ipairs({ {}, { authorized = "yes" }, "none" }) do
			helpers.assert_eq(client.download_output_owned(URL, {}, target, options, callback):settled_result().error,
				"owned archive authorization unavailable")
		end
		helpers.assert_eq(seen.loads, 0)
		--- Prepares one archive request.
		local function prepare(extra)
			local options = { authorized = yes }
			for key, value in pairs(extra or {}) do options[key] = value end
			client.download_output_owned(URL, nil, target, options, callback)
			return seen.starts[#seen.starts][7].prepare()
		end
		for index, case in ipairs({ { nil, false }, { { follow_redirects = true }, true }, { { follow_redirects = false }, false },
			{ { output_target = target }, false } }) do
			local captured = prepare(case[1])
			helpers.assert_eq({ captured.archive_redirects, captured.follow_redirects }, { case[2], false }, "case " .. index)
			helpers.assert_true(captured.output_target == target, "case " .. index)
		end
		helpers.assert_eq({ prepare({ output_target = { "target" } }) }, { nil, "archive output target mismatch" })
		helpers.assert_eq({ prepare({ follow_redirects = 1 }) }, { nil, "archive redirect option is invalid" })
		local start = seen.starts[1]
		helpers.assert_eq({ start[2], start[3], start[4].method, start[4].buffered, start[5], start[6] == callback }, { {}, nil, "GET", false, nil, true })
	end)
end)

helpers.describe("http client ports: after a stop", function()
	helpers.it("(http-client-ports) refuses every port without a callback, and reports the retirement", function()
		for _, warm in ipairs({ true, false }) do
			local client, seen = load()
			if warm then client.get(URL, {}, nil, nil) end
			helpers.assert_eq(client.shutdown(), warm and "shutdown answer" or true)
			local callback, got = recorder()
			local stopped = refusal("HTTP client stopped")
			local options = { authorized = yes }
			local _, get = client.get(URL, {}, nil, callback)
			local started, download = client.download(URL, {}, "relative", nil, callback)
			helpers.assert_eq(started, false)
			local operations = { get, download, client.get_owned(URL, {}, { authorized = "bad" }, callback),
				client.post_stream_owned(URL, {}, "", options, callback, callback), client.delete_owned(URL, {}, "", nil, callback),
				client.download_output_owned(URL, {}, {}, nil, callback) }
			for index = 1, 6 do helpers.assert_eq(operations[index]:settled_result(), stopped, "port " .. index) end
			helpers.assert_eq({ client.post(URL, {}, "", callback), client.postStream(URL, {}, "", nil, callback, callback) }, { false, false })
			helpers.assert_eq(got, {})
			helpers.assert_eq(#seen.preflights, warm and 1 or 0)
			helpers.assert_eq(seen.loads, warm and 1 or 0)
		end
	end)

	helpers.it("(http-client-ports) starts nothing when the stop arrives during the preflight", function()
		local client, seen
		client, seen = load({ preflight = function() client.shutdown(); return true, nil, TOKEN, PREPARED, true end })
		local callback, got = recorder()
		local _, operation = client.get(URL, {}, nil, callback)
		helpers.assert_eq(operation:settled_result(), refusal("HTTP client stopped"))
		helpers.assert_eq({ got, seen.loads }, { {}, 0 })
	end)
end)

return helpers
