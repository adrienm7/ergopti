--- tests/unit/ai/engine/local_servers/test_ports_core_ipv6_authority.lua

--- ==============================================================================
--- MODULE: Local Server Ports of IPv6 Addresses
--- DESCRIPTION:
--- A bracketed IPv6 literal holds colons of its own. Pins that the port of a base
--- URL is read and replaced after the closing bracket, never inside the address.
---
--- ROOT CAUSE ENCODED:
--- The URL patterns took the first colon as the port separator, so "[::1]:8000"
--- had port 1 and a new port was written inside "[::1]" when it named none.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("ai.engine.local_servers.ports_core")





-- =====================================
-- =====================================
-- ======= 1/ Reading ==================
-- =====================================
-- =====================================

helpers.describe("local server ports: IPv6 authority", function()
	helpers.it("reads the port after the closing bracket (ipv6-default-port)", function()
		for url, port in pairs({
			["http://[::1]:8000/v1"] = 8000,
			["https://[2001:db8::7]:65535"] = 65535,
			["http://[::ffff:127.0.0.1]:1/v1"] = 1,
			["http://127.0.0.1:1234/v1"] = 1234,
			["http://localhost:8080"] = 8080,
		}) do
			helpers.assert_eq(Ports.default_port(url), port, url)
		end
	end)

	helpers.it("takes no digit of the address or the path for a port (ipv6-default-port)", function()
		for _, url in ipairs({ "http://[::1]/v1", "http://[::1]", "http://[::1]/v1:80", "http://localhost/v1:80",
			"http://[::1]:0/v1", "http://[::1:8000/v1" }) do
			local ok, message = pcall(Ports.default_port, url)
			helpers.assert_eq(ok, false, url)
			helpers.assert_true(tostring(message):find("names no port: " .. url, 1, true) ~= nil, tostring(message))
		end
	end)





	-- =====================================
	-- =====================================
	-- ======= 2/ Replacing ================
	-- =====================================
	-- =====================================

	helpers.it("writes the port after the closing bracket (ipv6-with-port)", function()
		for _, case in ipairs({
			{ "http://[::1]/v1", nil, "http://[::1]:9/v1" },
			{ "http://[::1]", nil, "http://[::1]:9" },
			{ "http://[::1]:8000/v1", nil, "http://[::1]:9/v1" },
			{ "https://[2001:db8::7]/v1", nil, "https://[2001:db8::7]:9/v1" },
			{ "http://[::1]/v1", "127.0.0.1", "http://127.0.0.1:9/v1" },
			{ "http://127.0.0.1/v1", "[::1]", "http://[::1]:9/v1" },
			{ "http://localhost:8080/v1:80", nil, "http://localhost:9/v1:80" },
		}) do
			helpers.assert_eq(Ports.with_port(case[1], 9, case[2]), case[3], case[1])
		end
	end)

	helpers.it("refuses an address whose bracket never closes (ipv6-with-port)", function()
		local ok, message = pcall(Ports.with_port, "http://[::1/v1", 9)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(message):find("has no host: http://[::1/v1", 1, true) ~= nil, tostring(message))
	end)
end)
