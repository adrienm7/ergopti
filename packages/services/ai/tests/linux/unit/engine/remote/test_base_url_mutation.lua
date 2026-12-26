--- tests/unit/ai/engine/remote/test_base_url_mutation.lua

--- ==============================================================================
--- MODULE: Remote Base URL Boundary Pins
--- DESCRIPTION:
--- Pins each branch of _shared/ai/engine/api/base_url.lua that the shared
--- corpus leaves open: scheme and authority grammar, host alphabet, the order in
--- which refusals apply and the exact shape of both return values.
--- ==============================================================================

local helpers = require("tests.helpers")

local BaseUrl = require("ai.engine.api.base_url")

local EMPTY = "base URL is empty"
local SPACE = "base URL contains whitespace, a control character or a backslash"
local NO_HOST = "base URL must include a scheme and host"
local SCHEME = "base URL scheme must be http or https"
local USERINFO = "base URL must not contain userinfo"
local QUERY = "base URL must not contain a query or fragment"
local BAD_HOST = "base URL host is invalid"
local BAD_PORT = "base URL port is outside 1..65535"





-- ============================================
-- ============================================
-- ======= 1/ Accepted addresses ==============
-- ============================================
-- ============================================

helpers.describe("base_url keeps a usable address", function()
	local accepted = {
		{ "http://h", "http://h" },
		{ "https://h", "https://h" },
		{ "HtTp://Host.Example/Path/V1", "http://Host.Example/Path/V1" },
		{ "http://my_host-1.example", "http://my_host-1.example" },
		{ "http://h:65535", "http://h:65535" },
		{ "http://h:1", "http://h:1" },
		{ "http://h:8080/v1", "http://h:8080/v1" },
		{ "http://[ABCD:ef01::]:9/v1", "http://[ABCD:ef01::]:9/v1" },
		{ "http://h//a///b//", "http://h//a///b" },
		{ "http://h/", "http://h" },
		{ "http://h/a@b", "http://h/a@b" },
		{ "http://h/a:b", "http://h/a:b" },
	}
	for _, row in ipairs(accepted) do
		helpers.it("accepts " .. row[1], function()
			local url, reason = BaseUrl.normalize(row[1])
			helpers.assert_eq(url, row[2])
			helpers.assert_eq(reason, "ok")
		end)
	end

	helpers.it("returns exactly the address and the reason", function()
		helpers.assert_eq(select("#", BaseUrl.normalize("http://h///")), 2)
		local url, reason = BaseUrl.normalize("http://h///")
		helpers.assert_eq(url, "http://h")
		helpers.assert_eq(reason, "ok")
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Refused addresses ===============
-- ============================================
-- ============================================

helpers.describe("base_url refuses with a privacy-safe reason", function()
	local refused = {
		{ "a number", 8080, EMPTY },
		{ "nil", nil, EMPTY },
		{ "a table", {}, EMPTY },
		{ "an empty string", "", EMPTY },
		{ "a non-space control character", "http://h/a\1b", SPACE },
		{ "a delete character", "http://h/a\127b", SPACE },
		{ "a trailing newline", "http://h\n", SPACE },
		{ "a leading space", " http://h", SPACE },
		{ "a backslash in the authority", "http://h\\x", SPACE },
		{ "a space before any other fault", "ftp://u@h ?q", SPACE },
		{ "a scheme starting with a digit", "1http://h", NO_HOST },
		{ "a single slash", "http:/h", NO_HOST },
		{ "no authority", "http://", NO_HOST },
		{ "an empty authority before a path", "http:///v1", NO_HOST },
		{ "an empty authority before a query", "http://?q", NO_HOST },
		{ "a one-letter scheme", "h://h", SCHEME },
		{ "a scheme with digits and punctuation", "h2+a.b-c://h", SCHEME },
		{ "a scheme that only starts like http", "httpx://h", SCHEME },
		{ "a scheme before userinfo", "ftp://u@h", SCHEME },
		{ "userinfo before a query", "http://u@h?q", USERINFO },
		{ "a bare at sign", "http://@h", USERINFO },
		{ "a query right after the host", "http://h?q", QUERY },
		{ "a fragment right after the host", "http://h#f", QUERY },
		{ "a query before an invalid host", "http://h$?q", QUERY },
		{ "a host with a dollar sign", "http://ho$t", BAD_HOST },
		{ "a host with a percent escape", "http://h%41", BAD_HOST },
		{ "a non-numeric port", "http://h:abc", BAD_HOST },
		{ "an empty port", "http://h:", BAD_HOST },
		{ "a port without a host", "http://:80", BAD_HOST },
		{ "two ports", "http://h:1:2", BAD_HOST },
		{ "a bracket suffix", "http://[::1]x", BAD_HOST },
		{ "a bracket prefix", "http://x[::1]", BAD_HOST },
		{ "a non-ASCII host", "http://h\195\169", BAD_HOST },
		{ "port zero", "http://h:0", BAD_PORT },
		{ "port above the range", "http://h:65536", BAD_PORT },
	}
	for _, row in ipairs(refused) do
		helpers.it("refuses " .. row[1], function()
			local url, reason = BaseUrl.normalize(row[2])
			helpers.assert_nil(url)
			helpers.assert_eq(reason, row[3])
		end)
	end
end)
