--- tests/unit/core/network/bounds/test_http_client_requests.lua

--- ==============================================================================
--- MODULE: HttpClient Requests and Answers
--- DESCRIPTION:
--- The exact native call each request becomes, the exact refusal of each request
--- that must never leave, and the exact result of each native answer. The other
--- HttpClient tests follow lifecycles; here a wrong argument, a bound off by one
--- or a lost failure reason is what turns red.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.network.http_client_scripted_fixture")

local run, answer, collector, levels = Fixture.run, Fixture.answer, Fixture.collector, Fixture.levels
local URL = "http://api.test/v1"

--- Shows a value in a test name. A byte above ASCII becomes its escape: a name that
--- is not UTF-8 makes the CI report refuse the whole green run.
--- @param value any
--- @return string
local function printable(value)
	return (helpers.inspect(value):gsub("[\128-\255]", function(byte)
		return "\\" .. byte:byte()
	end))
end

helpers.describe("HttpClient requests: construction", function()
	local POLICY = "HttpClient.new(): cache_policy must name a supported native cache policy"
	local TIMEOUT = "HttpClient.new(): timeout_ms must be a finite positive number"
	for _, case in ipairs({
		{ "text options", "fast", "HttpClient.new(): options must be a table" },
		{ "a text redirect choice", { follow_redirects = "no" }, "HttpClient.new(): follow_redirects must be a boolean" },
		{ "an unknown cache policy", { cache_policy = "never" }, POLICY },
		{ "a numeric cache policy", { cache_policy = 5 }, POLICY },
		{ "a zero timeout", { timeout_ms = 0 }, TIMEOUT },
		{ "a negative timeout", { timeout_ms = -1 }, TIMEOUT },
		{ "a text timeout", { timeout_ms = "5" }, TIMEOUT },
		{ "a timeout that is no number", { timeout_ms = 0 / 0 }, TIMEOUT },
		{ "an endless timeout", { timeout_ms = math.huge }, TIMEOUT },
		{ "a negative endless timeout", { timeout_ms = -math.huge }, TIMEOUT },
	}) do
		helpers.it("refuses " .. case[1] .. " and blames the caller", function()
			run(function(HttpClient)
				local ok, err = pcall(function() local client = HttpClient.new(case[2]); return client end)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err:match("test_http_client_requests%.lua:%d+: (.*)$"), case[3])
			end)
		end)
	end

	for _, case in ipairs({ { nil, 30 }, { 1500, 1.5 }, { 1, 0.001 }, { 0.5, 0.0005 } }) do
		helpers.it("arms " .. case[2] .. " s for " .. tostring(case[1]) .. " ms", function()
			run(function(HttpClient, world)
				HttpClient.new({ timeout_ms = case[1] }).get(URL, nil, function() end)
				helpers.assert_eq(world.timers[1].delay, case[2])
			end)
		end)
	end
end)

