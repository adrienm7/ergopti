--- tests/unit/core/network/adapters/client_ports/test_check_ports.lua

--- ==============================================================================
--- MODULE: Network Field Check Ports, One by One
--- DESCRIPTION:
--- test_check.lua runs the whole check; these cases call each port of
--- core/network/adapters/check_ports.lua directly:
--- 1. which settings source names which kind, and whose PAC address wins;
--- 2. the exact bounds and owner of every request and lookup;
--- 3. the closed token each answer or refusal becomes;
--- 4. the real collaborators: the commands run, and the modules bound.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logger = require("core.logger.engine.shim")
local SystemCommands = require("core.process.engine.system_commands")
local Timings = require("core.timing.engine.timings")
local Ports = helpers.fresh_module("core.network.adapters.check_ports")

local FEED = "https://feed.example/releases.atom"
local BODY_BOUND = Timings.count("limits", "network_check_body_bytes")

--- A relay binding whose probe answers `config.relay_answer`.
local function relay_binding(config, calls)
	return {
		load = function()
			if config.no_relay_policy then return nil end
			return { authority = function(origin) calls.origin = origin; return config.authority == nil and "registry.example:443" or config.authority or nil end }
		end,
		timings = function() return { probe_ms = 321 } end,
		probe = function(upstream, authority, options, callback)
			calls.probe = { upstream, authority, options }
			if config.probe_refusal then return nil, config.probe_refusal end
			callback({ status = "not_needed" }, nil)
			return {}
		end,
	}
end

