--- tests/unit/core/network/engine/test_http_redirect_edges.lua

--- ==============================================================================
--- MODULE: Buffered GET Redirect Policy Boundaries
--- DESCRIPTION:
--- Hand-written laws and receipts at every limit of the redirect policy: the
--- absolute URL grammar (RFC 3986 authorities, RFC 4291 IPv6 text), the 16-bit
--- port, the status range, and the exact decision for each broken receipt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Redirect = require("core.network.engine.http_redirect")

local UNAVAILABLE = "HTTP redirect policy unavailable"

--- @param changes table|nil Fields of the buffered GET law to replace.
--- @return table
local function redirect_data(changes)
	local law = { format = "curl-single-hop-v1", status_min = 300, status_max = 399, max_hops = 3, max_url_bytes = 60,
		max_native_receipt_bytes = 500 }
	for key, change in pairs(changes or {}) do law[key] = change end
	return { sensitive_headers = { "authorization", "x-api-key2" }, buffered_get = law }
end

local TRANSPORT = { allowed_schemes = { "http", "https" } }
local policy = assert(Redirect.new(redirect_data(), TRANSPORT))

--- Lists of the declared length that are not dense: an unexpected key hides the
--- hole at one, so only looking at each key tells them from a real list.
local function not_lists(first, second)
	return { "text", {}, { first, nil, second }, { nil, second, extra = first }, { nil, second, [0] = first },
		{ nil, second, [5] = first }, { nil, second, [1.5] = first } }
end

helpers.describe("redirect policy: canonical data", function()
	--- @param redirect any
	--- @param transport any
	--- @param label string
	local function refused(redirect, transport, label)
		local built, reason = Redirect.new(redirect, transport)
		helpers.assert_eq({ built == nil, reason }, { true, UNAVAILABLE }, label)
	end

	helpers.it("publishes the bounds the native adapter needs", function()
		helpers.assert_eq({ policy.format, policy.max_native_receipt_bytes, policy.max_url_bytes }, { "curl-single-hop-v1", 500, 60 })
	end)

	helpers.it("admits the ends of each range and refuses what lies outside", function()
		for _, case in ipairs({ { "status_min", 300, 300 }, { "status_max", 399, 399 }, { "max_hops", 1, 1000 },
			{ "max_url_bytes", 1, 65536 }, { "max_native_receipt_bytes", 1, 65536 } }) do
			local key, least, most = case[1], case[2], case[3]
			for _, value in ipairs({ least, most }) do
				helpers.assert_not_nil((Redirect.new(redirect_data({ [key] = value }), TRANSPORT)), key .. "=" .. value)
			end
			for _, value in ipairs({ least - 1, most + 1, least + 0.5, tostring(least), false, 0 / 0 }) do
				refused(redirect_data({ [key] = value }), TRANSPORT, key .. "=" .. tostring(value))
			end
		end
	end)

	helpers.it("refuses another format and data that is not there", function()
		refused(redirect_data({ format = "curl-single-hop-v2" }), TRANSPORT, "format")
		refused(nil, TRANSPORT, "no redirect data")
		refused(redirect_data(), nil, "no transport data")
		refused({ sensitive_headers = { "cookie" }, buffered_get = 7 }, TRANSPORT, "no law")
	end)

	helpers.it("refuses header names and schemes that are not dense lists of distinct names", function()
		for index, list in ipairs(not_lists("cookie", "cookie2")) do
			local data = redirect_data()
			data.sensitive_headers = list
			refused(data, TRANSPORT, "headers " .. index)
		end
		for index, list in ipairs(not_lists("http", "https")) do
			refused(redirect_data(), { allowed_schemes = list }, "schemes " .. index)
		end
		for _, name in ipairs({ 1, "Cookie", "xCookie", "2cookie", "cookie_a", "cookie ", "authorization" }) do
			local data = redirect_data()
			data.sensitive_headers[2] = name
			refused(data, TRANSPORT, tostring(name))
		end
		for _, scheme in ipairs({ "ftp", "http", 1 }) do
			refused(redirect_data(), { allowed_schemes = { "http", scheme } }, tostring(scheme))
		end
	end)
end)

