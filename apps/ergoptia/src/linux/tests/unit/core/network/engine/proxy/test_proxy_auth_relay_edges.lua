--- tests/unit/core/network/engine/proxy/test_proxy_auth_relay_edges.lua

--- ==============================================================================
--- MODULE: Proxy Sign-In Relay Policy Boundaries
--- DESCRIPTION:
--- Runs the relay policy over a small hand-written contract: each field that
--- can be damaged, the limits of a relay address and of an authority, every
--- argument the command line refuses, and probe lines one byte off contract.
--- ==============================================================================

local helpers = require("tests.helpers")
local Relay = require("core.network.engine.proxy_auth_relay_core")

local UPSTREAM = "http://proxy:3128"
local TIMINGS = { dial_ms = 10, handshake_ms = 20, idle_ms = 30 }

--- Host names of exactly 253 and 254 characters (RFC 1035: 253 is the longest).
local LONGEST_HOST = string.rep("a", 249) .. ".com"
local TOO_LONG_HOST = "a" .. LONGEST_HOST

--- @return table
local function contract()
	return { schema_version = 1, schemes = { "negotiate", "ntlm" }, exit_codes = { ok = 0, invalid_arguments = 2, refused = 3 },
		probe_statuses = { "not_needed", "required", "refused" },
		refusals = { upstream_timeout = "network.relay.timeout", relay_unavailable = "network.relay.failed" } }
end

local policy = assert(Relay.new(contract()))

helpers.describe("sign-in relay: contract", function()
	helpers.it("keeps the names the installation and the platform bindings use", function()
		helpers.assert_eq({ Relay.EXECUTABLE_NAME, Relay.UNAVAILABLE, Relay.NOT_INSTALLED },
			{ "ergopti-proxy-relay", "relay_unavailable", "not_installed" })
	end)

	helpers.it("refuses each damaged field", function()
		local cases = {
			schema = function(value) value.schema_version = 2 end,
			refusals = function(value) value.refusals = "none" end,
			exits = function(value) value.exit_codes = nil end,
			statuses = function(value) value.probe_statuses = nil end,
			schemes = function(value) value.schemes = nil end,
			["numeric reason"] = function(value) value.refusals[1] = "network.relay.failed" end,
			["capital reason"] = function(value) value.refusals.Timeout = "network.relay.failed" end,
			["reason with a digit"] = function(value) value.refusals.timeout1 = "network.relay.failed" end,
			["reason after a digit"] = function(value) value.refusals["1timeout"] = "network.relay.failed" end,
			["numeric key"] = function(value) value.refusals.upstream_timeout = 1 end,
			["key of another section"] = function(value) value.refusals.upstream_timeout = "network.failure.timeout" end,
			["key inside another"] = function(value) value.refusals.upstream_timeout = "x.network.relay.timeout" end,
			["key with a digit"] = function(value) value.refusals.upstream_timeout = "network.relay.timeout1" end,
			["no caller refusal"] = function(value) value.refusals.relay_unavailable = nil end,
			["success code"] = function(value) value.exit_codes.ok = 1 end,
			["refused code"] = function(value) value.exit_codes.refused = "3" end,
			["arguments code"] = function(value) value.exit_codes.invalid_arguments = nil end,
		}
		for label, mutate in pairs(cases) do
			local value = contract()
			mutate(value)
			local built, reason = Relay.new(value)
			helpers.assert_eq({ built == nil, reason }, { true, "proxy-auth-relay-contract-invalid" }, label)
		end
		helpers.assert_eq(select(2, Relay.new(7)), "proxy-auth-relay-contract-invalid")
	end)

	helpers.it("maps a refusal to its message and anything else to the generic one", function()
		helpers.assert_eq(policy.message_key("upstream_timeout"), "network.relay.timeout")
		helpers.assert_eq(policy.message_key("other"), "network.relay.failed")
		helpers.assert_eq({ policy.is_refusal("upstream_timeout"), policy.is_refusal("other") }, { true, false })
	end)
end)

helpers.describe("sign-in relay: addresses", function()
	helpers.it("normalizes a plain http relay", function()
		for proxy, expected in pairs({ ["http://PROXY.corp-1:00080"] = "http://proxy.corp-1:80", ["http://proxy:1/"] = "http://proxy:1",
			["http://proxy:65535"] = "http://proxy:65535", ["http://" .. LONGEST_HOST .. ":80"] = "http://" .. LONGEST_HOST .. ":80" }) do
			helpers.assert_eq(policy.upstream(proxy), expected)
		end
	end)

	helpers.it("does not apply to any other relay", function()
		for _, proxy in ipairs({ 80, "", "xhttp://proxy:80", "http://proxy:80x", "http://proxy:80/x", "http://proxy:0", "http://proxy:65536",
			"http://pro xy:80", "http://pro_xy:80", "http://proxy..corp:80", "http://" .. TOO_LONG_HOST .. ":80" }) do
			helpers.assert_nil(policy.upstream(proxy), tostring(proxy))
		end
	end)

	helpers.it("names the authority of a bare https origin only", function()
		helpers.assert_eq(policy.authority("https://Registry.example"), "registry.example:443")
		helpers.assert_eq(policy.authority("https://" .. LONGEST_HOST), LONGEST_HOST .. ":443")
		for _, origin in ipairs({ 443, "xhttps://a.example", "https://a.example/", "https://a.example?q", "https://a.example#f",
			"https://a.example:443", "https://a .example", "https://a_b.example", "https://a..example", "https://" .. TOO_LONG_HOST }) do
			helpers.assert_nil(policy.authority(origin), tostring(origin))
		end
	end)
end)

