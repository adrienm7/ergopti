--- tests/unit/core/network/engine/proxy/test_proxy_policy_edges.lua

--- ==============================================================================
--- MODULE: Proxy Routing Policy Boundaries
--- DESCRIPTION:
--- Runs the shared routing policy over a small hand-written inventory whose
--- values differ from the shipped ones: every field that can be damaged, the
--- edges of the loopback ranges, IPv6 text forms (RFC 4291), the exact
--- refusals, and the evidence a second proxy attempt requires.
--- ==============================================================================

local helpers = require("tests.helpers")
local Policy = require("core.network.engine.proxy_policy_core")

--- @return table
local function data()
	return {
		schema_version = 1,
		environment_precedence = { http = { "http_proxy", "ALL_PROXY" }, https = { "HTTPS_PROXY", "ALL_PROXY" } },
		system_lookup_environment_exclusions = { "http_proxy", "_P2" },
		loopback = { dns_hosts = { "localhost" }, dns_suffixes = { ".localhost" }, ipv4_cidrs = { "10.1.2.0/24", "10.4.0.0/16", "192.168.7.9/32" },
			ipv6_addresses = { "::1", "2001:db8::a:b" } },
		allowed_proxy_schemes = { "http", "socks5" },
		max_selections = 2,
		max_proxy_bytes = 20,
		pac_unavailable_fallback = { route = "direct", stages = { "native_pac_download" }, explicit_environment_relay = "no_fallback",
			pac_selected_relay_failure = "no_fallback" },
		selected_proxy_bypass = "environment",
		missing_native_capability = "environment",
		unavailable_native_errors = { "proxy-native-unavailable" },
		failover = { proxy_name_resolution_exits = { 5 }, proxy_connect_exits = { 7, 28 }, requires_zero_http_status = true,
			requires_zero_connect_status = true, requires_no_delivered_bytes = true, requires_verified_native_receipt = true,
			connect_requires_actual_proxy_used = true },
	}
end

--- @param mutate function|nil
--- @return table|nil policy, string|nil reason
local function build(mutate)
	local value = data()
	if mutate then mutate(value) end
	return Policy.new(value)
end

--- @param label string
--- @param mutate function
local function refuses(label, mutate)
	local policy, reason = build(mutate)
	helpers.assert_eq({ policy == nil, reason }, { true, "proxy-policy-invalid" }, label)
end

--- Lists of the declared length that are not dense: an unexpected key hides the
--- hole at one, so only looking at each key tells them from a real list.
local function not_lists(first, second)
	return { "text", {}, { first, nil, second }, { nil, second, extra = first }, { nil, second, [0] = first },
		{ nil, second, [5] = first }, { nil, second, [1.5] = first }, { first, first } }
end