helpers.describe("redirect policy: absolute URLs", function()
	--- @param url string
	--- @param origin string
	--- @param path string
	local function parses(url, origin, path)
		helpers.assert_eq(policy.address(url), { scheme = origin:match("^[^:]+"), origin = origin, key = origin .. path }, url)
	end

	helpers.it("names the origin with its port and the path without its fragment", function()
		parses("https://a.example", "https://a.example:443", "/")
		parses("HTTP://A_b-1.Example/X?y#z", "http://a_b-1.example:80", "/X?y")
		parses("https://a.example?q=1#", "https://a.example:443", "/?q=1")
		parses("https://a.example#f", "https://a.example:443", "/")
		parses("http://a:1/", "http://a:1", "/")
		parses("http://a:65535/", "http://a:65535", "/")
		parses("http://a:00000080/", "http://a:80", "/")
		parses("svn+ssh.x-1://a/", "svn+ssh.x-1://a", "/")
	end)

	helpers.it("refuses what is not a bounded plain absolute URL", function()
		for _, url in ipairs({ 1, "", "a.example/", "1http://a/", " http://a/", "/x?http://a/", "http://", "http:///x", "http://u@a/", "http://a:/", "http://a:x/",
			"http://a:0/", "http://a:65536/", "http://a:000/", "http://a:100000/", "http://a:80:80/", "http://a!b/", "http://:80/", "http://a/ b", "http://a/\1",
			"http://a/\0", "http://a/\31", "http://a/\127", "http://a/\\b", "http://a\n/" }) do
			helpers.assert_nil(policy.address(url), tostring(url))
		end
		helpers.assert_not_nil(policy.address("http://a/" .. string.rep("x", 51)), "exactly 60 bytes")
		helpers.assert_nil(policy.address("http://a/" .. string.rep("x", 52)), "61 bytes")
		helpers.assert_not_nil(policy.address("http://a/!~\128"), "the bytes beside the refused ones")
	end)

	helpers.it("accepts each textual form of an IPv6 host", function()
		for _, host in ipairs({ "::", "::1", "1::", "1:2:3:4:5:6:7:8", "1:2:3:4:5:6:7::", "::2:3:4:5:6:7:8", "1::8", "FFFF::abcd",
			"::ffff:1.2.3.4", "1:2:3:4:5:6:255.255.255.0", "1:2:3:4:5::1.2.3.4", "::0.0.0.000" }) do
			parses("http://[" .. host .. "]/", "http://[" .. host:lower() .. "]:80", "/")
		end
		parses("http://[::1]:8080/", "http://[::1]:8080", "/")
	end)

	helpers.it("refuses an IPv6 host with a wrong group, count, compression or suffix", function()
		for _, host in ipairs({ "", "1", "1:2:3:4:5:6:7", "1:2:3:4:5:6:7:8:9", "1:2:3:4:5:6:7:8::", "1::2:3:4:5:6:7:8", "1::2::3", "1:::2", ":::", ":1:2:3:4:5:6:7:8",
			"1:2:3:4:5:6:7:8:", ":1::2", "1::2:", "::12345", "::g", "1.2.3.4", "::1.2.3", "::1.2.3.4.5", "::1.2.3.256", "::256.2.3.4", "::1.256.3.4", "::1.2.256.4", "::1.1:1.2.3.4", "::1.2.3.0004",
			"1:2:3:4:5:6:7:1.2.3.4", "::1.2.3.4:5", "::1.2.3.", ".::1" }) do
			helpers.assert_nil(policy.address("http://[" .. host .. "]/"), host)
		end
		for _, authority in ipairs({ "[::1", "[[::1]", "[::1]x", "[::1]:", "[::1]:x", "[::1]:80x", "[::1]x:80", "[::1]:0", "::1", "x[::1]" }) do
			helpers.assert_nil(policy.address("http://" .. authority .. "/"), authority)
		end
	end)
end)

