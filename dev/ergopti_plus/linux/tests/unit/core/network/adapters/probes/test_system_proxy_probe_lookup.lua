--- tests/unit/core/network/adapters/probes/test_system_proxy_probe_lookup.lua

--- ==============================================================================
--- MODULE: Native Proxy Lookup Child, Its Request and Its Answer
--- DESCRIPTION:
--- Runs core/network/adapters/system_proxy_probe.lua in process over doubles of
--- GIO, the policy file and the PAC engine:
--- 1. which stdin packets are admitted, and the one receipt printed for each;
--- 2. the bounds read from the shared policy, applied to the native answer;
--- 3. the native values released whatever the answer;
--- 4. when a configured PAC is evaluated here, and what each failure answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local run = require("tests.support.core.network.probe_script").run

local ROOT, SHARED = helpers.driver_root(), "/shared root"
local URL = "https://destination.example/private"
local POLICY_PATH = SHARED .. "/core/network/data/proxy_policy.json"
local HELPERS_PATH = SHARED .. "/core/network/data/pac_helpers.js"
local LUV, READER = "luv", "core.fs.engine.regular_file_reader"
local NATIVE, PAC = "core.network.adapters.native_proxy_runtime", "core.network.adapters.pac_runtime"
local CHECK, PROGRAMS = "core.network.engine.pac_check", "settings.engine.preferences.owned_programs"

--- The policy fields the child reads, small enough to test their bounds.
--- @return table
local function policy()
	return { max_selections = 3, max_proxy_bytes = 24, redirects = { max_hops = 5 },
		native_pac = { max_script_bytes = 40, max_heap_bytes = 900, max_native_queries = 6 } }
end

--- A libuv double whose only child is a PAC download answering `body` and 200.
local function downloading(world)
	local uv, callbacks = {}, {}
	function uv.new_pipe() return {} end
	function uv.close() end
	function uv.spawn(_, _, on_exit) callbacks.exit = on_exit; return {}, 9 end
	function uv.read_start(_, on_read) callbacks.read = on_read; return 0 end
	function uv.write(_, _, done) callbacks.written = done end
	function uv.run()
		if not callbacks.exit then return end
		local on_exit = callbacks.exit
		callbacks.exit = nil
		callbacks.written()
		callbacks.read(nil, world.body .. "200")
		callbacks.read(nil, nil)
		on_exit(0, 0)
	end
	return uv
end

