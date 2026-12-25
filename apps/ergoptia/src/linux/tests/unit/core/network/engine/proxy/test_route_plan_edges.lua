--- tests/unit/core/network/engine/proxy/test_route_plan_edges.lua

--- ==============================================================================
--- MODULE: Route Plan Boundaries
--- DESCRIPTION:
--- The limits of the shared route plan the cross-language vectors do not reach:
--- host length and characters, the relay grammar one character at a time, ports
--- at 16 bits, and the closed refusal of each malformed entry or redirect.
--- ==============================================================================

local helpers = require("tests.helpers")
local RoutePlan = require("core.network.engine.route_plan")

local RELAY = "http://relay.corp:3128"

--- Host names of exactly 253 and 254 characters (RFC 1035: 253 is the longest).
local LONGEST_HOST = string.rep("a", 249) .. ".com"
local TOO_LONG_HOST = "a" .. LONGEST_HOST

--- @param origin any
--- @param route any
--- @return table|nil plan, string|nil reason
local function plan_one(origin, route)
	return RoutePlan.plan({ { origin = origin, route = route } })
end

helpers.describe("route plan: refusals", function()
	helpers.it("keeps the closed names route_origins.json declares", function()
		helpers.assert_eq({ RoutePlan.EMPTY, RoutePlan.INVALID, RoutePlan.CONFLICT, RoutePlan.UNPLANNED_HOST },
			{ "route-plan-empty", "route-plan-invalid", "route-plan-conflict", "route-plan-unplanned-host" })
	end)

	helpers.it("names an absent list, an empty one and an entry that is not one", function()
		for _, entries in ipairs({ false, "https://a.example", {} }) do
			local plan, reason = RoutePlan.plan(entries)
			helpers.assert_eq({ plan == nil, reason }, { true, "route-plan-empty" })
		end
		for _, entry in ipairs({ true, "https://a.example" }) do
			local plan, reason = RoutePlan.plan({ entry })
			helpers.assert_eq({ plan == nil, reason }, { true, "route-plan-invalid" })
		end
	end)

	helpers.it("accepts only a bare https origin with a DNS host", function()
		for _, origin in ipairs({ "https://a.example", "https://A.example.", "https://a-1.example", "https://" .. LONGEST_HOST }) do
			helpers.assert_not_nil((plan_one(origin, "direct")), origin)
		end
		for _, origin in ipairs({ 5, "", "http://a.example", "xhttps://a.example", "https://", "https://.", "https://a.example/",
			"https://a.example?q", "https://a.example#f", "https://u@a.example", "https://a.example:443", "https://a .example",
			"https://a_b.example", "https://a..example", "https://" .. TOO_LONG_HOST }) do
			local plan, reason = plan_one(origin, "direct")
			helpers.assert_eq({ plan == nil, reason }, { true, "route-plan-invalid" }, tostring(origin))
		end
	end)

	helpers.it("refuses two routes for one host and two relays for one plan", function()
		local other = "http://other.corp:3128"
		for _, entries in ipairs({
			{ { origin = "https://a.example", route = "direct" }, { origin = "https://A.example.", route = RELAY } },
			{ { origin = "https://a.example", route = RELAY }, { origin = "https://b.example", route = other } },
		}) do
			local plan, reason = RoutePlan.plan(entries)
			helpers.assert_eq({ plan == nil, reason }, { true, "route-plan-conflict" })
		end
	end)
end)

helpers.describe("route plan: relay grammar", function()
	helpers.it("accepts every exportable relay form", function()
		for _, route in ipairs({ "direct", "http://a:1", "https://a:65535", "socks5://a:00080", "socks5h://a_b-c.d:80",
			"http://[::1]:80", "http://[FD00::a]:80", "http://:p@a:80", "http://u:p%20a._~!$&()*+,;=-@a:80" }) do
			helpers.assert_eq(RoutePlan.valid_route(route), true, route)
		end
	end)

	helpers.it("refuses everything else", function()
		for _, route in ipairs({ 80, "", "Direct", "ftp://a:80", "socks4://a:80", "HTTP://a:80", " http://a:80", "http:/a:80", "http://",
			"http://a", "http://a:", "http://a:x", "http://a:0", "http://a:65536", "http://a:000080", "http://a:80/", "http://a:80 ",
			"http://a b:80", "http://a/b:80", "http://a!b:80", "http://@a:80", "http://u'x@a:80", "http://u/x@a:80", "http://u@v@a:80",
			"http://[::1:80", "http://[::g]:80", "http://[]:80", "http://[::1]x:80", "http://x[::1]:80", "http://[x[::1]:80" }) do
			helpers.assert_eq(RoutePlan.valid_route(route), false, tostring(route))
		end
		helpers.assert_eq(RoutePlan.valid_route(nil), false)
	end)
end)

helpers.describe("route plan: redirects", function()
	local function plan()
		return assert(RoutePlan.plan({
			{ origin = "https://relayed.example", route = RELAY },
			{ origin = "https://b.example", route = "direct" },
			{ origin = "https://c.example", route = "direct" },
			{ origin = "https://B.example", route = "direct" },
		}))
	end

	helpers.it("lists each direct host once, in order, and only beside a relay", function()
		helpers.assert_eq(plan().proxy, RELAY)
		helpers.assert_eq(plan().no_proxy(), "b.example,c.example")
		local direct = assert(plan_one("https://b.example", "direct"))
		helpers.assert_eq({ direct.proxy, direct.no_proxy() }, { "direct", "" })
	end)

	helpers.it("routes a target by its host alone", function()
		for url, expected in pairs({
			["https://relayed.example"] = "proxy", ["https://RELAYED.example.:443/x"] = "proxy",
			["https://b.example?next=https://relayed.example"] = "direct", ["https://b.example#relayed.example"] = "direct",
			["https://relayed.example@b.example/"] = "direct", ["https://u@v@relayed.example:8443/"] = "proxy",
		}) do
			local route, reason = plan().redirect(url)
			helpers.assert_eq({ route, reason }, { expected }, url)
		end
	end)

	helpers.it("refuses a malformed target and a host it never looked up", function()
		for _, url in ipairs({ 7, "http://b.example/", "xhttps://b.example/", "https://", "https:///x", "https://b.example:x/", "https://b.example:80:90/", "https://b..example/",
			"https://b.example/a b", "https://b.example/\n", "https://b.example\\@relayed.example/" }) do
			local route, reason = plan().redirect(url)
			helpers.assert_eq({ route == nil, reason }, { true, "route-plan-invalid" }, tostring(url))
		end
		local route, reason = plan().redirect("https://unknown.example/")
		helpers.assert_eq({ route == nil, reason }, { true, "route-plan-unplanned-host" })
	end)
end)
