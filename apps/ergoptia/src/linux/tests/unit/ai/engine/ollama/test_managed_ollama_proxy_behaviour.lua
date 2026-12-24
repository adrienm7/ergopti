--- tests/unit/ai/engine/ollama/test_managed_ollama_proxy_behaviour.lua

--- ==============================================================================
--- MODULE: Managed Ollama Proxy Operation Behaviour
--- DESCRIPTION:
--- Drives the proxy port with children the test settles by hand and scripted
--- budget and authorization readings: which child owns the operation at each
--- moment, that a finished or withdrawn operation starts and publishes nothing
--- more, the exact refusal of each step, and the one line each outcome logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("core.fs.engine.paths")
local Logger = require("core.logger.engine.shim")
local Proxy = helpers.load_module("ai.engine.ollama.managed_ollama_proxy")

local REGISTRY = Proxy.REGISTRY_URL
local BLOB, THIRD = "https://blob.example", "https://third.example"
local RELAY, SOCKS = "http://relay.example:3128", "socks5://gate.example:1080"
local DIRECT = { ok = true, proxies = { "direct://" } }

--- Reads one shared contract.
local function contract(path)
	local file = assert(io.open(assert(Paths.shared(path)), "rb"))
	local bytes = file:read("*a")
	assert(file:close())
	return require("core.text.engine.json").decode(bytes)
end
local POLICY = assert(require("core.network.engine.proxy_policy_core").new(contract("core/network/data/proxy_policy.json")))
local RELAY_POLICY = assert(require("core.network.engine.proxy_auth_relay_core").new(contract("core/network/data/proxy_auth_relay.json")))

--- The shared policy under a fixed user override.
local function override(choice)
	return setmetatable({ route = function(url, environment) return POLICY.route(url, environment, choice) end }, { __index = POLICY })
end

--- A receipt naming the given PAC entries.
local function pac(...) return { ok = true, proxies = { ... } } end