helpers.describe("sign-in relay: command lines", function()
	helpers.it("builds both vectors argument by argument", function()
		helpers.assert_eq(policy.probe_args(UPSTREAM, "a-b.example:443", TIMINGS), { "probe", "--upstream", UPSTREAM, "--authority",
			"a-b.example:443", "--dial-timeout-ms", "10", "--handshake-timeout-ms", "20" })
		helpers.assert_eq(policy.run_args(UPSTREAM, { "HTTPS_PROXY", "_p1" }, TIMINGS, "/bin/child", { "serve", "" }), { "run", "--upstream",
			UPSTREAM, "--variable", "HTTPS_PROXY", "--variable", "_p1", "--dial-timeout-ms", "10", "--handshake-timeout-ms", "20",
			"--idle-timeout-ms", "30", "--", "/bin/child", "serve", "" })
	end)

	helpers.it("probes only a canonical relay and one authority", function()
		helpers.assert_nil(policy.probe_args("http://PROXY:3128", "a:443", TIMINGS))
		for _, authority in ipairs({ 443, "a", "a:", "a:x", "a:443 ", " a:443", "a_b:443", ":443" }) do
			helpers.assert_nil(policy.probe_args(UPSTREAM, authority, TIMINGS), tostring(authority))
		end
	end)

	helpers.it("requires whole positive deadlines, the idle one for a run only", function()
		helpers.assert_not_nil(policy.probe_args(UPSTREAM, "a:443", { dial_ms = 1, handshake_ms = 1 }))
		for _, timings in ipairs({ 7, { dial_ms = 10 }, { handshake_ms = 10 }, { dial_ms = 10, handshake_ms = 0 },
			{ dial_ms = -1, handshake_ms = 10 }, { dial_ms = 1.5, handshake_ms = 10 }, { dial_ms = "10", handshake_ms = 10 } }) do
			helpers.assert_nil(policy.probe_args(UPSTREAM, "a:443", timings))
		end
		for _, missing in ipairs({ "dial_ms", "handshake_ms", "idle_ms" }) do
			local timings = { dial_ms = 1, handshake_ms = 1, idle_ms = 1 }
			helpers.assert_not_nil(policy.run_args(UPSTREAM, { "P" }, timings, "/x", {}))
			timings[missing] = nil
			helpers.assert_nil(policy.run_args(UPSTREAM, { "P" }, timings, "/x", {}), missing)
		end
	end)

	helpers.it("runs nothing without a relay, a variable, a child or plain arguments", function()
		helpers.assert_not_nil(policy.run_args(UPSTREAM, { "P" }, TIMINGS, "/x", {}))
		helpers.assert_nil(policy.run_args("http://PROXY:3128", { "P" }, TIMINGS, "/x", {}))
		for _, variables in ipairs({ "P", {}, { 1 }, { "1P" }, { "P", "A-B" }, { "P " } }) do
			helpers.assert_nil(policy.run_args(UPSTREAM, variables, TIMINGS, "/x", {}))
		end
		for _, executable in ipairs({ "", 1, false }) do
			helpers.assert_nil(policy.run_args(UPSTREAM, { "P" }, TIMINGS, executable, {}))
		end
		for _, args in ipairs({ "serve", { "serve", 1 } }) do
			helpers.assert_nil(policy.run_args(UPSTREAM, { "P" }, TIMINGS, "/x", args))
		end
	end)
end)

helpers.describe("sign-in relay: probe answers", function()
	--- @param rest string What follows the status.
	--- @return string
	local function line(status, rest) return '{"schema":1,"status":"' .. status .. '"' .. rest end

	helpers.it("reads each answer with any line ending", function()
		for _, ending in ipairs({ "", "\n", "\r\n" }) do
			helpers.assert_eq({ policy.read_probe(0, line("not_needed", "}") .. ending) }, { { status = "not_needed" } })
			helpers.assert_eq({ policy.read_probe(0, line("required", ',"scheme":"ntlm"}') .. ending) },
				{ { status = "required", scheme = "ntlm" } })
			for _, exit_code in ipairs({ 2, 3 }) do
				helpers.assert_eq({ policy.read_probe(exit_code, line("refused", ',"reason":"upstream_timeout"}') .. ending) },
					{ nil, "upstream_timeout" })
			end
		end
	end)

	helpers.it("answers relay_unavailable to everything off contract", function()
		local refused = line("refused", ',"reason":"upstream_timeout"}')
		for index, case in ipairs({ { "0", line("not_needed", "}") }, { 0, 1 }, { 0, "" }, { 0, line("not_needed", "}") .. "\n\n" },
			{ 0, "x" .. line("not_needed", "}") }, { 0, line("not_needed", "}") .. "x" }, { 0, line("unknown", "}") },
			{ 0, (line("not_needed", "}"):gsub('"schema":1', '"schema":2')) }, { 1, line("not_needed", "}") }, { 3, line("not_needed", "}") },
			{ 0, line("not_needed", ',"scheme":"ntlm"}') }, { 0, line("required", "}") }, { 0, line("required", ',"scheme":"basic"}') },
			{ 0, line("required", ',"scheme":"ntlm","x":1}') }, { 0, line("required", ',"x":1,"scheme":"ntlm"}') },
			{ 3, line("required", ',"scheme":"ntlm"}') }, { 0, refused }, { 1, refused }, { 3, line("refused", "}") },
			{ 3, line("refused", ',"reason":"other"}') }, { 3, line("refused", ',"reason":"relay_unavailable"}') },
			{ 3, line("refused", ',"x":1,"reason":"upstream_timeout"}') }, { 3, line("refused", ',"reason":"upstream_timeout","x":1}') } }) do
			helpers.assert_eq({ policy.read_probe(case[1], case[2]) }, { nil, "relay_unavailable" }, "case " .. index)
		end
	end)
end)