helpers.describe("HttpClient requests: the native call", function()
	for _, case in ipairs({
		{ "a public GET", {}, "get", URL, { Accept = "a" }, nil, "asyncGet" },
		{ "a GET without headers", {}, "get", URL, nil, nil, "asyncGet" },
		{ "a public POST", {}, "post", URL, { Accept = "a" }, "{}", "asyncPost" },
		{ "a POST without a body", {}, "post", URL, nil, nil, "asyncPost" },
		{ "a fenced GET", { follow_redirects = false }, "get", URL, {}, nil, "doAsyncRequest", { false, false } },
		{ "a fenced HTTPS POST", { follow_redirects = false }, "post", "https://api.test/", {}, "x", "doAsyncRequest",
			{ false, false } },
		{ "a cached GET", { cache_policy = "ignoreLocalCache" }, "get", URL, {}, nil, "doAsyncRequest",
			{ "ignoreLocalCache", true } },
		{ "a cached fenced GET", { cache_policy = "returnCacheOrLoad", follow_redirects = false }, "get", URL, {}, nil,
			"doAsyncRequest", { "returnCacheOrLoad", false } },
		{ "an HTTPS GET", {}, "get", "HttpS://api.test/", {}, nil, "doAsyncRequest", { false, false } },
		{ "an HTTPS POST with a cache policy", { cache_policy = "protocolCachePolicy" }, "post", "https://api.test/", {}, "x",
			"doAsyncRequest", { "protocolCachePolicy", false } },
	}) do
		helpers.it("is exact for " .. case[1], function()
			run(function(HttpClient, world)
				local client, method, url, headers, body = HttpClient.new(case[2]), case[3], case[4], case[5], case[6]
				local callback = function() end
				local sent
				if method == "get" then sent = client.get(url, headers, callback)
				else sent = client.post(url, headers, body, callback) end
				helpers.assert_eq(sent, true)
				helpers.assert_eq(#world.calls, 1)
				local args = world.calls[1].args
				helpers.assert_eq(world.calls[1].api, case[7])
				if case[7] == "asyncGet" then
					helpers.assert_eq({ args.n, args[1], args[2] }, { 3, url, headers })
				elseif case[7] == "asyncPost" then
					helpers.assert_eq({ args.n, args[1], args[2], args[3] }, { 4, url, body, headers })
				else
					helpers.assert_eq({ args.n, args[1], args[2], args[3], args[4], args[6], args[7] },
						{ 7, url, method:upper(), body, headers, case[8][1], case[8][2] })
				end
				helpers.assert_eq(client.isActive(), true)
			end)
		end)
	end

	for _, policy in ipairs({ "protocolCachePolicy", "ignoreLocalCache", "ignoreLocalAndRemoteCache", "returnCacheOrLoad",
		"returnCacheDontLoad", "reloadRevalidatingCache" }) do
		helpers.it("hands the cache policy " .. policy .. " over", function()
			run(function(HttpClient, world)
				HttpClient.new({ cache_policy = policy }).get(URL, {}, function() end)
				helpers.assert_eq(world.calls[1].args[6], policy)
			end)
		end)
	end

	-- hs.http's own following would forward a credential to another origin
	for name, guarded in pairs({ ["API-Key"] = true, Authorization = true, Cookie = true, Cookie2 = true,
		["Proxy-Authorization"] = true, ["X-Api-Key"] = true, ["X-Goog-Api-Key"] = true,
		Accept = false, ["X-Authorization"] = false }) do
		helpers.it((guarded and "never lets" or "lets") .. " hs.http follow a request carrying " .. name, function()
			run(function(HttpClient, world)
				HttpClient.new().get(URL, { [name] = "v", ["User-Agent"] = "u" }, function() end)
				helpers.assert_eq(world.calls[1].api, guarded and "doAsyncRequest" or "asyncGet")
			end)
		end)
	end
end)

helpers.describe("HttpClient requests: refused before any native call", function()
	local EMPTY, CONTROL = "the URL must be a non-empty string", "the URL contains a control byte"
	local SCHEME = "the URL must be absolute HTTP or HTTPS"
	local AUTHORITY = "the URL must have a valid HTTP authority and path"
	local NATIVE = "headers cannot be represented by the native HTTP bridge"
	for _, case in ipairs({
		{ nil, nil, nil, EMPTY }, { "", nil, nil, EMPTY }, { 5, nil, nil, EMPTY },
		{ "http://a\0", nil, nil, CONTROL }, { "http://a\1", nil, nil, CONTROL }, { "http://a\31", nil, nil, CONTROL },
		{ "http://a\127", nil, nil, CONTROL },
		{ "api.test/v1", nil, nil, SCHEME }, { "ftp://api.test/", nil, nil, SCHEME }, { "xhttp://api.test/", nil, nil, SCHEME },
		{ "http:/api.test/", nil, nil, SCHEME }, { " http://api.test/", nil, nil, SCHEME },
		{ "http://api.test/a b", nil, nil, AUTHORITY }, { "http://api.test\\@x/", nil, nil, AUTHORITY },
		{ "http://", nil, nil, AUTHORITY }, { "http:///v1", nil, nil, AUTHORITY },
		{ "http://user@api.test/", nil, nil, AUTHORITY }, { "http://:80/", nil, nil, AUTHORITY },
		{ "http://[::1/", nil, nil, AUTHORITY }, { "http://a:b/", nil, nil, AUTHORITY },
		{ "http://a:0/", nil, nil, AUTHORITY }, { "http://a:65536/", nil, nil, AUTHORITY },
		{ "http://a:123456/", nil, nil, AUTHORITY }, { "http://a:0000/", nil, nil, AUTHORITY },
		{ URL, "Accept", nil, "headers must be a table" }, { URL, { "Accept" }, nil, NATIVE },
		{ URL, { Accept = 5 }, nil, NATIVE }, { URL, { Accept = "\200" }, nil, NATIVE },
		{ URL, { Accept = "a\nb" }, nil, NATIVE },
		{ URL, {}, 5, "the body must be a string" }, { URL, {}, {}, "the body must be a string" },
	}) do
		helpers.it(string.format("refuses %q", printable({ case[1], case[2], case[3] })), function()
			run(function(HttpClient, world)
				local callback, results = collector()
				local client = HttpClient.new()
				helpers.assert_eq(client.post(case[1], case[2], case[3], callback), false)
				helpers.assert_eq(results, { { { ok = false, status = 0, body = "", error = "invalid request: " .. case[4],
					error_kind = "invalid_request" }, n = 1 } })
				helpers.assert_eq({ #world.calls, #world.timers, client.isActive() }, { 0, 0, false })
				helpers.assert_eq(levels(world), { "error" })
			end)
		end)
	end

	for _, url in ipairs({ "http://a:1/", "http://a:65535/", "http://a:00080/", "http://a", "http://a?q=1", "http://a:/",
		"http://[::1]:8080/", "http://[::1]/", "HTTP://a/", "http://a/\200" }) do
		helpers.it("admits " .. printable(url), function()
			run(function(HttpClient, world)
				helpers.assert_eq(HttpClient.new().get(url, {}, function() end), true)
				helpers.assert_eq(world.calls[1].args[1], url)
			end)
		end)
	end
end)

helpers.describe("HttpClient requests: the answer", function()
	for _, case in ipairs({
		-- native status, body, headers; public ok, status, body, headers, error
		{ 199, "b", { A = "1" }, false, 199, "b", { A = "1" }, "HTTP 199" },
		{ 200, "b", { A = "1" }, true, 200, "b", { A = "1" }, nil },
		{ 299, "", nil, true, 299, "", {}, nil },
		{ 300, "b", {}, false, 300, "b", {}, "HTTP 300" },
		{ 404, nil, "raw", false, 404, "", {}, "HTTP 404" },
		{ 0, "b", { A = "1" }, false, 0, "b", { A = "1" }, "HTTP 0" },
		{ nil, "b", nil, false, 0, "b", {}, "HTTP 0" },
		{ "200", "b", nil, false, 0, "b", {}, "HTTP 0" },
		{ -1, "Offline", { A = "1" }, false, 0, "", {}, "Network request failed: Offline" },
		{ -1, " No\r\n\tnetwork. \n", nil, false, 0, "", {}, "Network request failed: No network." },
		{ -1, "", nil, false, 0, "", {}, "Network request failed" },
		{ -1, "\n \t", nil, false, 0, "", {}, "Network request failed" },
		{ -1, nil, nil, false, 0, "", {}, "Network request failed" },
		{ -1, ("x"):rep(240), nil, false, 0, "", {}, "Network request failed: " .. ("x"):rep(240) },
		{ -1, ("x"):rep(241), nil, false, 0, "", {}, "Network request failed: " .. ("x"):rep(240) .. "…" },
	}) do
		for _, url in ipairs({ URL, "https://api.test/v1" }) do
			helpers.it(string.format("reads %s of %s", tostring(case[1]), url), function()
				run(function(HttpClient, world)
					local callback, results = collector()
					local client = HttpClient.new()
					client.get(url, {}, callback)
					answer(world, 1, case[1], case[2], case[3])
					helpers.assert_eq(results, { { { ok = case[4], status = case[5], body = case[6], headers = case[7],
						error = case[8] }, n = 1 } })
					helpers.assert_eq({ client.isActive(), client.isSettled() }, { false, true })
					helpers.assert_eq(world.cancelled, { world.timers[1].handle })
					answer(world, 1, 200, "again", {})
					helpers.assert_eq(#results, 1)
				end)
			end)
		end
	end

	helpers.it("survives a missing callback and records one that raises", function()
		run(function(HttpClient, world)
			local client = HttpClient.new()
			client.get(URL, {}, nil)
			answer(world, 1, 200, "", {})
			helpers.assert_eq(world.logs, {})
			client.get(URL, {}, function() error("broken reader") end)
			answer(world, 2, 200, "", {})
			helpers.assert_eq(levels(world), { "error" })
			helpers.assert_contains(world.logs[1].text, "broken reader")
			helpers.assert_contains(world.logs[1].text, "stack traceback")
			helpers.assert_eq(client.isSettled(), true)
		end)
	end)

	for _, mode in ipairs({ "raises", "answers false" }) do
		for _, url in ipairs({ URL, "https://api.test/v1" }) do
			helpers.it("reports a native call to " .. url .. " that " .. mode, function()
				run(function(HttpClient, world)
					world.native = function()
						if mode == "raises" then error("bad argument", 0) end
						return false
					end
					local callback, results = collector()
					local client = HttpClient.new()
					helpers.assert_eq(client.get(url, {}, callback), false)
					local cause = mode == "raises" and "bad argument" or "false"
					helpers.assert_eq(results, { { url == URL
						and { ok = false, status = 0, body = "", error = cause, error_kind = "native_dispatch" }
						or { ok = false, status = 0, body = "", headers = {}, error = "HTTP 0" }, n = 1 } })
					helpers.assert_eq({ client.isActive(), client.isSettled(), #world.cancelled }, { false, true, 1 })
					helpers.assert_eq(levels(world), { "error" })
					helpers.assert_contains(world.logs[1].text, cause)
				end)
			end)
		end
	end
end)

helpers.describe("HttpClient encoders", function()
	helpers.it("encode every byte outside the unreserved set", function()
		run(function(HttpClient)
			helpers.assert_eq(HttpClient.encodePathSegment("a/b c~é"), "a%2Fb%20c~%C3%A9")
			helpers.assert_eq({ HttpClient.encodePathSegment(nil), HttpClient.encodePathSegment(5) }, { "", "5" })
		end)
	end)
	helpers.it("fall back when the native encoder is missing, and say so", function()
		run(function(HttpClient, world)
			helpers.assert_eq(HttpClient.encodeForQuery("a&b"), "a%26b")
			helpers.assert_eq(levels(world), { "error" })
			hs.http.encodeForQuery = function(text) return "native:" .. text end
			helpers.assert_eq(HttpClient.encodeForQuery("a&b"), "native:a&b")
			helpers.assert_eq(#world.logs, 1)
			hs.http.encodeForQuery = function() return 5 end
			helpers.assert_eq(HttpClient.encodeForQuery("a&b"), "a%26b")
			helpers.assert_eq(#world.logs, 2)
		end)
	end)
end)

return true