--- Valid constructor dependencies over a recording world.
--- @param w table World.
--- @return table deps
local function dependencies(w)
	--- Starts one fake child; an answer present in `scripted` is given inline.
	local function start(kind, call, callback, scripted)
		call.kind, call.callback = kind, callback
		w.calls[#w.calls + 1] = call
		if w.refuse == kind then return nil, "refused" end
		local child = { settled = false, subscribed = 0, cancelled = 0, listeners = {} }
		call.child = child
		function child.is_settled() return child.settled end
		function child.on_settled(listener)
			child.subscribed = child.subscribed + 1
			child.listeners[#child.listeners + 1] = listener
			return true
		end
		function child.cancel() child.cancelled = child.cancelled + 1; return w.cancel_answer end
		function child.settle()
			child.settled = true
			for _, listener in ipairs(child.listeners) do listener() end
		end
		if scripted then callback(unpack(scripted, 1, 2)) end
		return child
	end
	return {
		policy = w.policy or POLICY, environment = function() return w.rows end, timeout_ms = 3000, owner = "owner",
		origins = w.origins or { REGISTRY, BLOB }, probe_timeout_ms = 1000,
		relay_address = w.relay_address or require("core.network.adapters.tcp_probe").relay_address,
		lookup = function(url, options, callback)
			local receipt = w.receipts[url]
			return start("lookup", { url = url, options = options }, callback, receipt and { receipt })
		end,
		probe = function(host, port, timeout_ms, callback)
			return start("tcp", { host = host, port = port, timeout_ms = timeout_ms }, callback, w.reach)
		end,
		relay = { policy = RELAY_POLICY, timeout_ms = 4000, probe = function(upstream, authority, options, callback)
			return start("relay", { upstream = upstream, authority = authority, options = options }, callback, w.sign_in)
		end },
	}
end

--- Runs one operation and records its calls, results and log lines.
--- @param options table World overrides: receipts, reach, sign_in, rows, policy,
---   origins, refuse, remaining (value or function), authorized (function), done.
--- @param body function|nil Called as body(w) while the log is recorded.
--- @return table w
local function run(options, body)
	local w = { rows = {}, receipts = {}, calls = {}, results = {}, logs = {}, readings = 0, remaining = 5000, cancel_answer = true }
	for key, value in pairs(options) do w[key] = value end
	local saved = {}
	for _, level in ipairs({ "info", "warn", "error" }) do
		saved[level] = Logger[level]
		Logger[level] = function(component, message, ...)
			helpers.assert_eq(component, "ai.engine.ollama.managed_ollama_proxy")
			w.logs[#w.logs + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	local ok, failure = pcall(function()
		w.operation = Proxy.new(dependencies(w))({ remaining_ms = function()
			w.readings = w.readings + 1
			if type(w.remaining) == "function" then return w.remaining(w.readings, w) end
			return w.remaining
		end }, function()
			if w.authorized then return w.authorized(w) end
			return true
		end, w.done or function(result) w.results[#w.results + 1] = result end)
		if body then body(w) end
	end)
	for level, original in pairs(saved) do Logger[level] = original end
	assert(ok, failure)
	return w
end

--- Asserts the one published refusal.
local function refused(w, reason, label)
	helpers.assert_eq(w.results, { { ok = false, error = reason } }, label)
end

--- The kinds of the children started, in order.
local function kinds(w)
	local names = {}
	for _, call in ipairs(w.calls) do names[#names + 1] = call.kind end
	return table.concat(names, " ")
end

--- A counter usable as a settlement listener.
local function counter()
	local seen = { count = 0 }
	return seen, function() seen.count = seen.count + 1 end
end

helpers.describe("Managed Ollama proxy construction", function()
	--- The refusal message of a constructor call.
	local function message(change)
		local deps = dependencies({ receipts = {}, calls = {} })
		deps = change(deps) or deps
		local ok, failure = pcall(Proxy.new, deps)
		return ok and "admitted" or tostring(failure)
	end

	helpers.it("names the variables the composition admits", function()
		helpers.assert_eq(Proxy.VARIABLES, { "HTTPS_PROXY", "NO_PROXY", "no_proxy" })
	end)

	helpers.it("refuses each missing or ill-typed dependency", function()
		local wrong = { policy = 1, lookup = {}, environment = {}, owner = 1, timeout_ms = "5", origins = "https://a", probe = {},
			relay_address = {}, probe_timeout_ms = "5" }
		for name, value in pairs(wrong) do
			helpers.assert_contains(message(function(deps) deps[name] = nil end), "managed proxy dependencies unavailable")
			helpers.assert_contains(message(function(deps) deps[name] = value end), "managed proxy dependencies unavailable")
		end
		helpers.assert_contains(message(function() return "deps" end), "managed proxy dependencies unavailable")
		helpers.assert_contains(message(function(deps) deps.origins = {} end), "managed proxy dependencies unavailable")
		for name, value in pairs({ policy = 1, probe = {}, timeout_ms = "5" }) do
			helpers.assert_contains(message(function(deps) deps.relay[name] = nil end), "managed proxy relay dependencies unavailable")
			helpers.assert_contains(message(function(deps) deps.relay[name] = value end), "managed proxy relay dependencies unavailable")
		end
		helpers.assert_contains(message(function(deps) deps.relay = "relay" end), "managed proxy relay dependencies unavailable")
		helpers.assert_contains(message(function(deps) deps.origins = { BLOB, REGISTRY } end), "does not start with the registry")
	end)

	helpers.it("admits any positive deadline and refuses zero", function()
		for _, name in ipairs({ "timeout_ms", "probe_timeout_ms" }) do
			helpers.assert_eq(message(function(deps) deps[name] = 0.5 end), "admitted", name)
			helpers.assert_contains(message(function(deps) deps[name] = 0 end), "managed proxy dependencies unavailable")
		end
		helpers.assert_eq(message(function(deps) deps.relay.timeout_ms = 0.5 end), "admitted")
		helpers.assert_contains(message(function(deps) deps.relay.timeout_ms = 0 end), "managed proxy relay dependencies unavailable")
	end)
end)

helpers.describe("Managed Ollama proxy outcomes and their log", function()
	local STARTED = "info: Managed Ollama proxy lookup started for 1 origin(s)."

	--- Asserts the whole log of a one-origin run.
	local function logged(w, ...)
		local lines = { ... }
		for index, line in ipairs(lines) do lines[index] = line:gsub("^(%l+): ", "%1: Managed Ollama proxy ") end
		helpers.assert_eq(w.logs, lines)
	end

	--- Asserts the whole log of a run that reached the lookup.
	local function looked_up(w, ...)
		helpers.assert_eq(table.remove(w.logs, 1), STARTED)
		logged(w, ...)
	end

	helpers.it("a run without a lookup settles at once with an operation, and says why", function()
		local cases = {
			{ options = { rows = false }, result = { ok = false, error = "proxy_environment_unavailable" }, log = {} },
			{ options = { policy = override({ mode = "other" }) }, result = { ok = false, error = "proxy_route_invalid" },
				log = { "error: route refused: proxy-override-invalid" } },
			{ options = { policy = override({ mode = "direct" }) }, result = { ok = true, environment = { "NO_PROXY=*", "no_proxy=*" } },
				log = { "info: lookup skipped: the proxy override names a direct route." } },
			{ options = { policy = override({ mode = "relay", relay = SOCKS }) }, result = { ok = true, environment = { "HTTPS_PROXY=" .. SOCKS } },
				log = { "info: lookup skipped: the proxy override names a relay." } },
			{ options = { rows = { "HTTPS_PROXY=http://mine:1" } }, result = { ok = true, environment = {} },
				log = { "info: lookup skipped: environment route." } },
		}
		for _, case in ipairs(cases) do
			local w = run(case.options, function(w)
				helpers.assert_eq(w.operation:is_settled(), true)
				helpers.assert_eq(w.operation:cancel(), true, "nothing is left to cancel")
			end)
			helpers.assert_eq(w.results, { case.result })
			helpers.assert_eq(w.calls, {})
			logged(w, unpack(case.log))
		end
	end)

	helpers.it("an override relay returns the operation that owns its sign-in probe", function()
		run({ policy = override({ mode = "relay", relay = RELAY }) }, function(w)
			helpers.assert_eq(kinds(w), "relay")
			helpers.assert_eq(w.operation:is_settled(), false)
		end)
	end)

	helpers.it("an empty NO_PROXY does not hide the entries of no_proxy", function()
		local w = run({ rows = { "NO_PROXY=", "no_proxy=intranet.example" }, receipts = { [REGISTRY] = pac(SOCKS), [BLOB] = DIRECT } })
		helpers.assert_eq(w.results[1].environment, { "HTTPS_PROXY=" .. SOCKS,
			"NO_PROXY=intranet.example,blob.example", "no_proxy=intranet.example,blob.example" })
	end)

	helpers.it("counts the direct origins of a selected proxy, and tells an all-direct plan apart", function()
		local origins = { REGISTRY, BLOB, THIRD }
		for expected, receipts in pairs({
			["proxy selected, 0 direct origin(s)."] = { pac(SOCKS), pac(SOCKS), pac(SOCKS) },
			["proxy selected, 1 direct origin(s)."] = { pac(SOCKS), pac(SOCKS), DIRECT },
			["proxy selected, 2 direct origin(s)."] = { pac(SOCKS), DIRECT, DIRECT },
			["every origin direct."] = { DIRECT, DIRECT, DIRECT },
		}) do
			local by_url = {}
			for index, url in ipairs(origins) do by_url[url] = receipts[index] end
			local w = run({ origins = origins, receipts = by_url })
			helpers.assert_eq(w.logs, { "info: Managed Ollama proxy lookup started for 3 origin(s).",
				"info: Managed Ollama proxy lookup finished: " .. expected })
		end
	end)

	helpers.it("a refused plan, lookup, start or address publishes one refusal and one line", function()
		local cases = {
			{ "proxy_route_plan_refused", "lookup", { receipts = { [REGISTRY] = pac("socks4://gate.example:1080") } },
				"error: plan refused: route-plan-invalid" },
			{ "proxy_lookup_failed", "lookup", { receipts = { [REGISTRY] = { ok = false, error = "proxy-child-failed" } } },
				"error: lookup refused: proxy-child-failed" },
			{ "proxy_lookup_unavailable", "lookup", { refuse = "lookup" }, "error: lookup not started: refused" },
			{ "proxy_lookup_unavailable", "lookup tcp", { refuse = "tcp", receipts = { [REGISTRY] = pac(RELAY, "direct://") } },
				"error: probe not started: refused" },
			{ "proxy_route_invalid", "lookup", { relay_address = function() return nil end, receipts = { [REGISTRY] = pac(RELAY, "direct://") } },
				"error: entry 1 of origin 1 has no probe address." },
		}
		for _, case in ipairs(cases) do
			local options = case[3]
			options.origins = { REGISTRY }
			local w = run(options)
			refused(w, case[1], case[4])
			helpers.assert_eq(kinds(w), case[2], case[4])
			looked_up(w, case[4])
		end
	end)

	helpers.it("each sign-in answer publishes one result and one line", function()
		local selected = "info: lookup finished: proxy selected, 0 direct origin(s)."
		local plain = { ok = true, environment = { "HTTPS_PROXY=" .. RELAY } }
		local under_relay = { ok = true, environment = plain.environment, relay = { upstream = RELAY, scheme = "ntlm" } }
		for _, case in ipairs({
			{ { { status = "not_needed" } }, plain, "info: relay not needed: the proxy demands no Windows sign-in." },
			{ { { status = "required", scheme = "ntlm" } }, under_relay, "info: demands a ntlm sign-in: the daemon starts under the local relay." },
			{ { { status = "not_installed" } }, plain,
				"warn: sign-in relay not installed: a proxy that demands NTLM or Negotiate will refuse the pulls." },
			{ { nil, "sign_in_rejected" }, { ok = true, environment = { "NO_PROXY=*", "no_proxy=*" }, relay_refusal = "sign_in_rejected" },
				"error: sign-in relay refused (sign_in_rejected): the daemon starts without the proxy." },
		}) do
			local w = run({ origins = { REGISTRY }, receipts = { [REGISTRY] = pac(RELAY) }, sign_in = case[1] })
			helpers.assert_eq(w.results, { case[2] })
			looked_up(w, selected, case[3])
		end
		local w = run({ origins = { REGISTRY }, receipts = { [REGISTRY] = pac(RELAY) }, refuse = "relay" })
		helpers.assert_eq(w.results[1].relay_refusal, "relay_unavailable")
		looked_up(w, selected, "error: relay probe not started: refused",
			"error: sign-in relay refused (relay_unavailable): the daemon starts without the proxy.")
	end)

	helpers.it("the first unusable stage is the one reported, and an unknown stage is none", function()
		local w = run({ receipts = { [REGISTRY] = { ok = true, proxies = { "direct://" }, pac_unavailable = "native_pac_download" },
			[BLOB] = { ok = false, error = "proxy-lookup-timeout" } } })
		helpers.assert_eq(w.results, { { ok = true, environment = {}, direct_fallback = "native_pac_download" } })
		w = run({ receipts = { [REGISTRY] = { ok = false, error = "proxy-lookup-timeout" },
			[BLOB] = { ok = true, proxies = { "direct://" }, pac_unavailable = "native_pac_download" } } })
		helpers.assert_eq(w.results[1].direct_fallback, "native_proxy_budget")
		w = run({ origins = { REGISTRY }, receipts = { [REGISTRY] = { ok = true, proxies = { "direct://" }, pac_unavailable = "unlisted" } } })
		helpers.assert_eq(w.results, { { ok = true, environment = {} } })
		looked_up(w, "info: lookup finished: every origin direct.")
	end)

	helpers.it("a fallback stage travels with the relay the other origin selected", function()
		local receipts = { [REGISTRY] = pac(RELAY), [BLOB] = { ok = false, error = "proxy-lookup-timeout" } }
		for _, answer in ipairs({ { { status = "not_needed" } }, { nil, "sign_in_rejected" } }) do
			helpers.assert_eq(run({ receipts = receipts, sign_in = answer }).results[1].direct_fallback, "native_proxy_budget")
		end
	end)

	helpers.it("a reachable relay is kept without trying or warning of the next entry", function()
		local w = run({ origins = { REGISTRY }, receipts = { [REGISTRY] = pac(SOCKS, "http://next.example:1", "direct://") }, reach = { true } })
		helpers.assert_eq(kinds(w), "lookup tcp")
		helpers.assert_eq(w.results, { { ok = true, environment = { "HTTPS_PROXY=" .. SOCKS } } })
		looked_up(w, "info: lookup finished: proxy selected, 0 direct origin(s).")
	end)

	helpers.it("an unreachable relay names its entry, reason and bound", function()
		local w = run({ origins = { REGISTRY }, receipts = { [REGISTRY] = pac(SOCKS, "direct://") }, reach = { false, "connect" } })
		looked_up(w, "warn: entry 1 of origin 1 unreachable (connect within 1000 ms): next PAC entry.",
			"info: lookup finished: every origin direct.")
	end)
end)

helpers.describe("Managed Ollama proxy budget and authorization", function()
	-- One relay origin reads the budget for the lookup, the entry, then the sign-in probe.
	local RECEIPTS = { [REGISTRY] = pac(RELAY) }

	helpers.it("each step runs on one millisecond and refuses on none or an unreadable budget", function()
		helpers.assert_eq(kinds(run({ origins = { REGISTRY }, receipts = RECEIPTS, remaining = 1 })), "lookup relay")
		for step, expected in ipairs({ "", "lookup", "lookup" }) do
			for _, spent in ipairs({ 0, -1, "none" }) do
				local w = run({ origins = { REGISTRY }, receipts = RECEIPTS, remaining = function(reading)
					if reading < step then return 5000 end
					return type(spent) == "number" and spent or nil
				end })
				refused(w, "proxy_timeout", "step " .. step .. " with " .. spent)
				helpers.assert_eq(kinds(w), expected, "step " .. step .. " with " .. spent)
			end
		end
	end)

	helpers.it("a budget spent before a relay with a successor refuses without probing it", function()
		local w = run({ origins = { REGISTRY }, receipts = { [REGISTRY] = pac(RELAY, "direct://") },
			remaining = function(reading) return reading < 2 and 5000 or 0 end })
		refused(w, "proxy_timeout")
		helpers.assert_eq(kinds(w), "lookup")
	end)

	helpers.it("rounds a fractional budget up for both probes", function()
		local w = run({ origins = { REGISTRY }, receipts = { [REGISTRY] = pac(RELAY, "direct://") }, reach = { true }, remaining = 700.2 })
		helpers.assert_eq(kinds(w), "lookup tcp relay")
		helpers.assert_eq(w.calls[2].timeout_ms, 701)
		helpers.assert_eq(w.calls[3].options.timeout_ms, 701)
	end)

	helpers.it("a budget spent during a reachable probe starts no further lookup", function()
		local w = run({ receipts = { [REGISTRY] = pac(RELAY, "direct://") } }, function(w)
			w.remaining = 0
			w.calls[2].callback(true)
		end)
		refused(w, "proxy_timeout")
		helpers.assert_eq(kinds(w), "lookup tcp")
	end)

	helpers.it("a start withdrawn between the answer and its use is cancelled, with no probe", function()
		local asked = 0
		local w = run({ origins = { REGISTRY }, receipts = { [REGISTRY] = pac(RELAY, "direct://") },
			authorized = function() asked = asked + 1; return asked == 1 end })
		refused(w, "proxy_cancelled")
		helpers.assert_eq(kinds(w), "lookup")
	end)

	helpers.it("a start withdrawn before an answer logs that alone", function()
		local denied = function() return false end
		local w = run({ origins = { REGISTRY }, authorized = denied, receipts = { [REGISTRY] = { ok = false, error = "proxy-child-failed" } } })
		refused(w, "proxy_cancelled")
		helpers.assert_eq(#w.logs, 2)
		helpers.assert_contains(w.logs[2], "lookup finished: start no longer authorized")
		w = run({ policy = override({ mode = "relay", relay = RELAY }), authorized = denied, sign_in = { { status = "required", scheme = "ntlm" } } })
		refused(w, "proxy_cancelled")
		helpers.assert_eq(#w.logs, 2)
		helpers.assert_contains(w.logs[2], "relay probe finished: start no longer authorized")
	end)

	helpers.it("an operation cancelled by its own authorization check starts no probe", function()
		local w = run({}, function(w)
			local asked = 0
			w.authorized = function()
				asked = asked + 1
				if asked == 2 then w.operation:cancel() end
				return true
			end
			w.calls[1].callback(pac(RELAY, "direct://"))
		end)
		helpers.assert_eq(kinds(w), "lookup")
		helpers.assert_eq(w.results, {})
	end)

	helpers.it("an operation cancelled by the next lookup's budget reading publishes nothing", function()
		local w = run({}, function(w)
			w.remaining = function(reading)
				if reading < 3 then return 5000 end
				w.operation:cancel()
				return 0
			end
			w.calls[1].callback(DIRECT)
		end)
		helpers.assert_eq(w.readings, 3)
		helpers.assert_eq(kinds(w), "lookup")
		helpers.assert_eq(w.results, {})
	end)

	helpers.it("the late answer of any cancelled child changes and logs nothing", function()
		local cases = {
			{ {}, { ok = false, error = "proxy-child-failed" } },
			{ { receipts = { [REGISTRY] = pac(RELAY, "direct://") } }, false, "timeout" },
			{ { policy = override({ mode = "relay", relay = RELAY }) }, nil, "sign_in_rejected" },
		}
		for index, case in ipairs(cases) do
			local w = run(case[1], function(w)
				w.operation:cancel()
				local lines, readings, started = #w.logs, w.readings, #w.calls
				w.authorized = function() return false end
				w.calls[started].callback(case[2], case[3])
				helpers.assert_eq(#w.logs, lines, "case " .. index)
				helpers.assert_eq(w.readings, readings, "case " .. index)
				helpers.assert_eq(#w.calls, started, "case " .. index)
			end)
			helpers.assert_eq(w.results, {}, "case " .. index)
		end
	end)
end)

helpers.describe("Managed Ollama proxy ownership", function()
	--- Asserts the operation follows exactly the last child, and cancels it.
	local function owns_last(w, label)
		local last = w.calls[#w.calls].child
		for _, call in ipairs(w.calls) do call.child.settled = call.child ~= last end
		helpers.assert_eq(w.operation:is_settled(), false, label)
		for _, call in ipairs(w.calls) do call.child.settled = call.child == last end
		helpers.assert_eq(w.operation:is_settled(), true, label)
		last.settled = false
		w.cancel_answer = "accepted"
		helpers.assert_eq(w.operation:cancel(), "accepted", label)
		for _, call in ipairs(w.calls) do helpers.assert_eq(call.child.cancelled, call.child == last and 1 or 0, label) end
	end

	helpers.it("an inline answer hands the operation to the child it started", function()
		run({ receipts = { [REGISTRY] = DIRECT } }, function(w)
			helpers.assert_eq(kinds(w), "lookup lookup")
			owns_last(w, "the next lookup")
		end)
		run({ receipts = { [REGISTRY] = pac(RELAY, "direct://") } }, function(w)
			helpers.assert_eq(kinds(w), "lookup tcp")
			owns_last(w, "the reachability probe")
		end)
		run({ origins = { REGISTRY }, receipts = { [REGISTRY] = pac(RELAY) } }, function(w)
			helpers.assert_eq(kinds(w), "lookup relay")
			owns_last(w, "the sign-in probe")
		end)
		run({ receipts = { [REGISTRY] = pac(RELAY), [BLOB] = pac(RELAY) } }, function(w)
			helpers.assert_eq(kinds(w), "lookup lookup relay")
			owns_last(w, "the sign-in probe after two lookups")
		end)
		run({ receipts = { [REGISTRY] = pac(RELAY, "direct://") }, reach = { true } }, function(w)
			helpers.assert_eq(kinds(w), "lookup tcp lookup")
			owns_last(w, "the lookup after a probe")
		end)
	end)

	helpers.it("a later answer hands the operation over too", function()
		run({}, function(w)
			w.calls[1].callback(pac(RELAY, "direct://"))
			w.calls[2].callback(true)
			w.calls[3].callback(pac(RELAY))
			helpers.assert_eq(kinds(w), "lookup tcp lookup relay")
			owns_last(w, "the sign-in probe")
		end)
	end)

	helpers.it("a child that could not start leaves the earlier one in charge", function()
		for _, case in ipairs({
			{ "lookup", DIRECT, { REGISTRY, BLOB } }, { "tcp", pac(RELAY, "direct://"), { REGISTRY } }, { "relay", pac(RELAY), { REGISTRY } },
		}) do
			run({ origins = case[3] }, function(w)
				w.refuse = case[1]
				w.calls[1].callback(case[2])
				helpers.assert_eq(#w.results, 1, case[1])
				helpers.assert_eq(w.operation:is_settled(), false, case[1] .. ": the first lookup has not retired")
				w.calls[1].child.settled = true
				helpers.assert_eq(w.operation:is_settled(), true, case[1])
			end)
		end
	end)

	helpers.it("a listener waits for the child that replaced the one being watched, subscribed once", function()
		-- The last lookup answers inline, so the result is out while the first still owns the operation.
		run({ receipts = { [BLOB] = DIRECT } }, function(w)
			local seen, listener = counter()
			helpers.assert_eq(w.operation:on_settled(listener), true)
			w.calls[1].callback(DIRECT)
			helpers.assert_eq(#w.results, 1)
			local first, last = w.calls[1].child, w.calls[2].child
			first.settle()
			helpers.assert_eq(seen.count, 0, "the last lookup has not retired")
			first.settle()
			helpers.assert_eq(last.subscribed, 1, "a repeated settlement does not watch it twice")
			last.settle()
			helpers.assert_eq(seen.count, 1)
			w.operation:cancel()
			helpers.assert_eq(seen.count, 1, "a listener is told once")
		end)
	end)

	helpers.it("a listener added after the result follows the last child, or fires at once", function()
		run({ origins = { REGISTRY } }, function(w)
			w.calls[1].callback(DIRECT)
			local seen, listener = counter()
			helpers.assert_eq(w.operation:on_settled(listener), true)
			helpers.assert_eq(seen.count, 0)
			w.calls[1].child.settle()
			helpers.assert_eq(seen.count, 1)
			helpers.assert_eq(w.operation:on_settled(listener), true)
			helpers.assert_eq(seen.count, 2)
		end)
	end)

	helpers.it("a child already retired is not subscribed to", function()
		run({ origins = { REGISTRY } }, function(w)
			w.calls[1].child.settled = true
			w.calls[1].callback(DIRECT)
			helpers.assert_eq(w.calls[1].child.subscribed, 0)
		end)
	end)

	helpers.it("refuses a listener that cannot be called, before and after the result", function()
		run({}, function(w)
			helpers.assert_eq(w.operation:on_settled("listener"), false)
			w.operation:cancel()
			helpers.assert_eq(w.operation:on_settled(nil), false)
			helpers.assert_eq(w.calls[1].child.subscribed, 1, "only the operation itself is subscribed")
		end)
	end)

	helpers.it("logs a raising listener once, and a healthy one never", function()
		local function broken() error("listener") end
		local settlement = "error: Managed Ollama proxy settlement listener failed."
		local quiet = run({ origins = { REGISTRY } }, function(w)
			w.operation:on_settled(function() end)
			w.calls[1].callback(DIRECT)
			w.calls[1].child.settle()
			w.operation:on_settled(function() end)
		end)
		helpers.assert_eq(#quiet.logs, 2)
		local queued = run({ origins = { REGISTRY } }, function(w)
			w.operation:on_settled(broken)
			w.calls[1].callback(DIRECT)
			w.calls[1].child.settle()
		end)
		helpers.assert_eq({ #queued.logs, queued.logs[3] }, { 3, settlement })
		local late = run({ rows = { "HTTPS_PROXY=http://mine:1" } }, function(w)
			helpers.assert_eq(w.operation:on_settled(broken), true)
		end)
		helpers.assert_eq({ #late.logs, late.logs[2] }, { 2, settlement })
		local result = run({ rows = { "HTTPS_PROXY=http://mine:1" }, done = broken })
		helpers.assert_eq({ #result.logs, result.logs[2] }, { 2, "error: Managed Ollama proxy result listener failed." })
	end)
end)

return true
