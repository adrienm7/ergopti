--- tests/unit/core/network/bounds/test_http_client_redirect_hops.lua

--- ==============================================================================
--- MODULE: HttpClient Redirect Hops
--- DESCRIPTION:
--- What each hop of an adapter-followed redirect sends: method, body, headers
--- and URL, for each redirect status, each way two URLs can name one origin or
--- two, and each Location the adapter must refuse. A mistake here sends a user's
--- API key to another host, or loops for ever.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.network.http_client_scripted_fixture")

local run, answer, collector, levels = Fixture.run, Fixture.answer, Fixture.collector, Fixture.levels
local START = "https://api.test/a/start?key=1"

--- The method, URL, body and headers of one native call.
local function sent(world, index)
	local args = world.calls[index].args
	return { method = args[2], url = args[1], body = args[3], headers = args[4] }
end

helpers.describe("HttpClient redirect hops: method, body and headers", function()
	local HEADERS = { Authorization = "k", Accept = "a", ["Content-Type"] = "t", ["Content-Length"] = "2",
		["Transfer-Encoding"] = "chunked" }
	for _, case in ipairs({ { 301, "GET" }, { 302, "GET" }, { 303, "GET" }, { 307, "POST" }, { 308, "POST" } }) do
		helpers.it("turns a POST answered " .. case[1] .. " into a " .. case[2], function()
			run(function(HttpClient, world)
				local callback, results = collector()
				HttpClient.new().post(START, HEADERS, "{}", callback)
				answer(world, 1, case[1], "ignored", { location = "/next" })
				helpers.assert_eq(sent(world, 2), case[2] == "POST"
					and { method = "POST", url = "https://api.test/next", body = "{}", headers = HEADERS }
					or { method = "GET", url = "https://api.test/next", headers = { Authorization = "k", Accept = "a" } })
				helpers.assert_eq({ world.calls[2].api, world.calls[2].args.n, world.calls[2].args[7] },
					{ "doAsyncRequest", 7, false })
				helpers.assert_eq({ results, #world.timers }, { {}, 1 }, "one timeout spans every hop")
				answer(world, 2, 200, "done", { A = "1" })
				helpers.assert_eq(results, { { { ok = true, status = 200, body = "done", headers = { A = "1" } }, n = 1 } })
				helpers.assert_eq(world.logs, {})
			end)
		end)
		helpers.it("keeps the headers of a GET answered " .. case[1], function()
			run(function(HttpClient, world)
				HttpClient.new().get(START, HEADERS, function() end)
				answer(world, 1, case[1], "", { Location = "/next" })
				helpers.assert_eq(sent(world, 2), { method = "GET", url = "https://api.test/next", headers = HEADERS })
			end)
		end)
	end

	for _, status in ipairs({ 300, 304, 305, 306, 309 }) do
		helpers.it("hands status " .. status .. " back whatever its Location", function()
			run(function(HttpClient, world)
				local callback, results = collector()
				HttpClient.new().get(START, {}, callback)
				answer(world, 1, status, "b", { Location = "/next" })
				helpers.assert_eq(#world.calls, 1)
				helpers.assert_eq(results[1][1], { ok = false, status = status, body = "b", headers = { Location = "/next" },
					error = "HTTP " .. status })
			end)
		end)
	end

	for _, case in ipairs({
		{ "https://api.test/x", "https://api.test:443/next", true },
		{ "https://api.test:0443/x", "https://API.TEST/next", true },
		{ "http://api.test/x", "http://api.test:80/next", true },
		{ "https://[::1]:8080/x", "https://[::1]:8080/next", true },
		{ "https://api.test/x", "https://api.test:444/next", false },
		{ "https://api.test/x", "https://other.test/next", false },
		{ "http://api.test/x", "https://api.test/next", false },
		{ "http://api.test:443/x", "https://api.test/next", false },
	}) do
		helpers.it(string.format("%s credentials from %s to %s", case[3] and "keeps" or "drops", case[1], case[2]), function()
			run(function(HttpClient, world)
				local headers = { Authorization = "k", ["API-KEY"] = "k", Cookie = "k", cookie2 = "k", Accept = "a",
					["Proxy-Authorization"] = "k", ["X-API-Key"] = "k", ["X-Goog-Api-Key"] = "k" }
				HttpClient.new().get(case[1], headers, function() end)
				answer(world, 1, 307, "", { Location = case[2] })
				helpers.assert_eq(sent(world, 2), { method = "GET", url = case[2],
					headers = case[3] and headers or { Accept = "a" } })
			end)
		end)
	end
end)

helpers.describe("HttpClient redirect hops: the next URL", function()
	for _, case in ipairs({
		{ "https://api.test", "next", "https://api.test/next" },
		{ "https://api.test", "?q=1", "https://api.test/?q=1" },
		{ "https://api.test?old", "next", "https://api.test/next" },
		{ "https://api.test/a/b?old=/x/y", "next", "https://api.test/a/next" },
		{ "https://api.test:8443/a/b", "/c#f", "https://api.test:8443/c#f" },
		{ "https://api.test/a/b", "//other.test:81/c", "https://other.test:81/c" },
		{ "http://api.test/a/b", "//other.test/c", "http://other.test/c" },
		{ "https://api.test/a/b", "HTTPS://Other.test", "HTTPS://Other.test" },
		{ "https://api.test/a/b/c", "/x/../../y", "https://api.test/y" },
		{ "https://api.test/a/b/c", "/x/./y/..", "https://api.test/x/" },
		{ "https://api.test/a/b/c", "/x/.", "https://api.test/x/" },
		{ "https://api.test/a/b/c", "/.../..x/.y", "https://api.test/.../..x/.y" },
		{ "https://api.test/a/b/c", "time:zone/x", nil, "redirect Location uses an unsupported scheme" },
		{ "https://api.test/a/b/c", "x/time:zone", "https://api.test/a/b/x/time:zone" },
	}) do
		helpers.it("resolves " .. case[2] .. " on " .. case[1], function()
			run(function(HttpClient, world)
				-- A credential keeps an http base on the adapter's own hop path
				HttpClient.new().get(case[1], { Authorization = "k" }, function() end)
				answer(world, 1, 302, "", { Location = case[2] })
				helpers.assert_eq(world.calls[2] and world.calls[2].args[1], case[3])
				if case[4] then helpers.assert_eq(world.logs[1].text, "Redirect refused: " .. case[4] .. ".") end
			end)
		end)
	end

	local MALFORMED = "redirect Location is malformed"
	for _, case in ipairs({
		{ nil, MALFORMED }, { "", MALFORMED }, { 5, MALFORMED }, { "/a b", MALFORMED }, { "/a\\b", MALFORMED },
		{ "/a\0", MALFORMED }, { "mailto:a@b", "redirect Location uses an unsupported scheme" },
		{ "ftp://api.test/", "redirect URL uses an unsupported scheme" },
		{ "https://k@api.test/", "redirect URL has no safe authority" }, { "https://", "redirect URL has no safe authority" },
		{ "https://:1/", "redirect URL has no host" }, { "https://api.test:0/", "redirect URL has an invalid port" },
		{ "https://api.test:65536/", "redirect URL has an invalid port" },
		{ "https://api.test:100000/", "redirect URL has an invalid port" },
		{ "http://api.test/", "HTTPS cannot downgrade to HTTP" },
		{ "?key=1", "the chain returns to an earlier URL" }, { "start?key=1#f", "the chain returns to an earlier URL" },
		{ "#f", "the chain returns to an earlier URL" },
		{ "https://API.test:443/a/start?key=1", "the chain returns to an earlier URL" },
	}) do
		helpers.it("hands the redirect to " .. helpers.inspect(case[1]) .. " back", function()
			run(function(HttpClient, world)
				local callback, results = collector()
				local client = HttpClient.new()
				client.get(START, {}, callback)
				answer(world, 1, 302, "page", { Location = case[1], A = "1" })
				helpers.assert_eq(#world.calls, 1)
				helpers.assert_eq(results, { { { ok = false, status = 302, body = "", headers = { Location = case[1], A = "1" },
					error = "HTTP 302" }, n = 1 } })
				helpers.assert_eq(levels(world), { "error" })
				helpers.assert_eq(world.logs[1].text, "Redirect refused: " .. case[2] .. ".")
				helpers.assert_eq(client.isSettled(), true)
			end)
		end)
	end

	helpers.it("needs headers to follow, and reads one Location whatever its case", function()
		for _, case in ipairs({ { nil, 1 }, { "Location: /x", 1 }, { { LOCATION = "/x", [1] = "/y", Locations = "/z" }, 2 } }) do
			run(function(HttpClient, world)
				HttpClient.new().get(START, {}, function() end)
				answer(world, 1, 302, "", case[1])
				helpers.assert_eq(#world.calls, case[2])
			end)
		end
	end)
end)

helpers.describe("HttpClient redirect hops: the end of a chain", function()
	helpers.it("follows fifty hops and hands the fifty-first redirect back", function()
		run(function(HttpClient, world)
			local callback, results = collector()
			HttpClient.new().get("https://api.test/0", {}, callback)
			for hop = 1, 50 do answer(world, hop, 302, "", { Location = "/" .. hop }) end
			helpers.assert_eq({ #world.calls, #results }, { 51, 0 })
			answer(world, 51, 302, "page", { Location = "/51" })
			helpers.assert_eq(#world.calls, 51)
			helpers.assert_eq(results, { { { ok = false, status = 302, body = "", headers = { Location = "/51" },
				error = "HTTP 302" }, n = 1 } })
		end)
	end)

	helpers.it("refuses a chain that returns to a middle hop", function()
		run(function(HttpClient, world)
			local callback, results = collector()
			HttpClient.new().get("https://api.test/0", {}, callback)
			answer(world, 1, 302, "", { Location = "/1" })
			answer(world, 2, 302, "", { Location = "/2" })
			answer(world, 3, 302, "", { Location = "/1" })
			helpers.assert_eq({ #world.calls, results[1][1].status }, { 3, 302 })
		end)
	end)

	for _, mode in ipairs({ "raises", "answers false" }) do
		helpers.it("fails once when the second native call " .. mode, function()
			run(function(HttpClient, world)
				world.native = function(index)
					if index == 1 then return nil end
					if mode == "raises" then error("no socket", 0) end
					return false
				end
				local callback, results = collector()
				local client = HttpClient.new()
				helpers.assert_eq(client.get(START, {}, callback), true)
				answer(world, 1, 302, "", { Location = "/next" })
				helpers.assert_eq(results, { { { ok = false, status = 0, body = "", headers = {}, error = "HTTP 0" }, n = 1 } })
				helpers.assert_eq({ client.isActive(), client.isSettled() }, { false, true })
				helpers.assert_eq(levels(world), { "error" })
			end)
		end)
	end

	helpers.it("follows nothing once the request is cancelled or timed out", function()
		run(function(HttpClient, world)
			local callback, results = collector()
			local client = HttpClient.new()
			client.get(START, {}, callback)
			helpers.assert_eq(table.pack(client.cancel()), { false, "pending", n = 2 })
			answer(world, 1, 302, "", { Location = "/next" })
			helpers.assert_eq({ #world.calls, #results, client.isSettled() }, { 1, 0, true })
			client.get(START, {}, callback)
			world.timers[2].fire()
			answer(world, 2, 302, "", { Location = "/next" })
			helpers.assert_eq({ #world.calls, #results, results[1][1].error }, { 2, 1, "timeout" })
		end)
	end)
end)

return true