local START, NEXT = "https://a.example/start", "https://a.example/next"

--- One followable hop, with replaced fields.
--- @param changes table|nil { input = fields, result = fields, receipt = fields }; "absent" removes one.
--- @return table
local function hop(changes)
	local parts = {
		input = { current_url = START, https_floor = true, headers = { Accept = "x" }, visited = {}, hops = 0 },
		result = { ok = false, status = 302 },
		receipt = { format = "curl-single-hop-v1", http_status = 302, curl_exit = 0, num_redirects = 0, effective_url = START, redirect_url = NEXT },
	}
	for part, fields in pairs(changes or {}) do
		for key, change in pairs(fields) do
			if change == "absent" then parts[part][key] = nil else parts[part][key] = change end
		end
	end
	if parts.result.redirect_receipt == nil then parts.result.redirect_receipt = parts.receipt end
	parts.input.result = parts.input.result or parts.result
	return parts.input
end

--- @param changes table|nil
--- @param expected string The error of the refusal, "terminal" or "follow".
--- @param label string|nil
local function decides(changes, expected, label)
	local decision = policy.transition(hop(changes))
	if expected == "terminal" then return helpers.assert_eq(decision, { action = "terminal" }, label) end
	if expected == "follow" then return helpers.assert_eq(decision.action, "follow", label) end
	helpers.assert_eq(decision, { action = "refuse", error = "HTTP redirect " .. expected }, label)
end

helpers.describe("redirect policy: decisions", function()
	helpers.it("follows one admitted hop", function()
		helpers.assert_eq(policy.transition(hop()), { action = "follow", method = "GET", url = NEXT, key = "https://a.example:443/next",
			headers = { Accept = "x" }, hops = 1, https_floor = true })
	end)

	helpers.it("refuses an input that is not one", function()
		for _, input in ipairs({ 7, { https_floor = true }, { result = "x", https_floor = true }, { result = {}, https_floor = "yes" } }) do
			helpers.assert_eq(policy.transition(input), { action = "refuse", error = "HTTP redirect receipt refused" })
		end
	end)

	helpers.it("treats only statuses 300 to 399 as a redirect", function()
		for status, expected in pairs({ [299] = "terminal", [300] = "follow", [399] = "follow", [400] = "terminal" }) do
			decides({ result = { status = status }, receipt = { http_status = status } }, expected, "status " .. status)
			if expected == "terminal" then
				decides({ result = { status = status, ok = true }, receipt = { http_status = status } }, "terminal", "ok " .. status)
			end
		end
	end)

	helpers.it("ends on a native failure before it reads the receipt", function()
		decides({ result = { failure_receipt = { curl_exit = 7 }, redirect_receipt = "none" } }, "terminal")
		for _, failure in ipairs({ "none", {}, { curl_exit = 0 }, { curl_exit = "7" } }) do
			decides({ result = { failure_receipt = failure, redirect_receipt = "none" } }, "receipt refused")
		end
		decides({ result = { ok = true, failure_receipt = { curl_exit = 7 }, redirect_receipt = "none" } }, "receipt refused")
	end)

	helpers.it("refuses a receipt with one wrong field", function()
		for key, wrong in pairs({ format = "curl-single-hop-v2", http_status = 301, num_redirects = 1, redirect_url = "absent",
			effective_url = "absent" }) do
			decides({ receipt = { [key] = wrong } }, "receipt refused", key)
		end
		for _, exit_code in ipairs({ -1, 256, 0.5, "0" }) do
			decides({ receipt = { curl_exit = exit_code } }, "receipt refused", "exit " .. tostring(exit_code))
		end
	end)

	helpers.it("ends on a nonzero exit, unless the request claims success", function()
		for _, exit_code in ipairs({ 1, 255 }) do
			decides({ receipt = { curl_exit = exit_code } }, "terminal")
			decides({ result = { ok = true }, receipt = { curl_exit = exit_code } }, "receipt refused")
		end
	end)
end)