--- @param value table
--- @param path table
--- @param replacement any
local function put(value, path, replacement)
	for index = 1, #path - 1 do value = value[path[index]] end
	value[path[#path]] = replacement
end

local policy = assert(build())

--- @param host string
--- @return string mode
local function mode_of(host, active)
	return ((active or policy).route("http://" .. host .. "/", {}) or {}).mode
end

helpers.describe("proxy policy: inventory", function()
	helpers.it("refuses a list that is not dense, distinct and nonempty text", function()
		for _, case in ipairs({ { { "allowed_proxy_schemes" }, "http", "https" }, { { "loopback", "dns_hosts" }, "a", "b" },
			{ { "loopback", "dns_suffixes" }, ".a", ".b" }, { { "loopback", "ipv4_cidrs" }, "10.0.0.0/8", "11.0.0.0/8" },
			{ { "loopback", "ipv6_addresses" }, "::1", "::2" }, { { "unavailable_native_errors" }, "proxy-a-unavailable", "proxy-b-unavailable" },
			{ { "system_lookup_environment_exclusions" }, "A", "B" }, { { "environment_precedence", "http" }, "A", "B" },
			{ { "environment_precedence", "https" }, "A", "B" }, { { "pac_unavailable_fallback", "stages" }, "native_a", "native_b" } }) do
			local path, label = case[1], table.concat(case[1], ".")
			helpers.assert_not_nil((build(function(value) put(value, path, { case[2], case[3] }) end)), label)
			for index, list in ipairs(not_lists(case[2], case[3])) do
				refuses(label .. " " .. index, function(value) put(value, path, list) end)
			end
			refuses(label .. " absent", function(value) put(value, path, nil) end)
			refuses(label .. " with a number", function(value) put(value, path, { case[2], 1 }) end)
			refuses(label .. " with an empty text", function(value) put(value, path, { case[2], "" }) end)
		end
	end)

	helpers.it("refuses exit codes that are not a dense list of distinct whole numbers", function()
		for _, key in ipairs({ "proxy_name_resolution_exits", "proxy_connect_exits" }) do
			helpers.assert_not_nil((build(function(value) value.failover[key] = { 1, 2 } end)), key)
			for index, list in ipairs(not_lists(5, 6)) do
				refuses(key .. " " .. index, function(value) value.failover[key] = list end)
			end
			for _, wrong in ipairs({ 0, 1.5, "7" }) do
				refuses(key .. " " .. tostring(wrong), function(value) value.failover[key] = { wrong } end)
			end
			refuses(key .. " absent", function(value) value.failover[key] = nil end)
		end
	end)

	helpers.it("refuses another schema, a missing section and a weaker law", function()
		local policy_of_number, reason = Policy.new(7)
		helpers.assert_eq({ policy_of_number == nil, reason }, { true, "proxy-policy-invalid" })
		for index, case in ipairs({ { { "schema_version" }, 2 }, { { "environment_precedence" }, 7 }, { { "loopback" }, 7 }, { { "failover" }, true },
			{ { "missing_native_capability" }, "direct" }, { { "selected_proxy_bypass" }, "clear" },
			{ { "pac_unavailable_fallback" }, 7 }, { { "pac_unavailable_fallback", "route" }, "proxy" },
			{ { "pac_unavailable_fallback", "explicit_environment_relay" }, "direct" },
			{ { "pac_unavailable_fallback", "pac_selected_relay_failure" }, "direct" },
			{ { "failover", "requires_zero_http_status" }, false }, { { "failover", "requires_zero_connect_status" }, "yes" },
			{ { "failover", "requires_no_delivered_bytes" }, nil }, { { "failover", "requires_verified_native_receipt" }, false },
			{ { "failover", "connect_requires_actual_proxy_used" }, false }, { { "environment_precedence", "http" }, nil },
			{ { "environment_precedence", "https" }, nil }, { { "environment_precedence", 1 }, { "A" } } }) do
			refuses("law " .. index, function(value) put(value, case[1], case[2]) end)
		end
	end)

	helpers.it("requires whole bounds of at least one", function()
		for _, key in ipairs({ "max_selections", "max_proxy_bytes" }) do
			helpers.assert_not_nil((build(function(value) value[key] = 1 end)), key)
			for _, wrong in ipairs({ 0, 1.5, "2" }) do refuses(key, function(value) value[key] = wrong end) end
		end
	end)
end)

helpers.describe("proxy policy: names and addresses", function()
	helpers.it("refuses names outside their grammar", function()
		for _, name in ipairs({ "1P", "P-1", "P ", " P" }) do
			refuses(name, function(value) value.system_lookup_environment_exclusions[2] = name end)
			refuses(name, function(value) value.environment_precedence.http[2] = name end)
		end
		for _, name in ipairs({ "proxy-unavailable", "proxy-A-unavailable", "xproxy-a-unavailable", "proxy-a-unavailable2", "proxy-a1-unavailable" }) do
			refuses(name, function(value) value.unavailable_native_errors[1] = name end)
		end
		for _, name in ipairs({ "native_", "xnative_a", "native_A", "native_a1" }) do
			refuses(name, function(value) value.pac_unavailable_fallback.stages[1] = name end)
		end
	end)

	helpers.it("refuses address ranges that are not aligned dotted networks", function()
		for _, cidr in ipairs({ "10.0.0.0", "10.0.0.0/33", "10.0.0.0/x", "10.0.0.0/8/8", "10.0.0.1/8", "10.0.0/8", "10.0.0.0.0/8", "256.0.0.0/8", "010.0.0.0/8",
			"0010.0.0.0/8", ".10.0.0.0/8", "10.0.0.0./8", "10..0.0.0/8", "a.0.0.0/8", "10.0.0.0/8 ", "/8", "x/10.0.0.0/8" }) do
			refuses(cidr, function(value) value.loopback.ipv4_cidrs[1] = cidr end)
		end
	end)

	helpers.it("refuses IPv6 text with a wrong group, count or compression", function()
		for _, address in ipairs({ "1", "localhost", "::g", "::12345", "12345::", "12345:2:3:4:5:6:7:8", "1:2:3:4:5:6:7", "1:2:3:4:5:6:7:8:9", "1:2:3:4:5:6:7:8:12345", "1::2:3:4:5:6:7:8", "1:2:3:4:5:6:7:8::",
			"1::2::3", ":::", "1:::2", ":1::2", "1::2:", ":1:2:3:4:5:6:7:8", "1:2:3:4:5:6:7:8:", "::1.2.3.4" }) do
			refuses(address, function(value) value.loopback.ipv6_addresses[1] = address end)
		end
	end)
end)

helpers.describe("proxy policy: local hosts", function()
	helpers.it("knows both ends of each IPv4 range", function()
		for host, expected in pairs({ ["10.1.2.0"] = "direct", ["10.1.2.255"] = "direct", ["10.4.5.6"] = "direct", ["10.5.0.0"] = "system", ["10.1.1.255"] = "system", ["10.1.3.0"] = "system",
			["192.168.7.9"] = "direct", ["192.168.7.8"] = "system", ["192.168.7.10"] = "system", ["11.1.2.0"] = "system",
			["10.2.2.0"] = "system", ["10.1.2.05"] = "system", ["10.1.2"] = "system" }) do
			helpers.assert_eq(mode_of(host), expected, host)
		end
		local everything = assert(build(function(value) value.loopback.ipv4_cidrs = { "0.0.0.0/0" } end))
		helpers.assert_eq({ mode_of("0.0.0.0", everything), mode_of("255.255.255.255", everything), mode_of("a.example", everything) },
			{ "direct", "direct", "system" })
	end)

	helpers.it("compares IPv6 hosts by value", function()
		for host, expected in pairs({ ["::1"] = "direct", ["0::0:1"] = "direct", ["0:0:0:0:0:0:0:0001"] = "direct", ["::2"] = "system", ["1::"] = "system",
			["2001:DB8::A:B"] = "direct", ["2001:db8:0:0:0:0:a:b"] = "direct", ["2001:db8::b:a"] = "system", ["2001:db8::a:0:b"] = "system",
			["2001:db8:0:0:0:a:b"] = "system" }) do
			helpers.assert_eq(mode_of("[" .. host .. "]"), expected, host)
		end
		local all_forms = assert(build(function(value) value.loopback.ipv6_addresses = { "1:2:3:4:5:6:7::", "::", "a::", "0:10::", "::abcd", "::1:11" } end))
		for host, expected in pairs({ ["1:2:3:4:5:6:7:0"] = "direct", ["0:0:0:0:0:0:0:0"] = "direct", ["a:0:0:0:0:0:0:0"] = "direct",
			["::10:0:0:0:0:0:0"] = "direct", ["::ABCD"] = "direct", ["::1:11"] = "direct", ["::b:7"] = "system",
			["0:0:0:0:0:0:0:a"] = "system" }) do
			helpers.assert_eq(mode_of("[" .. host .. "]", all_forms), expected, host)
		end
	end)

	helpers.it("matches a suffix only below a name", function()
		for host, expected in pairs({ ["localhost"] = "direct", ["LOCALHOST."] = "direct", ["a.localhost"] = "direct", [".localhost"] = "system",
			["a.localhost.example"] = "system", ["xlocalhost"] = "system" }) do
			helpers.assert_eq(mode_of(host), expected, host)
		end
	end)
end)

helpers.describe("proxy policy: routes", function()
	helpers.it("reads the host of an authority without its userinfo and port", function()
		for _, url in ipairs({ "HTTP://localhost", "http://localhost:80", "http://u@v@localhost:80/", "http://localhost?q", "http://localhost#f",
			"http://u:p@[::1]", "http://[::1]:80/" }) do
			helpers.assert_eq(policy.route(url, {}), { mode = "direct" }, url)
		end
	end)

	helpers.it("refuses what is no http authority", function()
		for _, url in ipairs({ 1, "localhost", "http:/localhost", "http://", "http:///x", " http://localhost", "1http://localhost", "ftp://localhost", "http://localhost\n",
			"http://localhost\r", "http://localhost/\0", "http://a:b", "http://a:80:80", "http://:80", "http://[::1", "http://[]", "http://[][::1]", "http://[::1]x:80", "http://:b", "http://[::1]x",
			"http://[::1]:x", "http://[::1]:80x", "http://u@" }) do
			helpers.assert_eq({ policy.route(url, {}) }, { nil, "proxy-route-invalid" }, tostring(url))
		end
		helpers.assert_eq({ policy.route("http://a.example/", nil) }, { nil, "proxy-route-invalid" })
	end)

	helpers.it("prefers an exported relay to the system lookup, and hands out a fresh exclusion list", function()
		local system = { mode = "system", environment_exclusions = { "http_proxy", "_P2" } }
		helpers.assert_eq(policy.route("http://a.example/", { ALL_PROXY = "x" }), { mode = "environment" })
		helpers.assert_eq(policy.route("https://a.example/", { HTTPS_PROXY = "x" }), { mode = "environment" })
		helpers.assert_eq(policy.route("https://a.example/", { http_proxy = "x" }), system)
		helpers.assert_eq(policy.route("http://a.example/", { http_proxy = "", ALL_PROXY = 1 }), system)
		policy.route("http://a.example/", {}).environment_exclusions[1] = "changed"
		helpers.assert_eq(policy.route("http://a.example/", {}), system)
	end)

	helpers.it("applies the override before the environment", function()
		local environment = { http_proxy = "http://exported:1" }
		local function route(override) return { policy.route("http://a.example/", environment, override) } end
		helpers.assert_eq(route({ mode = "automatic" }), { { mode = "environment" } })
		helpers.assert_eq(route({ mode = "direct" }), { { mode = "direct", source = "override" } })
		helpers.assert_eq(route({ mode = "relay", relay = "SOCKS5://r:1" }),
			{ { mode = "selected", proxy = "SOCKS5://r:1", bypass = "environment", source = "override" } })
		for _, wrong in ipairs({ 7, false, {}, { mode = "other" }, { mode = "relay" }, { mode = "relay", relay = 1 },
			{ mode = "relay", relay = "r:1" }, { mode = "relay", relay = "ftp://r:1" } }) do
			helpers.assert_eq(route(wrong), { nil, "proxy-override-invalid" })
		end
	end)

	helpers.it("lists each environment name once, sorted", function()
		helpers.assert_eq(policy.environment_names(), { "ALL_PROXY", "HTTPS_PROXY", "http_proxy" })
	end)

	helpers.it("falls back to direct at a listed stage only", function()
		helpers.assert_eq({ policy.falls_back_direct("native_pac_download"), policy.falls_back_direct("native_route_empty"),
			policy.falls_back_direct(nil) }, { true, false, false })
	end)
end)

helpers.describe("proxy policy: native selections", function()
	local INVALID, UNSUPPORTED = { nil, "proxy-selection-invalid" }, { nil, "proxy-selection-unsupported" }

	helpers.it("keeps the order of the choices, up to both bounds", function()
		helpers.assert_eq({ policy.selection({ ok = true, proxies = { "HTTP://" .. string.rep("a", 13), "direct://" } }) },
			{ { { mode = "selected", proxy = "HTTP://" .. string.rep("a", 13), bypass = "environment" }, { mode = "direct" } } })
		helpers.assert_eq({ policy.selection({ ok = true, proxies = { "http://" .. string.rep("a", 14) } }) }, INVALID)
		helpers.assert_eq({ policy.selection({ ok = true, proxies = { "direct://", "direct://", "direct://" } }) }, INVALID)
	end)

	helpers.it("refuses a receipt or a list that is not one", function()
		for _, receipt in ipairs({ 7, {}, { ok = "yes", proxies = { "direct://" } }, { ok = true }, { ok = true, proxies = "http://a" }, { ok = false } }) do
			helpers.assert_eq({ policy.selection(receipt) }, INVALID)
		end
		for index, list in ipairs({ {}, { nil, "http://a" }, { nil, "http://a", extra = "http://b" }, { nil, "http://a", [0] = "http://b" },
			{ nil, "http://a", [5] = "http://b" }, { nil, "http://a", [1.5] = "http://b" }, { 1 }, { "" }, { "http://a\n" }, { "http://a\r" },
			{ "http://a/\0" } }) do
			helpers.assert_eq({ policy.selection({ ok = true, proxies = list }) }, INVALID, "list " .. index)
		end
		for _, proxy in ipairs({ "a:80", "ftp://a", "https://a", "http://a:b" }) do
			helpers.assert_eq({ policy.selection({ ok = true, proxies = { proxy } }) }, UNSUPPORTED, proxy)
		end
	end)

	helpers.it("lets only the declared capability absence through, and names any other failure", function()
		helpers.assert_eq({ policy.selection({ ok = false, error = "proxy-native-unavailable" }) },
			{ { { mode = "environment", capability = "unavailable" } } })
		helpers.assert_eq({ policy.selection({ ok = false, error = "proxy-lookup-failed" }) }, { nil, "proxy-lookup-failed" })
		for _, wrong in ipairs({ 1, "", "proxy-", "proxy-a", "proxy-Lookup", "xproxy-lookup", "proxy-lookup http://a", "proxy-lookup2" }) do
			helpers.assert_eq({ policy.selection({ ok = false, error = wrong }) }, INVALID, tostring(wrong))
		end
	end)
end)

helpers.describe("proxy policy: a second proxy attempt", function()
	--- @param receipt table|nil Replaced receipt fields.
	--- @param state table|nil Replaced state fields.
	--- @return boolean
	local function retries(receipt, state)
		local base = { backend = "curl", failure_provenance = "verified", http_status = 0, proxy_connect_status = 0, stage = "proxy_connect",
			curl_exit = 7 }
		local owner = { selection_mode = "selected", delivered_bytes = 0, proxy_used = true }
		for key, change in pairs(receipt or {}) do base[key] = change end
		for key, change in pairs(state or {}) do owner[key] = change end
		return policy.can_retry(base, owner)
	end

	helpers.it("admits a proxy that could not be named or reached", function()
		helpers.assert_eq(retries(), true)
		helpers.assert_eq(retries({ curl_exit = 28 }), true)
		helpers.assert_eq(retries({ stage = "proxy_resolve", curl_exit = 5 }, { proxy_used = false }), true)
	end)

	helpers.it("refuses it when one piece of evidence is missing", function()
		for index, receipt in ipairs({ { backend = "gio" }, { failure_provenance = "unknown" }, { http_status = 502 }, { proxy_connect_status = 407 },
			{ stage = "connect" }, { curl_exit = 5 }, { stage = "proxy_resolve", curl_exit = 7 }, { stage = "connect", curl_exit = 5 } }) do
			helpers.assert_eq(retries(receipt), false, "receipt " .. index)
		end
		for index, state in ipairs({ { selection_mode = "environment" }, { delivered_bytes = 1 }, { proxy_used = false }, { proxy_used = "yes" } }) do
			helpers.assert_eq(retries(nil, state), false, "state " .. index)
		end
		helpers.assert_eq(policy.can_retry(7, { selection_mode = "selected", delivered_bytes = 0, proxy_used = true }), false)
		helpers.assert_eq(policy.can_retry({}, 7), false)
	end)
end)
