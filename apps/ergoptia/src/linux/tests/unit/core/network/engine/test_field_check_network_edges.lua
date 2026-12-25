--- tests/unit/core/network/engine/test_field_check_network_edges.lua

--- ==============================================================================
--- MODULE: Network Field Check Steps
--- DESCRIPTION:
--- Runs the shared network check over scripted ports and compares the whole
--- list of recorded steps, so a missing, added, reordered or renamed step shows.
--- The PAC verdict, the route plan and the relay policy are the real modules.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local Check = require("core.network.engine.field_check_network")
local Relay = require("core.network.engine.proxy_auth_relay_core")

local PAC_URL = "http://pac.example/proxy.pac"
local GOOD_PAC = "function FindProxyForURL(url, host) { return 'DIRECT'; }"
local RELAY = "http://relay.example:3128"
local REGISTRY, BLOB = "https://registry.example", "https://blob.example"

local function relay_policy()
	local file = assert(io.open(assert(Paths.shared("core/network/data/proxy_auth_relay.json")), "rb"))
	local bytes = file:read("*a")
	assert(file:close())
	return assert(Relay.new(Json.decode(bytes)))
end

--- @param first string Route of the registry.
--- @param second string Route of the blob host.
--- @return table
local function routes(first, second)
	return { entries = { { origin = REGISTRY, route = first }, { origin = BLOB, route = second } } }
end

local CHAIN = { route_lookup = { state = "pass", value = "a" }, tls = { state = "pass", value = "b" },
	transfer = { state = "info", value = "c" }, digest = { state = "skip", value = "d" } }