--- A regular-file reader over the case's policy and helpers.
local function shared_reader(config, world)
	local files = { [POLICY_PATH] = type(config.policy) == "string" and config.policy or Json.encode(config.policy or policy()),
		[HELPERS_PATH] = "shared helpers" }
	for path, text in pairs(config.files or {}) do files[path] = text end
	return { open_source = function(path)
		world.opened[#world.opened + 1] = path
		if not files[path] then return nil end
		return {
			read = function(_, limit)
				world.limits[path] = limit
				if config.read_fault == path then error("fixture read failure") end
				return type(files[path]) == "string" and files[path]:sub(1, limit) or files[path]
			end,
			close = function()
				world.closed = world.closed + 1
				if config.close_fault == "raise" then error("fixture close failure") end
				return config.close_fault == nil
			end,
		}
	end }
end

--- The GIO and GLib calls of one lookup.
local function native_calls(config, world, NULL)
	local answer = config.answer or { "http://relay.example:80", "direct://" }
	local list = {}
	for index, value in ipairs(answer) do list[index - 1] = value end
	list[#answer] = NULL
	return {
		ffi = {
			C = { unsetenv = function(name) world.unset[#world.unset + 1] = name; return config.unset_status or 0 end },
			new = function(ctype)
				helpers.assert_eq(ctype, "ErgoptiProxyError *[1]")
				return { [0] = config.native_error or NULL }
			end,
			string = function(value) return value end,
		},
		gio = { g_proxy_resolver_lookup = function(resolver, url, cancellable, slot)
			world.lookup = { resolver, url, cancellable == nil, slot ~= nil }
			if config.lookup_raises then error("fixture native fault") end
			return not config.no_answer and list or NULL
		end },
		glib = {
			g_error_free = function(value) helpers.assert_true(value == config.native_error); world.freed[#world.freed + 1] = "error" end,
			g_strfreev = function(value) helpers.assert_true(value == list); world.freed[#world.freed + 1] = "answer" end,
		},
	}
end

--- Runs one lookup.
--- @param config table|nil { request, stdin, policy, files, native, pac, modules, ... }
--- @return table|nil receipt, table world, table outcome
local function lookup(config)
	config = config or {}
	local NULL = { "NULL" }
	local world = { opened = {}, closed = 0, unset = {}, freed = {}, body = "function FindProxyForURL(){}", limits = {} }
	local reader, native = shared_reader(config, world), native_calls(config, world, NULL)
	local modules = {
		[READER] = reader, [LUV] = downloading(world), [PROGRAMS] = { resolve = function(name) return name end },
		[NATIVE] = {
			load = function() if config.no_native then return nil end; return native end,
			is_null = function(given, pointer) helpers.assert_true(given == native); return pointer == nil or pointer == NULL end,
			default_resolver = function()
				if config.refusal then return nil, "GDummyProxyResolver", config.refusal end
				return "resolver", config.backend or "GProxyResolverGnome"
			end,
			configured_pac_url = function() world.asked_pac = true; return config.pac_url end,
		},
		[PAC] = { evaluate = function(...)
			world.evaluated = { ... }
			if config.pac_refusal then return nil, config.pac_refusal end
			return { "http://pac-relay:1", "direct://" }
		end },
	}
	for name, value in pairs(config.modules or {}) do modules[name] = value end
	local request = config.request or {}
	request.url = request.url or URL
	local outcome = run("system_proxy_probe", { arguments = config.arguments or { SHARED }, env = config.env,
		chunkname = config.chunkname, modules = modules, stdin = config.stdin or Json.encode(request) })
	helpers.assert_nil(outcome.error)
	if outcome.output == "" then return nil, world, outcome end
	helpers.assert_eq(select(2, outcome.output:gsub("\n", "")), 1, "one receipt line")
	helpers.assert_eq(outcome.flushed, outcome.output)
	return Json.decode(outcome.output), world, outcome
end

--- The receipt of an admitted selection.
local function selected(proxies, backend)
	return { ok = true, proxies = proxies, backend = backend or "GProxyResolverGnome",
		acknowledgement = "native-selection", failure_provenance = "unavailable" }
end

helpers.describe("proxy lookup child: the launch", function()
	helpers.it("(proxy-probe-lookup) exits with a usage status when it is given no shared root", function()
		for _, arguments in ipairs({ {}, { "" } }) do
			local receipt, _, outcome = lookup({ arguments = arguments })
			helpers.assert_nil(receipt)
			helpers.assert_eq(outcome.exit, 2)
		end
	end)

	helpers.it("(proxy-probe-lookup) resolves modules from the installed driver, then the shared root", function()
		local _, _, outcome = lookup()
		helpers.assert_eq(outcome.path, ROOT .. "/?.lua;" .. SHARED .. "/?.lua;" .. SHARED .. "/?/init.lua;" .. package.path)
		helpers.assert_eq(outcome.prepends, {})
		local receipt, _, literal = lookup({ env = { ERGOPTI_LITERAL_DRIVER_ROOT = "/App?", ERGOPTI_LITERAL_SHARED_ROOT = "/s" } })
		helpers.assert_eq(literal.prepends, { { { SHARED, ".lua" }, { SHARED, "/init.lua" } }, { { ROOT, ".lua" } } })
		helpers.assert_eq(literal.path, package.path)
		helpers.assert_eq(receipt.ok, true)
	end)

	helpers.it("(proxy-probe-lookup) names no native runtime when it runs from an unknown place or cannot load it", function()
		local missing = { ok = false, error = "proxy-native-unavailable" }
		helpers.assert_eq(lookup({ chunkname = "@relative/core/network/adapters/system_proxy_probe.lua" }), missing)
		helpers.assert_eq(lookup({ modules = { [NATIVE] = false } }), missing)
		helpers.assert_eq(lookup({ no_native = true }), missing)
	end)
end)

helpers.describe("proxy lookup child: the request", function()
	helpers.it("(proxy-probe-lookup) admits one bounded packet with a usable URL", function()
		local packet = Json.encode({ url = URL })
		local receipt, world, outcome = lookup({ stdin = packet .. string.rep(" ", 65536 - #packet) })
		helpers.assert_eq(receipt, selected({ "http://relay.example:80", "direct://" }))
		helpers.assert_eq(world.lookup, { "resolver", URL, true, true })
		helpers.assert_eq(outcome.read, 65537, "one byte over the bound tells a longer packet apart")
		local invalid = { ok = false, error = "proxy-request-invalid" }
		for index, stdin in ipairs({ packet .. string.rep(" ", 65537 - #packet), "not json", "7", "{}", '{"url":7}', '{"url":""}',
			'{"url":"http://a\\r"}', '{"url":"http://a\\nb"}', '{"url":"http://a\\u0000b"}' }) do
			local refused, refused_world, refused_outcome = lookup({ stdin = stdin })
			helpers.assert_eq(refused, invalid, "packet " .. index)
			helpers.assert_eq(refused_outcome.exit, 0, "a refusal is a receipt, packet " .. index)
			helpers.assert_eq(refused_world.opened, {}, "packet " .. index)
		end
	end)

	helpers.it("(proxy-probe-lookup) admits a whole positive PAC bound only", function()
		helpers.assert_eq(lookup({ request = { pac_check_timeout_ms = 1 } }).ok, true)
		for _, value in ipairs({ 0, -1, 1.5, "9", true }) do
			local receipt, world, outcome = lookup({ request = { pac_check_timeout_ms = value } })
			helpers.assert_eq(receipt, { ok = false, error = "proxy-request-invalid" }, tostring(value))
			helpers.assert_eq(outcome.exit, 0)
			helpers.assert_eq(world.opened, {})
		end
	end)

	helpers.it("(proxy-probe-lookup) removes each excluded variable before the lookup", function()
		local names = {}
		for index = 1, 32 do names[index] = "_proxy_" .. index end
		local receipt, world = lookup({ request = { environment_exclusions = names } })
		helpers.assert_eq(receipt.ok, true)
		helpers.assert_eq(#world.unset, 32)
		table.sort(world.unset); table.sort(names)
		helpers.assert_eq(world.unset, names)
		names[33] = "http_proxy"
		for index, exclusions in ipairs({ names, "http_proxy", { "" }, { "1x" }, { "a=b" }, { 7 }, { key = "http_proxy" } }) do
			local refused, refused_world = lookup({ request = { environment_exclusions = exclusions } })
			helpers.assert_eq(refused, { ok = false, error = "proxy-request-invalid" }, "list " .. index)
			helpers.assert_nil(refused_world.lookup, "list " .. index)
		end
		local failed, failed_world = lookup({ request = { environment_exclusions = { "http_proxy" } }, unset_status = -1 })
		helpers.assert_eq(failed, { ok = false, error = "proxy-native-failed" })
		helpers.assert_nil(failed_world.lookup)
	end)
end)

helpers.describe("proxy lookup child: the policy bounds", function()
	local UNAVAILABLE = { ok = false, error = "proxy-policy-unavailable" }

	helpers.it("(proxy-probe-lookup) reads the policy once, whole and bounded, and closes it", function()
		local text = Json.encode(policy())
		local receipt, world = lookup({ policy = text .. string.rep(" ", 32768 - #text) })
		helpers.assert_eq(receipt.ok, true)
		helpers.assert_eq(world.opened, { POLICY_PATH })
		helpers.assert_eq(world.limits[POLICY_PATH], 32769)
		helpers.assert_eq(world.closed, 1)
		helpers.assert_eq(lookup({ policy = text .. string.rep(" ", 32769 - #text) }), UNAVAILABLE)
	end)

	helpers.it("(proxy-probe-lookup) refuses a policy it cannot read", function()
		for index, config in ipairs({
			{ files = { [POLICY_PATH] = false } }, { read_fault = POLICY_PATH }, { close_fault = "raise" }, { close_fault = "refuse" },
			{ files = { [POLICY_PATH] = 7 } }, { policy = "7" }, { policy = "{" }, { modules = { [READER] = false } },
			{ modules = { [READER] = true } }, { modules = { [READER] = {} } },
		}) do helpers.assert_eq(lookup(config), UNAVAILABLE, "case " .. index) end
		for _, key in ipairs({ "max_selections", "max_proxy_bytes" }) do
			for _, value in ipairs({ 0, 1.5, "3", false }) do
				local broken = policy()
				broken[key] = value or nil
				helpers.assert_eq(lookup({ policy = broken }), UNAVAILABLE, key .. " " .. tostring(value))
			end
		end
		local least = policy()
		least.max_selections = 1
		helpers.assert_eq(lookup({ policy = least, answer = { "direct://" } }).proxies, { "direct://" })
	end)

	helpers.it("(proxy-probe-lookup) admits an answer up to the policy's bounds", function()
		local failed = { ok = false, error = "proxy-lookup-failed", backend = "GProxyResolverGnome" }
		local longest = "http://" .. string.rep("a", 17)
		helpers.assert_eq(lookup({ answer = { "a", "b", "c" } }), selected({ "a", "b", "c" }))
		helpers.assert_eq(lookup({ answer = { longest } }), selected({ longest }))
		for index, answer in ipairs({ { "a", "b", "c", "d" }, { longest .. "a" }, { "a\r" }, { "a", "b\nc" }, { "a\0b" }, {} }) do
			local receipt, world = lookup({ answer = answer })
			helpers.assert_eq(receipt, failed, "answer " .. index)
			helpers.assert_eq(world.freed, { "answer" }, "answer " .. index)
		end
		local one = policy()
		one.max_proxy_bytes = 1
		helpers.assert_eq(lookup({ policy = one, answer = { "a" } }), selected({ "a" }))
	end)
end)

helpers.describe("proxy lookup child: the native answer", function()
	helpers.it("(proxy-probe-lookup) names a refused resolver, a native error and a native fault", function()
		helpers.assert_eq(lookup({ refusal = "proxy-backend-unavailable" }),
			{ ok = false, error = "proxy-backend-unavailable", backend = "GDummyProxyResolver" })
		local failed = { ok = false, error = "proxy-lookup-failed", backend = "GProxyResolverGnome", native_error_code = 39 }
		local receipt, world = lookup({ native_error = { code = 39 }, no_answer = true })
		helpers.assert_eq(receipt, failed)
		helpers.assert_eq(world.freed, { "error" })
		receipt, world = lookup({ native_error = { code = 39 } })
		helpers.assert_eq(receipt, failed, "an answer beside an error is not a selection")
		helpers.assert_eq(world.freed, { "error", "answer" })
		helpers.assert_eq(lookup({ lookup_raises = true }), { ok = false, error = "proxy-native-failed" })
	end)

	helpers.it("(proxy-probe-lookup) probes curl only on request and never after a fault", function()
		local uv = { new_pipe = function() error("fixture pipe fault") end }
		helpers.assert_eq(lookup({ request = { probe_curl = true }, modules = { [LUV] = uv } }).curl_capabilities, { proxy_used = false })
		helpers.assert_eq(lookup({ request = { probe_curl = true }, modules = { [LUV] = false } }).curl_capabilities, { proxy_used = false })
		for _, value in ipairs({ false, 1, "true" }) do
			helpers.assert_nil(lookup({ request = { probe_curl = value }, modules = { [LUV] = uv } }).curl_capabilities)
		end
		helpers.assert_eq(lookup({ request = { probe_curl = true }, lookup_raises = true }), { ok = false, error = "proxy-native-failed" })
	end)
end)

--- Runs a lookup that asked for the PAC of a GNOME configuration.
local function pac(config)
	config = config or {}
	config.request = { pac_check_timeout_ms = 1500 }
	config.pac_url = config.pac_url or "http://pac.example/p.pac"
	return lookup(config)
end

helpers.describe("proxy lookup child: a configured PAC", function()
	helpers.it("(proxy-probe-lookup) returns the evaluated list with the policy's limits", function()
		local receipt, world = pac()
		helpers.assert_eq(receipt, selected({ "http://pac-relay:1", "direct://" }))
		helpers.assert_nil(world.lookup, "GIO is not asked for a list it would shorten")
		helpers.assert_eq(world.evaluated, { "function FindProxyForURL(){}", "shared helpers", URL, { max_script_bytes = 40,
			max_heap_bytes = 900, max_native_queries = 6, max_output_bytes = 24, max_selections = 3, max_redirects = 5 } })
		helpers.assert_eq(world.limits[HELPERS_PATH], 41)
		helpers.assert_eq(world.limits[POLICY_PATH], 32769)
		helpers.assert_eq(world.closed, #world.opened)
	end)

	helpers.it("(proxy-probe-lookup) asks GIO when no PAC was requested, configured or readable", function()
		for index, config in ipairs({
			{ pac_url = "http://pac.example/p.pac" }, { request = { pac_check_timeout_ms = 9 } },
			{ request = { pac_check_timeout_ms = 9 }, pac_url = "http://pac.example/p.pac", backend = "GLibproxyResolver" },
		}) do
			local receipt, world = lookup(config)
			helpers.assert_eq(receipt, selected({ "http://relay.example:80", "direct://" }, config.backend), "case " .. index)
			helpers.assert_nil(world.evaluated, "case " .. index)
			helpers.assert_eq(world.asked_pac, index == 2 or nil, "case " .. index)
		end
	end)

	helpers.it("(proxy-probe-lookup) answers DIRECT with the stage when the PAC gave no script", function()
		local direct = selected({ "direct://" })
		direct.pac_unavailable = "native_pac_download"
		helpers.assert_eq(pac({ modules = { [LUV] = false } }), direct, "a PAC that could not be downloaded")
		local receipt, world = pac({ modules = { [CHECK] = { decode = function() return nil end } } })
		helpers.assert_eq(receipt, direct, "a body that is no text")
		helpers.assert_nil(world.evaluated)
	end)
end)

helpers.describe("proxy lookup child: a refused PAC evaluation", function()
	helpers.it("(proxy-probe-lookup) forwards the engine's refusal", function()
		helpers.assert_eq(pac({ pac_refusal = "proxy-pac-evaluation-failed" }),
			{ ok = false, error = "proxy-pac-evaluation-failed", backend = "GProxyResolverGnome" })
	end)

	helpers.it("(proxy-probe-lookup) refuses without its whole policy, helpers and engine", function()
		local unavailable = { ok = false, error = "proxy-policy-unavailable", backend = "GProxyResolverGnome" }
		local cases = {
			{ files = { [HELPERS_PATH] = false } }, { files = { [HELPERS_PATH] = string.rep("h", 41) } }, { read_fault = HELPERS_PATH },
			{ files = { [HELPERS_PATH] = 7 } }, { modules = { [CHECK] = false } }, { modules = { [PAC] = false } },
		}
		for _, section in ipairs({ "native_pac", "redirects" }) do
			local broken = policy()
			broken[section] = "none"
			cases[#cases + 1] = { policy = broken }
		end
		for _, path in ipairs({ { "native_pac", "max_script_bytes" }, { "native_pac", "max_heap_bytes" },
			{ "native_pac", "max_native_queries" }, { "redirects", "max_hops" } }) do
			for _, value in ipairs({ 0, 1.5, "9" }) do
				local broken = policy()
				broken[path[1]][path[2]] = value
				cases[#cases + 1] = { policy = broken }
			end
		end
		for index, config in ipairs(cases) do
			local receipt, world = pac(config)
			helpers.assert_eq(receipt, unavailable, "case " .. index)
			helpers.assert_nil(world.evaluated, "case " .. index)
		end
		local least = policy()
		least.redirects.max_hops, least.native_pac.max_native_queries = 1, 1
		helpers.assert_eq(pac({ policy = least, files = { [HELPERS_PATH] = string.rep("h", 40) } }).ok, true)
	end)
end)

return helpers
