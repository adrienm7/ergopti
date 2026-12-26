--- tests/unit/ai/engine/local_servers/test_auth_mutation.lua

--- ==============================================================================
--- MODULE: Local API Authentication Boundaries
--- DESCRIPTION:
--- Pins every admission rule of ai.engine.local_servers.auth: the catalogue
--- projection, request fields, the loopback endpoint grammar, credential reuse,
--- configured views and the models receipt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Auth = require("ai.engine.local_servers.auth")

--- Builds one admissible catalogue row.
--- @param url string
--- @param overrides table|nil
--- @return table
local function row(url, overrides)
	local desc = { label = "L", base_url = url, auth = "optional" }
	for key, value in pairs(overrides or {}) do desc[key] = value end
	return desc
end

--- Tells whether an unkeyed generic entry may use a URL (the loopback grammar).
--- @param url any
--- @return boolean
local function keyless(url)
	return Auth.entry_token_allowed("openai_compat", "", url, {})
end





-- =====================================
-- =====================================
-- ======= 1/ Catalogue ================
-- =====================================
-- =====================================

helpers.describe("local auth catalogue admission", function()
	helpers.it("returns empty tables for a malformed root or occupied set", function()
		local cases = {
			{ nil, {} }, { "x", {} },
			{ { servers = {} }, {} },
			{ { server_order = { "a" } }, {} },
			{ { server_order = "a", servers = { a = row("http://h/v1") } }, {} },
			{ { server_order = { "a" }, servers = "x" }, {} },
			{ { server_order = { "a" }, servers = { a = row("http://h/v1") } }, nil },
		}
		for index, case in ipairs(cases) do
			local order, servers = Auth.catalogue(case[1], case[2])
			helpers.assert_eq(order, {}, "order " .. index)
			helpers.assert_eq(servers, {}, "servers " .. index)
		end
	end)

	helpers.it("publishes exactly the admitted row fields in server_order", function()
		local order, servers = Auth.catalogue({ server_order = { "b_2", "a" }, servers = {
			a = row("https://h:2/v1", { label = "A", extra = true }),
			b_2 = row("http://h:1/v1", { label = "B" }),
		} }, {})
		helpers.assert_eq(order, { "b_2", "a" })
		helpers.assert_eq(servers, {
			b_2 = { id = "b_2", label = "B", base_url = "http://h:1/v1", auth = "optional", address_default = "b_2" },
			a = { id = "a", label = "A", base_url = "https://h:2/v1", auth = "optional", address_default = "a" },
		})
	end)

	helpers.it("gives a shared address to its first admitted row", function()
		local _, servers = Auth.catalogue({ server_order = { "first", "second", "third" }, servers = {
			first = row("http://h:8000/v1"), second = row("http://h:8000/v1"), third = row("http://h:9/v1"),
		} }, {})
		helpers.assert_eq(servers.first.address_default, "first")
		helpers.assert_eq(servers.second.address_default, "first")
		helpers.assert_eq(servers.third.address_default, "third")
	end)

	helpers.it("refuses each invalid row and keeps the valid neighbour", function()
		local bad = {
			Upper = row("http://h/v1"), ["1x"] = row("http://h/v1"), ["a-b"] = row("http://h/v1"),
			["ab "] = row("http://h/v1"), taken = row("http://h/v1"),
			noauth = row("http://h/v1", { auth = "required" }),
			nolabel = row("http://h/v1", { label = 7 }),
			emptylabel = row("http://h/v1", { label = "" }),
			nourl = row("http://h/v1", { base_url = 7 }),
			ftp = row("ftp://h/v1"), bare = row("http://"), spaced = row("http://h /v1"),
			prefixed = row("x http://h/v1"),
			scalar = "not a table",
		}
		bad.good = row("http://h/v1")
		bad[5] = row("http://h/v1")
		local ids = { "Upper", "1x", "a-b", "ab ", "taken", "noauth", "nolabel", "emptylabel", "nourl", "ftp",
			"bare", "spaced", "prefixed", "scalar", "missing", 5, "good", "good" }
		local order, servers = Auth.catalogue({ server_order = ids, servers = bad }, { taken = true })
		helpers.assert_eq(order, { "good" })
		local published = {}
		for id in pairs(servers) do published[#published + 1] = id end
		helpers.assert_eq(published, { "good" })
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Request fields ===========
-- =====================================
-- =====================================

helpers.describe("local auth request fields", function()
	helpers.it("answers no field without a request_fields object", function()
		helpers.assert_eq(Auth.request_fields(nil), {})
		helpers.assert_eq(Auth.request_fields("x"), {})
		helpers.assert_eq(Auth.request_fields({}), {})
		helpers.assert_eq(Auth.request_fields({ request_fields = "x" }), {})
		local tagged = Json.array({})
		tagged.stream = true
		helpers.assert_eq(Auth.request_fields({ request_fields = tagged }), {})
	end)

	helpers.it("copies scalar and nested object values only", function()
		local nested = { _inner = { flag = false }, n2 = 3 }
		local fields = Auth.request_fields({ request_fields = {
			t = true, f = false, s = "v", zero = 0, a_1 = 1.5, nested = nested,
			_doc = "doc", ["1x"] = 1, ["a-b"] = 1, [3] = 1,
			nan = 0 / 0, fn = function() end, empty = {}, list = { 1, 2 },
			arr = Json.array({ 1 }),
			badkey = { ok = 1, ["no-no"] = 2 }, digitkey = { ["1a"] = 1 },
			badvalue = { ok = 1, x = {} }, numkey = { [1] = "a" },
		} })
		helpers.assert_eq(fields, { t = true, f = false, s = "v", zero = 0, a_1 = 1.5,
			nested = { _inner = { flag = false }, n2 = 3 } })
		helpers.assert_true(fields.nested ~= nested, "the nested object is detached")
		helpers.assert_true(fields.nested._inner ~= nested._inner, "deep values are detached")
	end)

	helpers.it("merges missing fields and never overrides the body", function()
		local body = { model = "m", stream = false }
		local returned = Auth.apply_request_fields(body, { model = "other", stream = true, extra = 4 })
		helpers.assert_true(returned == body, "the body is modified in place")
		helpers.assert_eq(body, { model = "m", stream = false, extra = 4 })
	end)

	helpers.it("returns the body untouched for a non-table body or fields", function()
		helpers.assert_eq(Auth.apply_request_fields("raw", { a = 1 }), "raw")
		helpers.assert_eq(Auth.apply_request_fields(nil, { a = 1 }), nil)
		local body = { model = "m" }
		helpers.assert_true(Auth.apply_request_fields(body, nil) == body)
		helpers.assert_true(Auth.apply_request_fields(body, "abc") == body)
		helpers.assert_eq(body, { model = "m" })
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Credentials ==============
-- =====================================
-- =====================================

helpers.describe("local auth token admission", function()
	local servers = { opt = { auth = "optional" }, req = { auth = "required" }, odd = "optional" }

	helpers.it("requires a provider string and a token string", function()
		helpers.assert_eq(Auth.token_allowed(nil, "k", servers), false)
		helpers.assert_eq(Auth.token_allowed(1, "k", servers), false)
		helpers.assert_eq(Auth.token_allowed("", "k", servers), false)
		helpers.assert_eq(Auth.token_allowed("opt", nil, servers), false)
		helpers.assert_eq(Auth.token_allowed("opt", 1, servers), false)
	end)

	helpers.it("allows a non-empty token anywhere and an empty one only when optional", function()
		helpers.assert_eq(Auth.token_allowed("cloud", "k", nil), true)
		helpers.assert_eq(Auth.token_allowed("opt", "", servers), true)
		helpers.assert_eq(Auth.token_allowed("req", "", servers), false)
		helpers.assert_eq(Auth.token_allowed("odd", "", servers), false)
		helpers.assert_eq(Auth.token_allowed("cloud", "", servers), false)
		helpers.assert_eq(Auth.token_allowed("opt", "", nil), false)
	end)

	helpers.it("lets a keyless generic entry use canonical loopback only", function()
		local accepted = {
			"http://localhost/v1", "http://localhost", "HTTP://LocalHost:1/v1", "https://127.0.0.1:65535/v1",
			"http://[::1]/v1", "http://[::1]:8000/v1", "http://127.0.0.1:80", "https://localhost/v1",
		}
		for _, url in ipairs(accepted) do helpers.assert_eq(keyless(url), true, url) end
		local refused = {
			"ftp://localhost/v1", "localhost:8000/v1", "http://192.168.1.5/v1", "http://[::2]:8000/v1",
			"http://localhost:0/v1", "http://localhost:65536/v1", "http://localhost:/v1", "http://localhost:ab/v1",
			"http://user@localhost/v1", "http://localhost/v1?x=1", "http://localhost/v1#f", "http://localhost/v 1",
			"http://localhost/v1\n", "http://localhost/v1\\x", "http://localhost.evil.com/v1", "http://[::1]x/v1",
			"http://::1/v1", "://localhost/v1", "",
		}
		for _, url in ipairs(refused) do helpers.assert_eq(keyless(url), false, url) end
		helpers.assert_eq(keyless(nil), false)
		helpers.assert_eq(keyless(8000), false)
	end)

	helpers.it("limits the keyless loopback grant to the two generic providers", function()
		local url = "http://localhost:1/v1"
		helpers.assert_eq(Auth.entry_token_allowed("openai", "", url, {}), true)
		helpers.assert_eq(Auth.entry_token_allowed("openai_compat", "", url, {}), true)
		helpers.assert_eq(Auth.entry_token_allowed("anthropic", "", url, {}), false)
		helpers.assert_eq(Auth.entry_token_allowed("openai", nil, url, {}), false)
		helpers.assert_eq(Auth.entry_token_allowed("openai", "k", "https://remote/v1", {}), true)
		helpers.assert_eq(Auth.entry_token_allowed("opt", "", "https://remote/v1", servers), true)
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Endpoint affinity ========
-- =====================================
-- =====================================

helpers.describe("local auth endpoint affinity", function()
	local servers = {
		web = { base_url = "http://127.0.0.1:80/v1" },
		tls = { base_url = "https://localhost:443/v1" },
		shared = { base_url = "http://127.0.0.1:8000/v1", address_default = "first" },
		first = { base_url = "http://127.0.0.1:8000/v1", address_default = "first" },
		far = { base_url = "https://remote.example/v1" },
	}

	helpers.it("compares scheme, effective port and trimmed path", function()
		helpers.assert_eq(Auth.entry_matches("openai", "http://localhost/v1//", "web", servers), true)
		helpers.assert_eq(Auth.entry_matches("openai_compat", "http://[::1]/v1", "web", servers), true)
		helpers.assert_eq(Auth.entry_matches("openai", "https://127.0.0.1/v1", "tls", servers), true)
		helpers.assert_eq(Auth.entry_matches("openai", "http://localhost/v2", "web", servers), false)
		helpers.assert_eq(Auth.entry_matches("openai", "http://localhost/V1", "web", servers), false)
		helpers.assert_eq(Auth.entry_matches("openai", "http://localhost:81/v1", "web", servers), false)
		helpers.assert_eq(Auth.entry_matches("openai", "https://localhost:80/v1", "web", servers), false)
		helpers.assert_eq(Auth.entry_matches("openai", "http://localhost:443/v1", "tls", servers), false)
	end)

	helpers.it("matches a catalogue provider by identity whatever its URL", function()
		helpers.assert_eq(Auth.entry_matches("web", "https://anywhere/v9", "web", servers), true)
		helpers.assert_eq(Auth.entry_matches("shared", "http://x/v1", "shared", servers), true)
		helpers.assert_eq(Auth.entry_matches("tls", "http://127.0.0.1:80/v1", "web", servers), false)
	end)

	helpers.it("refuses incomplete inputs", function()
		helpers.assert_eq(Auth.entry_matches("web", "http://localhost/v1", "web", nil), false)
		helpers.assert_eq(Auth.entry_matches("gone", "http://localhost/v1", "gone", servers), false)
		helpers.assert_eq(Auth.entry_matches(nil, "http://localhost/v1", "web", servers), false)
		helpers.assert_eq(Auth.entry_matches("web", nil, "web", servers), false)
	end)

	helpers.it("gives a generic entry at a shared address to the default row only", function()
		local url = "http://localhost:8000/v1"
		helpers.assert_eq(Auth.entry_matches("openai", url, "first", servers), true)
		helpers.assert_eq(Auth.entry_matches("openai", url, "shared", servers), false)
	end)

	helpers.it("never matches two URLs that are both outside loopback", function()
		helpers.assert_eq(Auth.entry_matches("openai", "https://remote.example/v1", "far", servers), false)
		helpers.assert_eq(Auth.entry_matches("openai", "http://localhost/v1", "far", servers), false)
		helpers.assert_eq(Auth.entry_matches("openai", "https://remote.example/v1", "web", servers), false)
	end)
end)