--- Runs the check and returns its steps as « id state value ».
--- @param options table { settings, pac = { status, body }, chain = { code, steps }, plan, fallback, probe = { answer, reason } }
--- @return table steps, table seen What the ports were given.
local function run(options)
	local steps, seen = {}, { finished = 0 }
	local ports = {
		proxy_settings = function(callback) callback(options.settings or { kinds = "none" }) end,
		fetch_pac = function(url, callback) seen.pac_url = url; callback(options.pac[1], options.pac[2]) end,
		chain = function(callback)
			local chain = options.chain or { 0, CHAIN }
			callback(chain[1], chain[2])
		end,
		route_plan = function(callback) callback(options.plan or routes("direct", "direct")) end,
		pac_fallback = options.fallback,
		relay = relay_policy(),
		relay_probe = function(upstream, callback) seen.upstream = upstream; callback(options.probe[1], options.probe[2]) end,
	}
	Check.run(ports, { step = function(id, state, value) steps[#steps + 1] = table.concat({ id, state, value }, " ") end },
		function() seen.finished = seen.finished + 1; seen.steps_at_finish = #steps end)
	helpers.assert_eq({ seen.finished, seen.steps_at_finish }, { 1, #steps }, "finish comes once, after the last step")
	return steps, seen
end

--- @param steps table
--- @param first number
--- @param last number
--- @return table
local function slice(steps, first, last)
	local out = {}
	for index = first, last do out[#out + 1] = steps[index] end
	return out
end

helpers.describe("network check: step identities", function()
	helpers.it("declares the steps, their order and the closed tokens", function()
		helpers.assert_eq(Check.STEP_IDS, { "proxy_settings", "pac_download", "pac_script", "route_lookup", "tls", "transfer", "digest" })
		helpers.assert_eq(Check.PLAN_STEPS, { "route_plan", "proxy_relay" })
		helpers.assert_eq(Check.OLLAMA_ORIGIN_TOKENS, { "registry", "blob" })
		helpers.assert_eq(Check.CHAIN_STEPS, { "route_lookup", "tls", "transfer", "digest" })
		helpers.assert_eq(Check.CHAIN_STATES, { pass = true, fail = true, info = true, skip = true })
		helpers.assert_eq({ Check.PAC_DOWNLOAD_STAGE, Check.PAC_EVALUATION_STAGE }, { "native_pac_download", "native_pac_evaluation" })
	end)

	helpers.it("reports a machine without a proxy from the first step to the last", function()
		helpers.assert_eq(run({}), { "proxy_settings info none", "pac_download skip no_pac", "pac_script skip no_pac", "route_lookup pass a",
			"tls pass b", "transfer info c", "digest skip d", "route_plan info registry:direct+blob:direct", "proxy_relay skip direct" })
	end)

	helpers.it("needs each port of the plan and of the sign-in relay", function()
		local function none() end
		for _, case in ipairs({ { { relay_probe = none, relay = {} }, "the network check needs a route_plan port" },
			{ { route_plan = none, relay = {} }, "the network check needs the sign-in relay ports" },
			{ { route_plan = none, relay_probe = none }, "the network check needs the sign-in relay ports" } }) do
			case[1].proxy_settings = function() error("the check started without its ports") end
			local err = helpers.assert_throws(function() Check.run(case[1], {}, none) end)
			helpers.assert_eq((tostring(err):gsub("^.-%.lua:%d+: ", "")), case[2])
		end
	end)
end)

helpers.describe("network check: PAC steps", function()
	--- @param status any
	--- @param body any
	--- @param stage string|nil The stage the driver's fallback covers.
	--- @return table
	local function pac(status, body, stage)
		local steps, seen = run({ settings = { kinds = "pac", pac_url = PAC_URL }, pac = { status, body },
			fallback = stage and function(asked) return asked == stage end or nil })
		helpers.assert_eq({ seen.pac_url, steps[1], #steps }, { PAC_URL, "proxy_settings info pac", 9 })
		return slice(steps, 2, 3)
	end

	helpers.it("names an unreadable proxy setting and fetches no PAC for it", function()
		local steps, seen = run({ settings = { failure = "timeout", pac_url = PAC_URL } })
		helpers.assert_eq(slice(steps, 1, 3), { "proxy_settings fail timeout", "pac_download skip no_pac", "pac_script skip no_pac" })
		helpers.assert_nil(seen.pac_url)
	end)

	helpers.it("passes a script that can be used", function()
		helpers.assert_eq(pac(200, GOOD_PAC), { "pac_download pass http_200", "pac_script pass valid" })
		helpers.assert_eq(pac("200", GOOD_PAC), { "pac_download pass http_200", "pac_script pass valid" })
	end)

	helpers.it("fails without a fallback", function()
		helpers.assert_eq(pac(404), { "pac_download fail http_404", "pac_script fail invalid" })
		helpers.assert_eq(pac(1), { "pac_download fail http_1", "pac_script fail invalid" })
		for _, status in ipairs({ 0, false }) do
			helpers.assert_eq(pac(status), { "pac_download fail failed", "pac_script fail invalid" })
		end
		helpers.assert_eq(pac(200, "<html>"), { "pac_download pass http_200", "pac_script fail invalid" })
	end)

	helpers.it("says a download goes direct at the stage the fallback covers only", function()
		helpers.assert_eq(pac(404, nil, "native_pac_download"), { "pac_download info http_404_direct", "pac_script skip not_fetched" })
		helpers.assert_eq(pac(1, nil, "native_pac_download"), { "pac_download info http_1_direct", "pac_script skip not_fetched" })
		helpers.assert_eq(pac(0, nil, "native_pac_download"), { "pac_download info unreachable_direct", "pac_script skip not_fetched" })
		helpers.assert_eq(pac(404, nil, "native_pac_evaluation"), { "pac_download fail http_404", "pac_script fail invalid" })
		helpers.assert_eq(pac(200, "", "native_pac_evaluation"), { "pac_download pass http_200", "pac_script info invalid_direct" })
		helpers.assert_eq(pac(200, "", "native_pac_download"), { "pac_download pass http_200", "pac_script fail invalid" })
	end)

	helpers.it("takes only true from the fallback policy", function()
		local steps = run({ settings = { kinds = "pac", pac_url = PAC_URL }, pac = { 0 }, fallback = function() return "yes" end })
		helpers.assert_eq(steps[2], "pac_download fail failed")
	end)
end)

helpers.describe("network check: download chain", function()
	helpers.it("reads the first line of each known step and state", function()
		helpers.assert_eq(Check.parse_chain_lines("noise\nstep tls pass ok\nstep tls fail late\nstep other pass x\nstep digest maybe x\n"
			.. "step transfer fail http_502\nstep digest skip none\n"), { tls = { state = "pass", value = "ok" },
				transfer = { state = "fail", value = "http_502" }, digest = { state = "skip", value = "none" } })
		helpers.assert_eq(Check.parse_chain_lines(nil), {})
	end)

	helpers.it("fails the transfer and skips the rest when the helper gives no answer", function()
		local function chain(code, steps) return slice(run({ chain = { code, steps } }), 4, 7) end
		helpers.assert_eq(chain(nil, CHAIN), { "route_lookup skip helper_unavailable", "tls skip helper_unavailable",
			"transfer fail helper_unavailable", "digest skip helper_unavailable" })
		for _, code in ipairs({ 1, -1 }) do
			helpers.assert_eq(chain(code, CHAIN), { "route_lookup skip no_answer", "tls skip no_answer", "transfer fail no_answer",
				"digest skip no_answer" })
		end
		helpers.assert_eq(chain(0, nil), chain(1, nil), "a success without steps is no answer")
		helpers.assert_eq(chain(0, { tls = CHAIN.tls }), { "route_lookup skip no_answer", "tls pass b", "transfer fail no_answer",
			"digest skip no_answer" })
	end)
end)

helpers.describe("network check: route plan and sign-in relay", function()
	--- @param options table
	--- @return table steps, table seen
	local function plan(options)
		local steps, seen = run(options)
		return slice(steps, 8, #steps), seen
	end

	helpers.it("names a failed lookup, and says when it goes direct", function()
		local failed = { failure = "native_pac_download" }
		helpers.assert_eq(plan({ plan = failed }), { "route_plan fail native_pac_download", "proxy_relay skip no_plan" })
		for _, case in ipairs({ { true, "info direct_fallback:" }, { false, "fail " }, { "yes", "fail " } }) do
			local asked
			helpers.assert_eq(plan({ plan = failed, fallback = function(stage) asked = stage; return case[1] end }),
				{ "route_plan " .. case[2] .. "native_pac_download", "proxy_relay skip no_plan" })
			helpers.assert_eq(asked, "native_pac_download")
		end
	end)

	helpers.it("names the plan's own refusal", function()
		helpers.assert_eq(plan({ plan = routes(RELAY, "http://other.example:1") }),
			{ "route_plan fail route-plan-conflict", "proxy_relay skip no_plan" })
	end)

	helpers.it("requires one entry per origin of the inventory", function()
		for _, answer in ipairs({ {}, { entries = "direct" }, { entries = { { origin = REGISTRY, route = "direct" } } } }) do
			local err = helpers.assert_throws(function() run({ plan = answer }) end)
			helpers.assert_eq((tostring(err):gsub("^.-%.lua:%d+: ", "")), "route plan entries must follow the Ollama origin inventory")
		end
	end)

	helpers.it("probes a plain http relay and reads each answer", function()
		for _, case in ipairs({ { { { status = "not_needed" } }, "pass not_needed" },
			{ { { status = "required", scheme = "ntlm" } }, "pass required_ntlm" }, { { { status = "not_installed" } }, "skip relay_not_installed" },
			{ { nil, "sign_in_rejected" }, "fail sign_in_rejected" }, { { nil, "http://secret.example" }, "fail relay_unavailable" },
			{ { nil, nil }, "fail relay_unavailable" } }) do
			local steps, seen = plan({ plan = routes(RELAY, "direct"), probe = case[1] })
			helpers.assert_eq(steps, { "route_plan info registry:relay+blob:direct", "proxy_relay " .. case[2] })
			helpers.assert_eq(seen.upstream, RELAY)
		end
	end)

	helpers.it("does not probe a relay it cannot sign in to", function()
		local steps, seen = plan({ plan = routes("direct", "socks5://relay.example:1080") })
		helpers.assert_eq(steps, { "route_plan info registry:direct+blob:relay", "proxy_relay skip not_applicable" })
		helpers.assert_nil(seen.upstream)
	end)
end)