helpers.describe("redirect policy: targets", function()
	helpers.it("requires the receipt of the origin that was requested", function()
		decides({ receipt = { effective_url = "https://a.example:443/moved" } }, "follow")
		decides({ receipt = { effective_url = "https://b.example/start" } }, "URL refused")
		decides({ receipt = { effective_url = "a.example" } }, "URL refused")
		decides({ input = { current_url = "a.example" } }, "URL refused")
		decides({ input = { current_url = "ftp://a/" }, receipt = { effective_url = "ftp://a/" } }, "protocol refused")
		decides({ input = { current_url = "ftp://a/" }, receipt = { effective_url = "ftp://a/", redirect_url = "" } }, "protocol refused",
			"even without a target")
	end)

	helpers.it("ends a redirect status without a target, or a target without the status", function()
		decides({ receipt = { redirect_url = "" } }, "terminal")
		decides({ result = { ok = true, status = 200 }, receipt = { http_status = 200 } }, "terminal")
	end)

	helpers.it("tells a target of another protocol from one that is no URL", function()
		for _, target in ipairs({ "ftp://b.example/", "javascript:alert(1)", "a+b.c-1:x" }) do
			decides({ receipt = { redirect_url = target } }, "protocol refused", target)
		end
		for _, target in ipairs({ "/next", "/ftp:x", "HTTPS:next" }) do
			decides({ receipt = { redirect_url = target } }, "URL refused", target)
		end
		decides({ receipt = { redirect_url = "HTTPS://A.example/next" } }, "follow")
	end)

	helpers.it("names a downgrade only when the floor stops https from becoming http", function()
		helpers.assert_eq(policy.transition(hop({ receipt = { redirect_url = "http://a.example/next" } })),
			{ action = "refuse", error = "HTTP redirect protocol refused", reason = "https_downgrade" })
		local plain = { current_url = "http://a.example/start" }
		decides({ input = plain, receipt = { effective_url = "http://a.example/start", redirect_url = "http://a.example/next" } },
			"protocol refused")
		local decision = policy.transition(hop({ input = { https_floor = false }, receipt = { redirect_url = "http://a.example/next" } }))
		helpers.assert_eq({ decision.action, decision.https_floor }, { "follow", false })
	end)

	helpers.it("follows the last allowed hop and no more", function()
		helpers.assert_eq(policy.transition(hop({ input = { hops = 2 } })).hops, 3)
		for _, hops in ipairs({ 3, 4, -1, 0.5, "1", "absent" }) do
			decides({ input = { hops = hops } }, "limit reached", tostring(hops))
		end
	end)

	helpers.it("refuses a loop, and one it cannot rule out", function()
		decides({ input = { visited = { ["https://a.example:443/next"] = true } } }, "loop refused")
		decides({ receipt = { redirect_url = START .. "#again" } }, "loop refused")
		decides({ input = { visited = "none" } }, "loop refused")
		decides({ input = { headers = "none" } }, "receipt refused")
	end)

	helpers.it("removes sensitive headers for another origin only", function()
		local headers = { Authorization = "secret", ["X-API-Key2"] = "secret", Accept = "x", [1] = "numbered" }
		helpers.assert_eq(policy.transition(hop({ input = { headers = headers } })).headers, headers)
		for _, target in ipairs({ "https://b.example/next", "https://a.example:444/next" }) do
			helpers.assert_eq(policy.transition(hop({ input = { headers = headers }, receipt = { redirect_url = target } })).headers,
				{ Accept = "x", [1] = "numbered" })
		end
	end)
end)