--- Builds the ports over scripted collaborators.
--- @param config table|nil Collaborator overrides, plus the relay_binding() fields.
--- @return table ports, table calls
local function ports(config)
	config = config or {}
	local calls = { lookups = {}, requests = {} }
	local deps = {
		feed_url = function() return FEED end,
		ollama_origins = function() return { "https://one.example", "https://two.example" } end,
		relay = function() return relay_binding(config, calls) end,
		selection = function(receipt) return receipt.choices, receipt.refusal end,
		lookup = function(url, options, callback)
			calls.lookups[#calls.lookups + 1] = { url = url, owner = options.owner, timeout_ms = options.timeout_ms }
			callback(config.receipt)
			return {}
		end,
		http_get = function(url, headers, options, callback)
			calls.requests[#calls.requests + 1] = { url = url, headers = headers, options = options }
			callback(config.answer)
			return true
		end,
	}
	for key, value in pairs(config.deps or {}) do deps[key] = value end
	return Ports.new(deps), calls
end

--- Counts the warnings logged while `body` runs.
local function warned(body)
	local original, count = Logger.warn, 0
	Logger.warn = function(tag)
		helpers.assert_eq(tag, "core.network.adapters.check_ports", "a report names its module")
		count = count + 1
	end
	local ok, err = pcall(body)
	Logger.warn = original
	if not ok then error(err, 0) end
	return count
end

helpers.describe("network check ports: the desktop settings", function()
	--- Reads the settings of one desktop.
	--- @param answers table command fragment -> output
	--- @param commands string[] Programs the desktop has.
	--- @param environment any
	--- @return table settings, string[] asked
	local function read(answers, commands, environment)
		local asked = {}
		local settings = Ports.read_settings({
			environment = function() return environment end,
			has_command = function(name)
				for _, present in ipairs(commands or {}) do if present == name then return true end end
				return false
			end,
			exec = function(command)
				asked[#asked + 1] = command
				for fragment, output in pairs(answers) do if command:find(fragment, 1, true) then return output end end
			end,
		})
		return settings, asked
	end

	helpers.it("(check-ports) names each kind and keeps the first PAC address", function()
		local GNOME_AUTO = { ["proxy mode"] = "auto", ["autoconfig-url"] = "http://gnome/p" }
		local both = { ["proxy mode"] = "auto", ["autoconfig-url"] = "http://gnome/p", ProxyType = "2", ["Proxy Config Script"] = "http://kde/p" }
		local cases = {
			{ {}, {}, nil, "none" }, { {}, {}, "text", "none" }, { {}, {}, { http_proxy = "", https_proxy = 7 }, "none" },
			{ {}, {}, { http_proxy = "http://a", https_proxy = "http://b" }, "env" },
			{ GNOME_AUTO, { "gsettings" }, nil, "gnome_pac", "http://gnome/p" }, { GNOME_AUTO, {}, nil, "none" },
			{ { ["proxy mode"] = "auto", ["autoconfig-url"] = "" }, { "gsettings" }, nil, "gnome_pac" },
			{ { ["proxy mode"] = "auto" }, { "gsettings" }, nil, "gnome_pac" },
			{ { ["proxy mode"] = "manual", ["autoconfig-url"] = "http://unused" }, { "gsettings" }, nil, "gnome_manual" },
			{ { ["proxy mode"] = "none" }, { "gsettings" }, nil, "none" },
			{ both, { "gsettings", "kreadconfig6" }, { all_proxy = "http://a" }, "env+gnome_pac+kde_pac", "http://gnome/p" },
			{ both, { "kreadconfig5" }, nil, "kde_pac", "http://kde/p" }, { { ProxyType = "2", ["Proxy Config Script"] = "" }, { "kreadconfig6" }, nil, "kde_pac" },
			{ { ProxyType = "2" }, { "kreadconfig6" }, nil, "kde_pac" }, { { ProxyType = "1" }, { "kreadconfig6" }, nil, "kde_manual" },
			{ { ProxyType = "3" }, { "kreadconfig6" }, nil, "kde_discovery" }, { { ProxyType = "4" }, { "kreadconfig6" }, nil, "none" },
			{ { ProxyType = "0" }, { "kreadconfig6" }, nil, "none" }, { {}, { "kreadconfig6" }, nil, "none" },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(read(case[1], case[2], case[3]), { kinds = case[4], pac_url = case[5] }, "case " .. index)
		end
	end)

	helpers.it("(check-ports) asks the newest KDE reader alone", function()
		local settings, asked = read({ ["kreadconfig6 "] = "1", ["kreadconfig5 "] = "3" }, { "kreadconfig6", "kreadconfig5" })
		helpers.assert_eq(settings.kinds, "kde_manual")
		helpers.assert_eq(#asked, 1)
	end)

	helpers.it("(check-ports) hands the settings over, or one failure when they cannot be read", function()
		local got
		ports({ deps = { environment = function() return { http_proxy = "http://a" } end, has_command = function() return false end } })
			.proxy_settings(function(settings) got = settings end)
		helpers.assert_eq(got, { kinds = "env" })
		local answers = {}
		helpers.assert_eq(warned(function()
			ports({ deps = { environment = function() return {} end, has_command = function() error("PRIVATE") end } })
				.proxy_settings(function(settings) answers[#answers + 1] = settings end)
		end), 1)
		helpers.assert_eq(answers, { { failure = "unreadable" } })
	end)
end)

--- Runs the chain and returns its status, steps and calls.
local function chain(config)
	local built, calls = ports(config)
	local count, status, steps = 0, nil, nil
	built.chain(function(...) count, status, steps = count + 1, ... end)
	helpers.assert_eq(count, 1)
	return steps, status, calls
end

local DIRECT = { ok = true, proxies = { "direct://" } }

helpers.describe("network check ports: the PAC and the feed", function()
	helpers.it("(check-ports) downloads the PAC within its bounds and reports a missing status", function()
		local cases = {
			{ { status = "200", body = "text" }, { 200, "text" }, 0 }, { { status = 404, body = "" }, { 404, "" }, 0 },
			{ { status = 0, error = "timeout" }, { 0 }, 1 }, { "no result", {}, 1 }, { false, {}, 1 }, { { body = "text" }, { nil, "text" }, 1 },
		}
		for index, case in ipairs(cases) do
			local got, calls
			helpers.assert_eq(warned(function()
				local built
				built, calls = ports({ answer = case[1] or nil })
				built.fetch_pac("http://pac/p", function(status, body) got = { status, body } end)
			end), case[3], "case " .. index)
			helpers.assert_eq(got, case[2], "case " .. index)
			helpers.assert_eq(calls.requests, { { url = "http://pac/p", headers = {}, options = { owner = "field_check.network",
				timeout_ms = 15000, max_body_bytes = BODY_BOUND, follow_redirects = true } } }, "case " .. index)
		end
	end)

	helpers.it("(check-ports) looks the route up, then requests the feed over https within its bounds", function()
		local steps, status, calls = chain({ receipt = DIRECT, answer = { ok = true, status = 200 } })
		helpers.assert_eq(status, 0)
		helpers.assert_eq(steps, { route_lookup = { state = "pass", value = "selected_direct" }, tls = { state = "pass", value = "trusted" },
			transfer = { state = "pass", value = "http_200" }, digest = { state = "skip", value = "get_only" } })
		helpers.assert_eq(calls.lookups, { { url = FEED, owner = "field_check.network.route", timeout_ms = 10000 } })
		helpers.assert_eq(calls.requests, { { url = FEED, headers = {}, options = { owner = "field_check.network",
			timeout_ms = 20000, max_body_bytes = BODY_BOUND, follow_redirects = true, https_only = true } } })
	end)

	helpers.it("(check-ports) names the route selected or the closed reason of its refusal", function()
		local cases = {
			{ { ok = true, proxies = { "http://a:1", "direct://" } }, "pass", "selected_proxy" }, { { ok = true }, "pass", "selected_proxy" },
			{ { ok = false, error = "proxy-native-failed" }, "fail", "proxy-native-failed" }, { nil, "fail", "proxy-lookup-failed" },
			{ { ok = false, error = "PRIVATE proxy-x" }, "fail", "proxy-lookup-failed" }, { { ok = false, error = 7 }, "fail", "proxy-lookup-failed" },
			{ { ok = false, error = "proxy-x y" }, "fail", "proxy-lookup-failed" }, { "text", "fail", "proxy-lookup-failed" },
		}
		for index, case in ipairs(cases) do
			local steps = chain({ receipt = case[1], answer = { ok = true, status = 200 } })
			helpers.assert_eq(steps.route_lookup, { state = case[2], value = case[3] }, "case " .. index)
			helpers.assert_eq(steps.transfer.state, "pass", "case " .. index)
		end
		local steps, _, calls = chain({ answer = { ok = true, status = 200 }, deps = { lookup = function() return nil, "proxy-owner-busy" end } })
		helpers.assert_eq(steps.route_lookup, { state = "fail", value = "proxy-owner-busy" })
		helpers.assert_eq(#calls.requests, 1)
	end)
end)

helpers.describe("network check ports: the transfer verdict", function()
	helpers.it("(check-ports) reads the transfer verdict from the status", function()
		local cases = {
			{ { ok = true, status = 399 }, "pass", "http_399" }, { { ok = true, status = 400 }, "fail", "http_400" },
			{ { ok = true, status = "204.9" }, "pass", "http_204" }, { { ok = true }, "pass", "http_0" },
		}
		for index, case in ipairs(cases) do
			local steps = chain({ receipt = DIRECT, answer = case[1] })
			helpers.assert_eq(steps.transfer, { state = case[2], value = case[3] }, "case " .. index)
			helpers.assert_eq(steps.tls, { state = "pass", value = "trusted" }, "case " .. index)
		end
		local steps = chain({ receipt = DIRECT, answer = { ok = false, failure_receipt = { stage = "tls" } } })
		helpers.assert_eq(steps.tls, { state = "fail", value = "certificate" })
		helpers.assert_eq(steps.transfer, { state = "fail", value = "certificate" })
		steps = chain({ receipt = DIRECT, answer = "no result" })
		helpers.assert_eq(steps.tls, { state = "skip", value = "not_reached" })
		helpers.assert_eq(steps.transfer, { state = "fail", value = "failed" })
	end)

	helpers.it("(check-ports) runs nothing without the feed address", function()
		local built, calls = ports({ deps = { feed_url = function() return nil end } })
		local got
		built.chain(function(...) got = { n = select("#", ...), ... } end)
		helpers.assert_eq(got, { n = 2, nil, {} })
		helpers.assert_eq({ calls.lookups, calls.requests }, { {}, {} })
	end)

	helpers.it("(check-ports) maps each failure to its closed token", function()
		local cases = {
			{ { failure_receipt = { stage = "tls" } }, "certificate" }, { { failure_receipt = { stage = "connect" } }, "connect" },
			{ { failure_receipt = { stage = "proxy_resolve" } }, "proxy_resolve" }, { { failure_receipt = { stage = "proxy_connect" } }, "proxy_connect" },
			{ { failure_receipt = { stage = "http", http_status = 407.9 }, status = 500 }, "http_407" },
			{ { failure_receipt = { stage = "http", http_status = 1 } }, "http_1" }, { { failure_receipt = { stage = "other", http_status = 407 } }, "failed" },
			{ { failure_receipt = { stage = "http", http_status = 0 }, error = "timeout" }, "timeout" }, { { failure_receipt = { stage = "http" }, status = 502 }, "http_502" },
			{ { failure_receipt = "tls" }, "failed" }, { { status = 1 }, "http_1" }, { { status = 503.5 }, "http_503" }, { { status = 0 }, "failed" },
			{ { status = -1 }, "failed" }, { { error = "timeout" }, "timeout" }, { { error = "PRIVATE" }, "failed" }, { "text", "failed" }, { nil, "failed" },
		}
		for index, case in ipairs(cases) do helpers.assert_eq(Ports.failure_token(case[1]), case[2], "case " .. index) end
	end)
end)

helpers.describe("network check ports: the managed daemon's routes", function()
	--- Plans the routes and returns every answer.
	local function plan(config)
		local built, calls = ports(config)
		local answers = {}
		built.route_plan(function(answer) answers[#answers + 1] = answer end)
		return answers, calls
	end

	helpers.it("(check-ports) looks each origin up in order and keeps its first selection", function()
		local answers, calls = plan({ deps = { selection = function(receipt)
			helpers.assert_eq(receipt, { mark = "receipt" })
			return { { mode = "selected", proxy = "http://a:1" }, { mode = "direct" } }
		end }, receipt = { mark = "receipt" } })
		helpers.assert_eq(answers, { { entries = { { origin = "https://one.example", route = "http://a:1" },
			{ origin = "https://two.example", route = "http://a:1" } } } })
		helpers.assert_eq(calls.lookups, { { url = "https://one.example", owner = "field_check.network.plan", timeout_ms = 10000 },
			{ url = "https://two.example", owner = "field_check.network.plan", timeout_ms = 10000 } })
		answers = plan({ receipt = { choices = { { mode = "environment", proxy = "http://unused:1" } } } })
		helpers.assert_eq(answers[1].entries[2].route, "direct")
	end)

	helpers.it("(check-ports) stops at the first failure with its closed reason", function()
		for index, case in ipairs({ { "proxy-native-failed", "proxy-native-failed" }, { "PRIVATE", "proxy-lookup-failed" },
			{ "proxy-x y", "proxy-lookup-failed" }, { nil, "proxy-lookup-failed" }, { 7, "proxy-lookup-failed" } }) do
			local answers, calls = plan({ receipt = { refusal = case[1] } })
			helpers.assert_eq(answers, { { failure = case[2] } }, "case " .. index)
			helpers.assert_eq(#calls.lookups, 1, "case " .. index)
		end
		helpers.assert_eq(plan({ deps = { lookup = function() return nil, "proxy-owner-busy" end } }), { { failure = "proxy-owner-busy" } })
		for _, origins in ipairs({ {}, "none" }) do
			local answers, calls = plan({ deps = { ollama_origins = function() return origins end } })
			helpers.assert_eq(answers, { { failure = "route-origins-unavailable" } })
			helpers.assert_eq(#calls.lookups, 0)
		end
	end)

	--- Probes one relay and returns every answer.
	local function probe(config, sabotage)
		local built, calls = ports(config)
		if sabotage then sabotage(config) end
		local answers = {}
		built.relay_probe("http://relay:3128", function(...) answers[#answers + 1] = { ... } end)
		return answers, calls
	end

	helpers.it("(check-ports) probes the relay for the first origin with an authorised, bounded request", function()
		local answers, calls = probe({})
		helpers.assert_eq(answers, { { { status = "not_needed" } } })
		helpers.assert_eq(calls.origin, "https://one.example")
		helpers.assert_eq({ calls.probe[1], calls.probe[2] }, { "http://relay:3128", "registry.example:443" })
		local options = calls.probe[3]
		helpers.assert_eq({ options.owner, options.timeout_ms, options.authorized() }, { "field_check.network.relay", 321, true })
	end)

	helpers.it("(check-ports) names an unavailable relay once", function()
		local unavailable = { { nil, "relay_unavailable" } }
		helpers.assert_eq(probe({ probe_refusal = "busy" }), unavailable)
		for index, config in ipairs({ { authority = false }, { deps = { ollama_origins = function() return nil end } } }) do
			local answers, calls = probe(config)
			helpers.assert_eq(answers, unavailable, "case " .. index)
			helpers.assert_nil(calls.probe, "case " .. index)
		end
		helpers.assert_eq(probe({}, function(config) config.no_relay_policy = true end), unavailable)
		local ok, err = pcall(ports, { no_relay_policy = true })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "the shared relay contract is unreadable")
	end)
end)

--- Builds the ports over the driver's own bindings, with these modules doubled.
--- @param modules table name -> double
--- @param body function(ports)
local function bound(modules, body)
	local names = {}
	for name in pairs(modules) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, value in pairs(modules) do package.loaded[name] = value end
	local ok, err = pcall(function() body(Ports.new()) end)
	restore()
	if not ok then error(err, 0) end
end

local SHELL, POLICY = "core.process.adapters.shell_runner", "core.network.engine.proxy_policy"

--- Reads the settings through a shell double.
local function settings(outputs, programs, environment)
	local commands, got = {}, nil
	bound({ [SHELL] = {
		has_command = function(name) return programs[name] == true end,
		exec_checked = function(command)
			commands[#commands + 1] = command
			local output = outputs[#commands]
			if output == false then return false, "PRIVATE" end
			return true, output
		end,
	}, [POLICY] = { environment = function() return environment or {} end } }, function(built)
		built.proxy_settings(function(answer) got = answer end)
	end)
	return got, commands
end

helpers.describe("network check ports: the real collaborators", function()
	helpers.it("(check-ports) runs each reader under a two-second bound and decodes its output", function()
		local timeout, gsettings = SystemCommands.path("timeout"), SystemCommands.path("gsettings")
		local got, commands = settings({ "'auto'\n", "'http://gnome/p'\n" }, { gsettings = true }, { http_proxy = "http://a" })
		helpers.assert_eq(got, { kinds = "env+gnome_pac", pac_url = "http://gnome/p" })
		helpers.assert_eq(commands, { timeout .. " 2 " .. gsettings .. " get org.gnome.system.proxy mode 2>/dev/null",
			timeout .. " 2 " .. gsettings .. " get org.gnome.system.proxy autoconfig-url 2>/dev/null" })
		got, commands = settings({ "2\n", "http://kde/p \n" }, { kreadconfig5 = true })
		helpers.assert_eq(got, { kinds = "kde_pac", pac_url = "http://kde/p" })
		helpers.assert_eq(commands, { timeout .. " 2 kreadconfig5 --file kioslaverc --group 'Proxy Settings' --key ProxyType 2>/dev/null",
			timeout .. " 2 kreadconfig5 --file kioslaverc --group 'Proxy Settings' --key 'Proxy Config Script' 2>/dev/null" })
		helpers.assert_eq(settings({ false, false }, { gsettings = true, kreadconfig6 = true }), { kinds = "none" })
		helpers.assert_eq(settings({}, { kreadconfig6 = true }), { kinds = "none" }, "a silent reader names no kind")
		helpers.assert_eq(settings({ "auto" }, { gsettings = true }), { failure = "unreadable" }, "GVariant text is quoted")
	end)

	helpers.it("(check-ports) binds the managed client, lookup, origins and policy", function()
		local seen = {}
		bound({
			["core.network.adapters.http_client"] = { get = function(url, headers, options, callback)
				seen.get = { url, headers, options.owner }
				callback({ status = 200, body = "pac" })
				return true
			end },
			["core.network.adapters.system_proxy"] = { lookup_owned = function(url, options, callback)
				seen.lookup = { url, options.owner }
				callback({ mark = "receipt" })
				return {}
			end },
			["core.network.engine.route_origins"] = { client = function(name) seen.client = name; return { "https://one.example" } end },
			[POLICY] = { load = function() return { selection = function(receipt)
				seen.selection = receipt
				return { { mode = "selected", proxy = "http://a:1" } }
			end } end },
		}, function(built)
			built.fetch_pac("http://pac/p", function(status, body) seen.pac = { status, body } end)
			built.route_plan(function(answer) seen.plan = answer end)
			helpers.assert_eq(type(built.relay.authority), "function", "the shipped relay contract is bound")
		end)
		helpers.assert_eq(seen, { get = { "http://pac/p", {}, "field_check.network" }, pac = { 200, "pac" }, client = "ollama",
			lookup = { "https://one.example", "field_check.network.plan" }, selection = { mark = "receipt" },
			plan = { entries = { { origin = "https://one.example", route = "http://a:1" } } } })
		local answer
		bound({ ["core.network.adapters.system_proxy"] = { lookup_owned = function(_, _, callback) callback({}); return {} end },
			[POLICY] = { load = function() return nil, "proxy-policy-unavailable" end } }, function(built)
			built.route_plan(function(value) answer = value end)
		end)
		helpers.assert_eq(answer, { failure = "proxy-policy-unavailable" })
	end)
end)

helpers.describe("network check ports: the feed address", function()
	helpers.it("(check-ports) reads the feed address from the shipped defaults, or runs no request", function()
		--- Runs the chain over one defaults file and returns the address looked up.
		local function feed(file, sources)
			local looked, path
			bound({
				["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end },
				["core.fs.engine.regular_file_reader"] = { open_source = function(value) path = value; return file end },
				["updater.engine.release_sources"] = { resolve = function(defaults) return sources and sources(defaults) end },
				["core.network.adapters.system_proxy"] = { lookup_owned = function(url) looked = url; return nil, "proxy-owner-busy" end },
				["core.network.adapters.http_client"] = { get = function() return true end },
			}, function(built) built.chain(function() end) end)
			helpers.assert_eq(path, "/shared/updater/data/defaults.json")
			return looked
		end
		--- One opened file answering `text`.
		local function file(text, closed)
			return { read = function(_, format) helpers.assert_eq(format, "*a"); return text end, close = function() return closed ~= false end }
		end
		local function resolve(defaults) return type(defaults) == "table" and { feed_url = "https://feed/" .. defaults.name } or nil end
		helpers.assert_eq(feed(file('{"name":"x"}'), resolve), "https://feed/x")
		for index, case in ipairs({ { nil, resolve }, { file(nil), resolve }, { file('{"name":"x"}', false), resolve },
			{ file("{"), resolve }, { file('{"name":"x"}'), nil } }) do
			helpers.assert_nil(feed(case[1], case[2]), "case " .. index)
		end
	end)
end)

return helpers
