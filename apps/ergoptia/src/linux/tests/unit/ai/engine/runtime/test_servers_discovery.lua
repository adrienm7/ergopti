--- tests/unit/ai/engine/runtime/test_servers_discovery.lua

--- ==============================================================================
--- MODULE: Local Server Discovery Port Tests
--- DESCRIPTION:
--- Drives the Linux discovery owner over a two-server catalogue, a hand-settled
--- port scan, a hand-pumped event loop and scripted HTTP operations: target
--- resolution, menu receipts, configuration writes, native request ownership,
--- the row views, and what a cancellation, a pause and a shutdown acknowledge.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Timings = require("core.timing.engine.timings")

local SUBJECT = "ai.engine.local_servers.local_servers"
local ALPHA, BETA = "http://127.0.0.1:9001/v1", "http://127.0.0.1:9002/v1"

local function yes() return true end

--- The fields a request is built from, without where the port was read.
local function wire(target)
	return { id = target.id, entry_id = target.entry_id, provider = target.provider, base_url = target.base_url, token = target.token }
end

--- Loads the module over its doubles and runs one scenario.
--- @param scenario function Receives (Servers, world).
--- @param options table|nil { catalogue = { order, servers, discovery, identities } }
local function run(scenario, options)
	options = options or {}
	local world = { entries = {}, source = {}, now = 0, calls = {}, scans = {}, deferred = {}, logs = {}, upserts = {} }
	local catalogue = options.catalogue or {}
	local servers = catalogue.servers or {
		alpha = { id = "alpha", label = "Alpha", base_url = ALPHA, auth = "optional" },
		beta = { id = "beta", label = "Beta", base_url = BETA, auth = "optional" },
	}
	local doubles = {}
	doubles["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
		return function(_, message, ...)
			world.logs[#world.logs + 1] = { level = level, text = select("#", ...) > 0 and message:format(...) or message }
		end
	end })
	doubles["ai.engine.local_servers.catalogue"] = { load = function()
		return catalogue.order or { "alpha", "beta" }, servers, true,
			catalogue.discovery or { alpha = { name = "alpha" }, beta = { name = "beta" } }, {}, {}, catalogue.identities or {}
	end }
	doubles["ai.engine.local_servers.ports"] = { scan_owned = function(entries, on_done, admission)
		local operation = { settled = false, cancels = 0 }
		function operation:is_settled() return self.settled end
		function operation:cancel() self.cancels = self.cancels + 1; return self.settled end
		local scan = { entries = entries, on_done = on_done, admission = admission, operation = operation }
		world.scans[#world.scans + 1] = scan
		if world.during_scan then return world.during_scan(scan) end
		return operation
	end }
	doubles["ai.engine.settings.api_entries"] = {
		capture_source = function()
			if world.during_capture then world.during_capture() end
			return world.source
		end,
		source_is_current = function(receipt) return receipt ~= nil and receipt == world.source end,
		list = function() return world.entries end,
		get = function(id)
			for _, entry in ipairs(world.entries) do if entry.id == id then return entry end end
			return nil
		end,
		active = function() return world.active end,
		upsert_local = function(...)
			world.upserts[#world.upserts + 1] = { n = select("#", ...), ... }
			if world.upsert then return world.upsert(...) end
			return { id = "saved" }
		end,
	}
	doubles["ai.engine.api.api_remote"] = {
		provider = function(id) return { id = id, label = "OpenAI-like" } end,
		normalize_base_url = function(...)
			if world.normalize then return world.normalize(...) end
			return require("ai.engine.api.base_url").normalize(...)
		end,
		redact_url = function() return "<redacted>" end,
	}
	doubles["core.network.adapters.http_client"] = { get_owned = function(url, headers, request_options, callback)
		local operation = { started = true, settled = false, cancels = 0 }
		function operation:is_settled() return self.settled end
		function operation:on_settled(fn) self.observer = fn; return true end
		function operation:cancel() self.cancels = self.cancels + 1; return self.settled end
		local call = { url = url, headers = headers, options = request_options, callback = callback, operation = operation }
		world.calls[#world.calls + 1] = call
		--- Delivers one response, then the physical close.
		function call.finish(response)
			callback(response)
			operation.settled = true
			if operation.observer then operation.observer() end
		end
		if world.during_get then return world.during_get(call) end
		return operation
	end }
	doubles["core.events.loop"] = { defer = function(fn)
		if world.defer then return world.defer(fn) end
		world.deferred[#world.deferred + 1] = fn
		return true
	end }
	doubles["core.logger.engine.monotonic"] = { now_ms = function()
		if world.clock_raises then error("clock lost") end
		return world.now
	end }
	local held = { [SUBJECT] = package.loaded[SUBJECT] or false }
	for name, double in pairs(doubles) do
		held[name] = package.loaded[name] or false
		package.loaded[name] = double
	end
	world.ports = doubles["ai.engine.local_servers.ports"]
	package.loaded[SUBJECT] = nil

	--- Counts the log lines of one level holding a text.
	function world.logged(level, text)
		local count = 0
		for _, entry in ipairs(world.logs) do
			if entry.level == level and entry.text:find(text, 1, true) then count = count + 1 end
		end
		return count
	end
	--- Settles the latest port scan with each server's state.
	--- @param states table|nil Id -> fields merged over a running server at its default address.
	function world.scanned(states)
		local scan, results = world.scans[#world.scans], {}
		for _, entry in ipairs(scan.entries) do
			local result = { id = entry.id, running = true, pids = { 5 }, base_url = entry.base_url, source = "default",
				port = 1, detail = "fake" }
			for key, value in pairs(states and states[entry.id] or {}) do result[key] = value end
			-- As the shared policy answers: a stopped server has no port source.
			if not result.running then result.source = nil end
			results[entry.id] = result
		end
		scan.on_done(results)
		scan.operation.settled = true
	end
	--- Runs the deferred work of one loop turn.
	function world.pump()
		local batch = world.deferred
		world.deferred = {}
		for _, fn in ipairs(batch) do fn() end
	end
	--- Runs one whole sweep; answers maps the port of each URL to its response.
	function world.sweep(Servers, answers, states, on_done)
		local from = #world.calls
		assert(Servers.rescan(yes, on_done) == true, "the rescan was refused")
		world.scanned(states)
		world.pump()
		for index = from + 1, #world.calls do
			local call = world.calls[index]
			call.finish(answers[call.url:match(":(%d+)/")] or { ok = false, status = 0, body = "" })
		end
	end
	local ok, err = xpcall(function() scenario(require(SUBJECT), world) end, debug.traceback)
	for name, value in pairs(held) do package.loaded[name] = value or nil end
	if not ok then error(err, 0) end
end

--- One models answer.
local function models(...)
	local data = {}
	for _, id in ipairs({ ... }) do data[#data + 1] = { id = id } end
	return { ok = true, status = 200, body = Json.encode({ data = Json.array(data) }) }
end

local NEEDS_KEY = { ok = false, status = 401, body = "" }

--- One stored entry.
local function entry(fields)
	local built = { id = "e1", provider = "alpha", base_url = ALPHA, token = "", model = "m", label = "E" }
	for key, value in pairs(fields or {}) do built[key] = value end
	return built
end

helpers.describe("Local server targets", function()
	helpers.it("a server without an entry follows its catalogue address, then the running scan", function()
		run(function(Servers, world)
			helpers.assert_nil(Servers.target("absent"))
			helpers.assert_nil(Servers.port_scan("alpha"), "nothing was scanned yet")
			helpers.assert_eq(Servers.target("alpha"), { id = "alpha", base_url = ALPHA, token = "" })
			world.sweep(Servers, {}, { alpha = { base_url = "http://127.0.0.1:9100/v1", source = "settings", port = 9100 },
				beta = { running = false, base_url = "http://127.0.0.1:9200/v1" } })
			helpers.assert_eq(Servers.target("alpha"),
				{ id = "alpha", base_url = "http://127.0.0.1:9100/v1", token = "", port_source = "settings" })
			helpers.assert_eq(Servers.target("beta"), { id = "beta", base_url = BETA, token = "" })
			helpers.assert_eq(Servers.port_scan("alpha"), { running = true, pids = { 5 },
				base_url = "http://127.0.0.1:9100/v1", port = 9100, source = "settings", detail = "fake" })
			world.sweep(Servers, {}, { alpha = { api_key = "secret" } })
			helpers.assert_nil(Servers.port_scan("alpha").api_key, "a found key never leaves this module")
		end)
	end)

	helpers.it("an entry at the default address follows the scan, another address is the user's", function()
		run(function(Servers, world)
			world.entries = { entry({ token = "k" }) }
			helpers.assert_eq(wire(Servers.target("alpha")),
				{ id = "alpha", entry_id = "e1", provider = "alpha", base_url = ALPHA, token = "k" })
			world.sweep(Servers, {}, { alpha = { base_url = "http://127.0.0.1:9100/v1", source = "listening" } })
			for _, stored in ipairs({ ALPHA, "" }) do
				world.entries[1].base_url = stored
				local target = Servers.target("alpha")
				helpers.assert_eq(target.base_url, "http://127.0.0.1:9100/v1")
				helpers.assert_eq(target.port_source, "listening")
			end
			world.entries[1].base_url = "http://10.0.0.2:7000/v1"
			local target = Servers.target("alpha")
			helpers.assert_eq(target.base_url, "http://10.0.0.2:7000/v1")
			helpers.assert_eq(target.port_source, "user")
			world.sweep(Servers, {}, { alpha = { running = false, base_url = "http://127.0.0.1:9100/v1" } })
			world.entries[1].base_url = ""
			helpers.assert_eq(Servers.target("alpha").base_url, ALPHA, "a stopped server gives no address")
		end)
	end)

	helpers.it("the active matching entry wins, and an exact provider before a generic one", function()
		run(function(Servers, world)
			local generic = entry({ id = "generic", provider = "openai", token = "g" })
			local first, second = entry({ id = "first" }), entry({ id = "second" })
			world.entries = { generic, first, second }
			helpers.assert_eq(Servers.target("alpha").entry_id, "first")
			world.active = second
			helpers.assert_eq(Servers.target("alpha").entry_id, "second")
			world.active = generic
			helpers.assert_eq(Servers.target("alpha").entry_id, "first", "an exact entry beats the active generic one")
			world.entries = { generic }
			helpers.assert_eq(wire(Servers.target("alpha")),
				{ id = "alpha", entry_id = "generic", provider = "openai", base_url = ALPHA, token = "g" })
			world.active = entry({ id = "elsewhere", provider = "beta" })
			helpers.assert_eq(Servers.target("alpha").entry_id, "generic")
		end)
	end)

	helpers.it("a configured view answers only for its own unchanged entry", function()
		run(function(Servers, world)
			world.entries = { entry({ id = "own", provider = "openai", base_url = "http://127.0.0.1:7777/v1", token = "t" }) }
			helpers.assert_eq(Servers.order(), { "alpha", "beta", "configured:own" })
			helpers.assert_eq(Servers.servers()["configured:own"].label, "OpenAI-like")
			helpers.assert_eq(Servers.target("configured:own"), { id = "configured:own", entry_id = "own", provider = "openai",
				base_url = "http://127.0.0.1:7777/v1", token = "t" })
			local entries = package.loaded["ai.engine.settings.api_entries"]
			local original = entries.get
			for _, changed in ipairs({ false, { provider = "openai_compat" }, { base_url = "http://127.0.0.1:7778/v1" } }) do
				entries.get = function(id)
					local found = original(id)
					if changed == false then return nil end
					local copy = {}
					for key, value in pairs(found) do copy[key] = changed[key] or value end
					return copy
				end
				helpers.assert_nil(Servers.target("configured:own"))
			end
			entries.get = original
			world.entries = {}
			helpers.assert_eq(Servers.order(), { "alpha", "beta" })
			helpers.assert_nil(Servers.target("configured:own"))
		end)
	end)

	helpers.it("each reader sees an entry added since the last one", function()
		for _, provider in ipairs({ "openai", "openai_compat" }) do
			local added = { entry({ id = "own", provider = provider, base_url = "http://127.0.0.1:7777/v1" }) }
			run(function(Servers, world)
				Servers.order()
				world.entries = added
				helpers.assert_eq(Servers.target("configured:own").provider, provider)
			end)
			run(function(Servers, world)
				Servers.order()
				world.entries = added
				helpers.assert_eq(#Servers.views(), 3)
				helpers.assert_eq(Servers.views()[3].id, "configured:own")
				package.loaded["ai.engine.settings.api_entries"].get = function() return nil end
				helpers.assert_eq(#Servers.views(), 2, "a row whose entry is gone is not shown")
			end)
		end
	end)

	helpers.it("the returned order is the caller's own copy", function()
		run(function(Servers)
			local order = Servers.order()
			order[1] = "changed"
			helpers.assert_eq(Servers.order(), { "alpha", "beta" })
		end)
	end)
end)

helpers.describe("Local server menu receipts and writes", function()
	helpers.it("a receipt holds until the source, the target, the configuration or the verdict changes", function()
		local changes = {
			source = function(_, world) world.source = {} end,
			token = function(_, world) world.entries[1].token = "other" end,
			address = function(_, world) world.entries[1].base_url = "http://10.0.0.3:1/v1" end,
			entry = function(_, world) world.entries[1].id = "e2" end,
			provider = function(_, world) world.entries[1].provider = "openai" end,
			cancel = function(Servers) Servers.cancel() end,
			shutdown = function(Servers) Servers.shutdown() end,
			sweep = function(Servers, world) world.sweep(Servers, { ["9001"] = models("m1", "m3") }) end,
			configuration = function(Servers) Servers.apply(Servers.capture("beta"), { base_url = "http://127.0.0.1:5/v1" }, yes) end,
		}
		for name, change in pairs(changes) do
			run(function(Servers, world)
				world.entries = { entry() }
				world.sweep(Servers, { ["9001"] = models("m1", "m2") })
				local receipt = Servers.capture("alpha")
				helpers.assert_eq(Servers.is_current(receipt), true, name)
				helpers.assert_eq(Servers.is_current(receipt, "m2"), true, name)
				world.sweep(Servers, { ["9001"] = models("m1", "m2") })
				helpers.assert_eq(Servers.is_current(receipt, "m1"), true, "an identical sweep changes nothing")
				change(Servers, world)
				helpers.assert_eq(Servers.is_current(receipt), false, name)
			end)
		end
	end)

	helpers.it("a model is current only while the answering server still lists it", function()
		run(function(Servers, world)
			helpers.assert_eq(Servers.is_current({}), false, "an unknown receipt")
			helpers.assert_eq(Servers.is_current(nil), false)
			world.sweep(Servers, { ["9001"] = models("m1"), ["9002"] = NEEDS_KEY })
			helpers.assert_eq(Servers.is_current(Servers.capture("alpha"), "m2"), false)
			helpers.assert_eq(Servers.is_current(Servers.capture("alpha"), "m1"), true)
			helpers.assert_eq(Servers.is_current(Servers.capture("beta"), "m1"), false, "a server asking for a key lists nothing")
			local receipt = Servers.capture("alpha")
			Servers.result("alpha").models[2] = "m2"
			helpers.assert_eq(Servers.is_current(receipt, "m1"), false, "the list grew")
			Servers.result("alpha").models[2] = nil
			Servers.result("alpha").models[1] = "m9"
			helpers.assert_eq(Servers.is_current(receipt, "m9"), false, "the list was replaced")
			Servers.result("alpha").models[1] = "m1"
			helpers.assert_eq(Servers.is_current(receipt, "m1"), true)
			Servers.result("alpha").base_url = "http://127.0.0.1:1/v1"
			helpers.assert_eq(Servers.is_current(receipt, "m1"), false, "another address answered")
		end)
	end)

	helpers.it("no receipt is given without a source, a target or an open owner", function()
		run(function(Servers, world)
			helpers.assert_type(Servers.capture("alpha"), "table")
			helpers.assert_eq(Servers.is_current(Servers.capture("alpha"), "m"), false, "nothing was swept")
			helpers.assert_nil(Servers.capture("absent"))
			world.source = nil
			helpers.assert_nil(Servers.capture("alpha"))
			world.source = {}
			Servers.shutdown()
			helpers.assert_nil(Servers.capture("alpha"))
		end)
	end)

	helpers.it("an address or a key without a model stays pending, per field, and outdates the verdicts", function()
		run(function(Servers, world)
			world.sweep(Servers, {})
			helpers.assert_eq(Servers.is_stale(), false)
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { base_url = "http://127.0.0.1:77/v1" }, yes),
				{ saved = false, pending = true })
			helpers.assert_eq(Servers.is_stale(), true)
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { token = "k" }, yes), { saved = false, pending = true })
			helpers.assert_eq(Servers.target("alpha"),
				{ id = "alpha", base_url = "http://127.0.0.1:77/v1", token = "k", port_source = "user" })
			helpers.assert_eq(Servers.apply(Servers.capture("beta"), { token = "b" }, yes).pending, true)
			helpers.assert_eq(Servers.target("beta"), { id = "beta", base_url = BETA, token = "b", port_source = "default" })
			helpers.assert_eq(#world.upserts, 0)
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { token = "" }, yes).pending, true)
			helpers.assert_eq(Servers.target("alpha").token, "", "a local server needs no key")
		end)
	end)

	helpers.it("an invalid pending field, a refused consent or a stale receipt writes nothing", function()
		run(function(Servers, world)
			local receipt = Servers.capture("alpha")
			for index, fields in ipairs({ { base_url = 5 }, { token = 5 }, { label = "x" }, { base_url = "ftp://x" }, { base_url = "" } }) do
				helpers.assert_nil(Servers.apply(receipt, fields, yes), "case " .. index)
			end
			for _, admit in ipairs({ function() return false end, function() error("gone") end, function() return 1 end, "yes" }) do
				helpers.assert_nil(Servers.apply(receipt, { token = "k" }, admit))
			end
			helpers.assert_nil(Servers.apply({}, { token = "k" }, yes))
			helpers.assert_eq(Servers.is_current(receipt), true, "no refusal changed the configuration")
			helpers.assert_eq(Servers.target("alpha").token, "")
			helpers.assert_eq(Servers.apply(receipt, { token = "k" }, yes).pending, true)
			helpers.assert_nil(Servers.apply(receipt, { token = "k2" }, yes), "the first write spent the receipt")
		end)
	end)

	helpers.it("a key a server requires cannot be emptied", function()
		run(function(Servers)
			helpers.assert_nil(Servers.apply(Servers.capture("alpha"), { token = "" }, yes))
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { token = "k" }, yes).pending, true)
		end, { catalogue = { order = { "alpha" },
			servers = { alpha = { id = "alpha", label = "Alpha", base_url = ALPHA, auth = "required" } } } })
	end)

	helpers.it("a model choice saves the pending address and key, then forgets them", function()
		run(function(Servers, world)
			world.upsert = function(_, _, _, admit)
				world.admitted = admit()
				return { id = "saved" }
			end
			Servers.apply(Servers.capture("alpha"), { base_url = "http://127.0.0.1:9001/v1", token = "k" }, yes)
			world.sweep(Servers, { ["9001"] = models("m1") })
			local receipt = Servers.capture("alpha")
			helpers.assert_nil(Servers.apply(receipt, { model = "other" }, yes), "a model the server does not list")
			helpers.assert_eq(#world.upserts, 0)
			local saved = Servers.apply(receipt, { model = "m1" }, yes)
			helpers.assert_eq(saved, { saved = true, entry = { id = "saved" } })
			local call = world.upserts[1]
			helpers.assert_eq(call[1], "alpha")
			helpers.assert_eq(call[2], { base_url = ALPHA, token = "k", model = "m1" })
			helpers.assert_true(call[3] == world.source)
			helpers.assert_eq(world.admitted, true)
			helpers.assert_eq(call[5], true, "a model choice selects its entry")
			helpers.assert_nil(call[6])
			helpers.assert_eq(Servers.target("alpha").token, "", "the pending key moved to the entry")
			helpers.assert_eq(Servers.is_current(receipt), false)
			helpers.assert_eq(Servers.is_stale(), true)
		end)
	end)

	helpers.it("an entry's own fields are saved over its stored ones without selecting it", function()
		run(function(Servers, world)
			world.entries = { entry({ token = "old", base_url = "http://10.0.0.2:7000/v1" }) }
			local receipt = Servers.capture("alpha")
			world.upsert = function() return nil end
			helpers.assert_nil(Servers.apply(receipt, { token = "new" }, yes))
			helpers.assert_eq(Servers.is_current(receipt), true, "a refused save spends nothing")
			world.upsert = nil
			helpers.assert_eq(Servers.apply(receipt, { token = "new" }, yes).saved, true)
			helpers.assert_eq(world.upserts[2][2], { base_url = "http://10.0.0.2:7000/v1", token = "new", model = "m" })
			helpers.assert_eq(Servers.is_current(receipt), false, "a save spends its receipt")
			helpers.assert_eq(world.upserts[2][5], false)
			helpers.assert_eq(world.upserts[2][6], "e1")
			Servers.apply(Servers.capture("alpha"), { base_url = "http://10.0.0.3:7000/v1" }, yes)
			helpers.assert_eq(world.upserts[3][2], { base_url = "http://10.0.0.3:7000/v1", token = "old", model = "m" })
		end)
	end)
end)

helpers.describe("Local server sweeps", function()
	helpers.it("the scan receives each described server and a live admission; an undescribed one never runs", function()
		run(function(Servers, world)
			local done = {}
			helpers.assert_eq(Servers.rescan(yes, function(changed) done[#done + 1] = changed end), true)
			helpers.assert_eq(world.scans[1].entries, { { id = "alpha", descriptor = { name = "alpha" }, base_url = ALPHA } })
			helpers.assert_eq(world.scans[1].admission(), true)
			helpers.assert_eq(Servers.is_sweeping(), true)
			helpers.assert_eq(#world.calls, 0)
			world.scanned()
			world.pump()
			helpers.assert_eq(#world.calls, 1)
			helpers.assert_eq(Servers.is_sweeping(), true)
			helpers.assert_eq(done, {})
			world.calls[1].finish(models("m"))
			helpers.assert_eq(done, { true })
			helpers.assert_eq(Servers.is_sweeping(), false)
			helpers.assert_eq(Servers.port_scan("beta"), { running = false, pids = {}, base_url = BETA,
				detail = "no discovery descriptor in local_servers.json" })
		end, { catalogue = { discovery = { alpha = { name = "alpha" } } } })
	end)

	helpers.it("each probe names its owner, deadline, headers and address", function()
		run(function(Servers, world)
			world.entries = { entry({ token = "secret" }) }
			Servers.rescan(yes)
			world.scanned()
			world.pump()
			helpers.assert_eq(#world.calls, 2)
			local first, second = world.calls[1], world.calls[2]
			helpers.assert_eq(first.url, ALPHA .. "/models")
			helpers.assert_eq(first.headers, { Accept = "application/json", Authorization = "Bearer secret" })
			helpers.assert_eq(first.options, { owner = "llm_local_server:alpha", follow_redirects = false,
				timeout_ms = Timings.ms("llm", "local_server_probe_timeout_ms") })
			helpers.assert_eq(second.headers, { Accept = "application/json" })
			helpers.assert_eq(second.options.owner, "llm_local_server:beta")
		end)
	end)

	helpers.it("a stopped server is not probed, unless the user gave its address", function()
		run(function(Servers, world)
			local stopped = { alpha = { running = false }, beta = { running = false } }
			world.entries = { entry({ base_url = "http://10.0.0.2:7000/v1" }),
				entry({ id = "own", provider = "openai", base_url = "http://127.0.0.1:7777/v1" }) }
			world.sweep(Servers, {}, stopped)
			helpers.assert_eq(#world.calls, 2)
			helpers.assert_eq(world.calls[1].url, "http://10.0.0.2:7000/v1/models")
			helpers.assert_eq(world.calls[2].url, "http://127.0.0.1:7777/v1/models")
			helpers.assert_eq(world.logged("debug", "'beta' is not probed: fake"), 1)
			helpers.assert_eq(world.logged("debug", "'alpha' probed at <redacted> (address set by the user)"), 1)
			helpers.assert_eq(world.logged("debug", "'configured:own' probed"), 1)
		end)
		run(function(Servers, world)
			world.sweep(Servers, {}, { alpha = { source = "settings" } })
			helpers.assert_eq(world.logged("debug", "'alpha' probed at <redacted> (port from settings)"), 1)
		end)
	end)

	helpers.it("the sweep's outcome is logged with each answering server's source and name", function()
		local identities = {
			alpha = { group = { "alpha", "twin" }, rule = { model_field = "id", equals = "a" } },
			twin = { group = { "alpha", "twin" }, rule = { model_field = "id", equals = "t" } },
		}
		local servers = {
			alpha = { id = "alpha", label = "Alpha", base_url = ALPHA, auth = "optional", address_default = "alpha" },
			twin = { id = "twin", label = "Twin", base_url = ALPHA, auth = "optional", address_default = "alpha" },
		}
		local catalogue = { order = { "alpha", "twin" }, servers = servers, identities = identities,
			discovery = { alpha = {}, twin = {} } }
		run(function(Servers, world)
			world.sweep(Servers, { ["9001"] = models("t") })
			helpers.assert_eq(world.logged("info", "Local servers swept: alpha at " .. ALPHA .. " answers as twin, twin=up at "
				.. ALPHA .. " (port from default)."), 1)
			world.sweep(Servers, { ["9001"] = models("t") }, { twin = { running = false } })
			helpers.assert_eq(world.logged("info", "Local servers swept: alpha=up at " .. ALPHA
				.. " (port from default) (answers as twin)."), 1)
			helpers.assert_eq(Servers.views()[1].display_name, "Twin")
			world.sweep(Servers, {})
			helpers.assert_eq(world.logged("info", "Local servers swept: none answers."), 1)
		end, { catalogue = catalogue })
		run(function(Servers, world)
			world.entries = { entry({ base_url = "http://10.0.0.2:7000/v1" }) }
			world.sweep(Servers, { ["7000"] = NEEDS_KEY })
			helpers.assert_eq(world.logged("info", "Local servers swept: alpha=needs_key at http://10.0.0.2:7000/v1."), 1)
		end)
	end)

	helpers.it("a changed private source drops the old verdicts, an unchanged one keeps them", function()
		run(function(Servers, world)
			world.sweep(Servers, { ["9001"] = models("m") })
			helpers.assert_eq(Servers.detected(), { "alpha" })
			helpers.assert_eq(Servers.result("alpha").status, "up")
			world.source = {}
			helpers.assert_eq(Servers.detected(), {})
			helpers.assert_nil(Servers.result("alpha"))
			world.sweep(Servers, { ["9001"] = models("m") })
			world.source = nil
			helpers.assert_nil(Servers.result("alpha"), "an unreadable source")
			helpers.assert_eq(Servers.rescan(yes), false, "no probe without a source")
			helpers.assert_eq(#world.scans, 2)
			world.source = {}
			helpers.assert_eq(Servers.is_stale(), true)
			world.sweep(Servers, { ["9001"] = models("m") })
			helpers.assert_eq(Servers.result("alpha").status, "up")
		end)
	end)

	helpers.it("a source that becomes readable after an unreadable one is a change", function()
		run(function(Servers, world)
			local receipt
			world.source = nil
			Servers.order()
			world.source = {}
			-- The first read after the return must already refresh the view: a receipt taken before is void.
			local entries = package.loaded["ai.engine.settings.api_entries"]
			entries.source_is_current = function() return true end
			receipt = Servers.capture("alpha")
			world.source = nil
			Servers.order()
			world.source = {}
			helpers.assert_eq(Servers.is_current(receipt), false)
		end)
	end)

	helpers.it("verdicts age out at the shared bound", function()
		run(function(Servers, world)
			world.sweep(Servers, {})
			world.now = Timings.ms("llm", "local_server_detection_max_age_ms") - 1
			helpers.assert_eq(Servers.is_stale(), false)
			world.now = world.now + 1
			helpers.assert_eq(Servers.is_stale(), true)
		end)
	end)

	helpers.it("rescans asked during a scan join it, and the newest admission decides", function()
		run(function(Servers, world)
			local first, second = {}, {}
			local allowed = false
			helpers.assert_eq(Servers.rescan(yes, function(changed) first[#first + 1] = changed end), true)
			helpers.assert_eq(Servers.rescan(yes), true)
			helpers.assert_eq(Servers.rescan(function() local now = allowed; allowed = true; return now or world.joining end,
				function(changed) second[#second + 1] = changed end), false)
			world.joining, allowed = true, false
			helpers.assert_eq(Servers.rescan(function() return world.joining end,
				function(changed) second[#second + 1] = changed end), true)
			helpers.assert_eq(#world.scans, 1)
			world.joining = false
			world.scanned()
			world.pump()
			helpers.assert_eq(#world.calls, 0)
			helpers.assert_eq(first, { false })
			helpers.assert_eq(second, { false })
			helpers.assert_eq(world.logged("warn", "not admitted after its port scan"), 1)
		end)
		run(function(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = { 1, changed } end)
			Servers.rescan(yes, function(changed) done[#done + 1] = { 2, changed } end)
			world.scanned()
			world.pump()
			for _, call in ipairs(world.calls) do call.finish(models("m")) end
			helpers.assert_eq(done, { { 1, true }, { 2, true } })
		end)
	end)

	helpers.it("a rescan needs an open owner, a consent, a source and no pause", function()
		run(function(Servers, world)
			for _, admit in ipairs({ "yes", function() return false end, function() error("gone") end, function() return 1 end }) do
				helpers.assert_eq(Servers.rescan(admit), false)
			end
			helpers.assert_eq(Servers.rescan(nil), false)
			helpers.assert_eq(#world.scans, 0)
			local asked = 0
			helpers.assert_eq(Servers.rescan(function() asked = asked + 1; return asked < 2 end), false,
				"a consent withdrawn while the old scans retire")
			world.during_capture = function() Servers.cancel() end
			helpers.assert_eq(Servers.rescan(yes), false, "cancelled while the source was read")
			world.during_capture = nil
			helpers.assert_eq(#world.scans, 0)
			Servers.pause()
			helpers.assert_eq(Servers.rescan(yes), false)
			Servers.resume()
			helpers.assert_eq(Servers.cancel(), true)
			helpers.assert_eq(Servers.shutdown(), true)
			helpers.assert_eq(Servers.rescan(yes), false)
			helpers.assert_eq(#world.scans, 0)
		end)
	end)

	helpers.it("a probe the loop refuses is a silent server, not a pending one", function()
		for _, defer in ipairs({ function() return false end, function() error("loop stopped") end }) do
			run(function(Servers, world)
				local done = {}
				world.defer = defer
				Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
				world.scanned()
				helpers.assert_eq(done, { true })
				helpers.assert_eq(Servers.result("alpha").status, "down")
				helpers.assert_eq(world.logged("warn", "Local discovery probe was refused"), 2)
				helpers.assert_eq(Servers.cancel(), true, "nothing stays queued")
			end)
		end
	end)

	helpers.it("a sweep that replaces a queued one probes each server once", function()
		run(function(Servers, world)
			Servers.rescan(yes)
			world.scanned()
			Servers.rescan(yes)
			world.scanned()
			helpers.assert_eq(#world.deferred, 4)
			world.pump()
			helpers.assert_eq(#world.calls, 2)
		end)
	end)
end)

helpers.describe("Local server probe ownership", function()
	--- Starts one sweep of the first server only and returns its probe.
	local function probe(Servers, world, admit, on_done)
		helpers.assert_eq(Servers.rescan(admit or yes, on_done), true)
		world.scanned({ beta = { running = false } })
		world.pump()
		return world.calls[#world.calls]
	end

	helpers.it("an answer counts once, and only while its source, consent and target hold", function()
		local withdrawals = {
			source = function(_, world) world.source = {} end,
			consent = function(_, world) world.refused = true end,
			target = function(_, world) world.entries = { entry({ token = "k" }) } end,
			shutdown = function(Servers) Servers.shutdown() end,
			cancel = function(Servers) Servers.cancel() end,
		}
		for name, withdraw in pairs(withdrawals) do
			run(function(Servers, world)
				local call = probe(Servers, world, function() return not world.refused end)
				withdraw(Servers, world)
				call.finish(models("m"))
				helpers.assert_true((Servers.result("alpha") or {}).status ~= "up", name)
				if name == "source" then
					helpers.assert_eq(Servers.result("alpha").status, "down", "the refused answer is this source's verdict")
				end
			end)
		end
		run(function(Servers, world)
			local call = probe(Servers, world)
			call.finish(models("m"))
			call.callback(models("late"))
			helpers.assert_eq(Servers.result("alpha").models, { "m" })
		end)
	end)

	helpers.it("a probe whose turn comes after a change is never sent", function()
		for _, withdraw in ipairs({ function(_, world) world.source = {} end, function(_, world) world.refused = true end,
			function(_, world) world.entries = { entry({ token = "k" }) } end }) do
			run(function(Servers, world)
				Servers.rescan(function() return not world.refused end)
				world.scanned({ beta = { running = false } })
				withdraw(Servers, world)
				world.pump()
				helpers.assert_eq(#world.calls, 0)
				helpers.assert_eq(Servers.cancel(), true)
			end)
		end
	end)

	helpers.it("an address that cannot be called is a silent server and frees its slot", function()
		run(function(Servers, world)
			world.entries = { entry({ base_url = "not an address" }) }
			helpers.assert_nil(probe(Servers, world))
			helpers.assert_eq(Servers.result("alpha").status, "down")
			helpers.assert_eq(world.logged("error", ""), 0, "a bad address is no fault")
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("a raising collaborator is reported, contained and leaves the sweep answered", function()
		run(function(Servers, world)
			world.normalize = function() error("address policy") end
			helpers.assert_nil(probe(Servers, world))
			helpers.assert_eq(world.logged("error", "acquisition raised"), 1)
			helpers.assert_eq(Servers.result("alpha").status, "down")
		end)
		run(function(Servers, world)
			local call = probe(Servers, world)
			world.clock_raises = true
			call.finish(models("m"))
			helpers.assert_eq(world.logged("error", "HTTP callback raised"), 1)
			world.clock_raises = false
			helpers.assert_eq(Servers.cancel(), true)
		end)
		run(function(Servers, world)
			world.during_capture = function() error("private file") end
			helpers.assert_eq(Servers.rescan(yes), false)
			helpers.assert_eq(world.logged("error", "rescan raised"), 1)
			world.during_capture = nil
			helpers.assert_eq(Servers.cancel(), true)
			helpers.assert_eq(Servers.rescan(yes), true)
		end)
	end)

	helpers.it("healthy sweeps, cancellations and pauses report no error", function()
		run(function(Servers, world)
			world.sweep(Servers, { ["9001"] = models("m") }, nil, function() end)
			Servers.rescan(yes)
			world.scanned()
			world.pump()
			Servers.cancel()
			Servers.pause()
			Servers.resume()
			helpers.assert_eq(world.logged("error", ""), 0)
			helpers.assert_eq(world.logged("warn", ""), 0)
		end)
	end)

	helpers.it("a successor whose sweep was replaced is not sent when the old transport closes", function()
		run(function(Servers, world)
			local first = probe(Servers, world)
			Servers.rescan(yes)
			world.scanned({ beta = { running = false } })
			world.pump()
			Servers.rescan(yes)
			world.scanned({ alpha = { running = false }, beta = { running = false } })
			first.operation.settled = true
			first.operation.observer()
			helpers.assert_eq(#world.calls, 1, "the newest sweep found the server stopped")
		end)
	end)

	helpers.it("a transport without its capabilities is unavailable and stays owned", function()
		local builds = { function() error("constructor") end, function() return nil end }
		for _, name in ipairs({ "is_settled", "on_settled", "cancel" }) do
			builds[#builds + 1] = function(call) call.operation[name] = nil; return call.operation end
		end
		for index, build in ipairs(builds) do
			run(function(Servers, world)
				world.during_get = build
				probe(Servers, world)
				helpers.assert_eq(Servers.result("alpha").status, "unavailable", "case " .. index)
				helpers.assert_eq(world.logged("error", "retained an uncertain HTTP owner"), 1)
				helpers.assert_eq(world.logged("error", ""), 1, "one fault, one line")
				helpers.assert_eq(Servers.cancel(), false, "case " .. index)
				world.during_get = nil
				probe(Servers, world)
				helpers.assert_eq(#world.calls, 1, "no second request beside an uncertain one")
			end)
		end
	end)

	helpers.it("an unobservable or refused transport is unavailable, cancelled or simply closed", function()
		for index, observe in ipairs({ function() error("observer") end, function() return false end }) do
			run(function(Servers, world)
				world.during_get = function(call) call.operation.on_settled = observe; return call.operation end
				local call = probe(Servers, world)
				helpers.assert_eq(Servers.result("alpha").status, "unavailable", "case " .. index)
				helpers.assert_eq(call.operation.cancels, 1)
				helpers.assert_eq(world.logged("error", "could not observe"), 1)
				helpers.assert_eq(Servers.cancel(), false)
				call.operation.settled = true
				helpers.assert_eq(Servers.cancel(), true)
			end)
		end
		run(function(Servers, world)
			world.during_get = function(call)
				call.operation.started, call.operation.settled = false, true
				call.callback(models("never sent"))
				return call.operation
			end
			local call = probe(Servers, world)
			helpers.assert_eq(Servers.result("alpha").status, "unavailable")
			helpers.assert_eq(world.logged("error", "dispatch was refused"), 1)
			world.during_get = nil
			probe(Servers, world)
			helpers.assert_eq(#world.calls, 2)
			helpers.assert_eq(call.operation.cancels, 0, "a closed refusal holds nothing to cancel")
		end)
	end)

	helpers.it("an answer given before the transport is returned is replayed once it is owned", function()
		run(function(Servers, world)
			local before = {}
			world.during_get = function(call)
				call.callback(models("early"))
				before[1] = Servers.result("alpha") or "none"
				return call.operation
			end
			local call = probe(Servers, world)
			helpers.assert_eq(before, { "none" }, "not before the owner is known")
			helpers.assert_eq(world.logged("error", ""), 0)
			helpers.assert_eq(Servers.result("alpha").models, { "early" })
			helpers.assert_eq(Servers.cancel(), false, "its close is still awaited")
			call.operation.settled = true
			call.operation.observer()
			helpers.assert_eq(Servers.cancel(), true)
		end)
		run(function(Servers, world)
			local before = {}
			world.during_get = function(call)
				call.operation.on_settled = function(self, fn)
					call.callback(models("observing"))
					before[1] = Servers.result("alpha") or "none"
					self.observer = fn
					fn()
					return true
				end
				call.operation.settled = true
				return call.operation
			end
			probe(Servers, world)
			helpers.assert_eq(before, { "none" })
			helpers.assert_eq(Servers.result("alpha").models, { "observing" })
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("a new sweep waits for the old transport's close, then probes once", function()
		run(function(Servers, world)
			local first = probe(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
			world.scanned({ beta = { running = false } })
			world.pump()
			helpers.assert_eq(#world.calls, 1)
			helpers.assert_eq(first.operation.cancels, 1)
			first.operation.settled = true
			first.operation.observer()
			helpers.assert_eq(#world.calls, 2)
			first.operation.observer()
			helpers.assert_eq(#world.calls, 2, "the old close is spent")
			world.calls[2].finish(models("fresh"))
			helpers.assert_eq(done, { true })
			helpers.assert_eq(Servers.result("alpha").models, { "fresh" })
			helpers.assert_eq(Servers.cancel(), true)
		end)
		run(function(Servers, world)
			local first = probe(Servers, world)
			first.operation.settled = true
			probe(Servers, world)
			helpers.assert_eq(#world.calls, 2, "a transport already closed is replaced at once")
		end)
	end)

	helpers.it("a changed view cancels the probes of the old one and drops their successors", function()
		run(function(Servers, world)
			local first = probe(Servers, world)
			Servers.rescan(yes)
			world.scanned({ beta = { running = false } })
			world.pump()
			world.source = {}
			Servers.order()
			helpers.assert_eq(first.operation.cancels, 2)
			first.operation.settled = true
			first.operation.observer()
			helpers.assert_eq(#world.calls, 1)
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("a consent lost while the request was being built cancels it", function()
		run(function(Servers, world)
			world.during_get = function(call) world.refused = true; return call.operation end
			local call = probe(Servers, world, function() return not world.refused end)
			helpers.assert_eq(call.operation.cancels, 1)
		end)
		run(function(Servers, world)
			local call = probe(Servers, world)
			helpers.assert_eq(call.operation.cancels, 0)
		end)
	end)

	helpers.it("a transport that raises or answers no boolean about its close stays owned", function()
		for _, observe in ipairs({ function() error("lost") end, function() return 1 end }) do
			run(function(Servers, world)
				world.during_get = function(call) call.operation.is_settled = observe; return call.operation end
				probe(Servers, world).callback(models("m"))
				helpers.assert_eq(Servers.result("alpha").status, "up")
				helpers.assert_eq(Servers.cancel(), false)
			end)
		end
	end)

	helpers.it("cancel cannot be acknowledged from inside the answer it interrupts", function()
		run(function(Servers, world)
			local during
			local call = probe(Servers, world, yes, function() during = Servers.cancel() end)
			call.operation.settled = true
			call.callback(models("m"))
			helpers.assert_eq(during, false)
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)
end)

helpers.describe("Local server scan ownership", function()
	helpers.it("a missing owned scanner refuses the rescan", function()
		run(function(Servers, world)
			world.ports.scan_owned = nil
			helpers.assert_eq(Servers.rescan(yes), false)
			helpers.assert_eq(world.logged("error", "port scanning is unavailable"), 1)
			helpers.assert_eq(Servers.is_sweeping(), false)
		end)
	end)

	helpers.it("an uncertain scan is refused and blocks every later acknowledgement", function()
		local builds = { function() error("constructor") end, function() return nil end,
			function(scan) scan.operation.cancel = nil; return scan.operation end,
			function(scan) scan.operation.is_settled = nil; return scan.operation end }
		for index, build in ipairs(builds) do
			run(function(Servers, world)
				world.during_scan = build
				helpers.assert_eq(Servers.rescan(yes), false, "case " .. index)
				helpers.assert_eq(world.logged("error", "port scan could not start"), 1)
				world.during_scan = nil
				helpers.assert_eq(Servers.rescan(yes), false, "nobody waits for a scan that may never answer")
				helpers.assert_eq(Servers.cancel(), false)
				helpers.assert_eq(Servers.rescan(yes), false, "case " .. index)
				helpers.assert_eq(#world.scans, 1)
			end)
		end
	end)

	helpers.it("a scan that failed cleanly answers its callers and lets the next one run", function()
		run(function(Servers, world)
			local done = {}
			world.during_scan = function(scan) scan.operation.failed, scan.operation.settled = true, true; return scan.operation end
			helpers.assert_eq(Servers.rescan(yes, function(changed) done[#done + 1] = changed end), false)
			helpers.assert_eq(done, { false })
			helpers.assert_eq(world.scans[1].admission(), false, "a failed scan reads nothing more")
			helpers.assert_eq(world.logged("error", "port scan could not start"), 1)
			helpers.assert_eq(Servers.is_sweeping(), false)
			world.during_scan = nil
			helpers.assert_eq(Servers.rescan(yes), true)
			helpers.assert_eq(#world.scans, 2)
			world.scans[2].operation.failed = true
			helpers.assert_eq(Servers.rescan(yes), false, "its failure is known but its children still close")
			world.scans[2].operation.settled = true
			helpers.assert_eq(Servers.rescan(yes), true)
			helpers.assert_eq(#world.scans, 3)
		end)
	end)

	helpers.it("a cancelled scan is asked to stop, answers false and publishes nothing", function()
		run(function(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
			local scan = world.scans[1]
			helpers.assert_eq(Servers.cancel(), false)
			helpers.assert_eq(scan.operation.cancels, 1)
			helpers.assert_eq(scan.admission(), false)
			helpers.assert_eq(done, {})
			helpers.assert_eq(Servers.rescan(yes), false, "the cancelled scan still closes")
			scan.on_done({ alpha = { running = true } })
			helpers.assert_eq(done, { false })
			helpers.assert_nil(Servers.port_scan("alpha"), "its reading is dropped")
			scan.on_done({ alpha = { running = true } })
			helpers.assert_eq(done, { false }, "one answer")
			scan.operation.settled = true
			helpers.assert_eq(Servers.cancel(), true)
			helpers.assert_eq(done, { false })
			helpers.assert_eq(Servers.rescan(yes), true)
		end)
		run(function(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
			world.scans[1].operation.settled = true
			helpers.assert_eq(Servers.cancel(), true, "a scan already closed is retired at once")
			helpers.assert_eq(done, { false })
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("a cancel inside the scan's constructor stops the scan it returns", function()
		run(function(Servers, world)
			local during
			world.during_scan = function(scan) during = Servers.cancel(); return scan.operation end
			helpers.assert_eq(Servers.rescan(yes), false)
			helpers.assert_eq(during, false)
			helpers.assert_eq(world.scans[1].operation.cancels, 1)
			world.scans[1].operation.settled = true
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("a scan whose close raises or answers no boolean stays owned", function()
		for _, observe in ipairs({ function() error("lost") end, function() return 1 end }) do
			run(function(Servers, world)
				world.during_scan = function(scan) scan.operation.is_settled = observe; return scan.operation end
				Servers.rescan(yes)
				world.scans[1].on_done({ alpha = { running = false }, beta = { running = false } })
				helpers.assert_eq(Servers.is_sweeping(), false)
				helpers.assert_eq(Servers.cancel(), false)
			end)
		end
	end)

	helpers.it("a source lost during the scan probes nothing and answers its callers", function()
		run(function(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
			world.source = nil
			world.scanned()
			world.pump()
			helpers.assert_eq(#world.calls, 0)
			helpers.assert_eq(done, { false })
			helpers.assert_eq(world.logged("warn", "not admitted after its port scan"), 1)
		end)
	end)

	helpers.it("a raising caller is reported and the others are still told", function()
		run(function(Servers, world)
			local told = 0
			Servers.rescan(yes, function() error("page closed") end)
			Servers.rescan(yes, function() told = told + 1 end)
			world.scanned({ alpha = { running = false }, beta = { running = false } })
			helpers.assert_eq(told, 1)
			helpers.assert_eq(world.logged("error", "rescan callback raised"), 1)
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("a second cancel or a pause inside a cancellation is refused", function()
		run(function(Servers, world)
			local nested = {}
			world.during_scan = function(scan)
				scan.operation.cancel = function()
					nested[#nested + 1] = Servers.cancel()
					nested[#nested + 1] = Servers.pause()
					return true
				end
				return scan.operation
			end
			Servers.rescan(yes)
			Servers.cancel()
			helpers.assert_eq(nested, { false, false })
			helpers.assert_eq(Servers.is_paused(), false)
			nested = {}
			world.scans[1].operation.cancel = nil
			Servers.pause()
			helpers.assert_eq(nested, { false, false })
			helpers.assert_eq(Servers.is_paused(), true)
		end)
	end)
end)

helpers.describe("Local server rows and pauses", function()
	helpers.it("each row states its address, port and the exact reason it lists no model", function()
		run(function(Servers, world)
			helpers.assert_eq(Servers.views(), {
				{ id = "alpha", display_name = "Alpha", base_url = ALPHA, port = 9001, reason = "not_swept" },
				{ id = "beta", display_name = "Beta", base_url = BETA, port = 9002, reason = "not_swept" },
			})
			world.sweep(Servers, { ["9001"] = models("m1", "m2") }, { beta = { running = false } })
			local views = Servers.views()
			helpers.assert_eq(views[1], { id = "alpha", display_name = "Alpha", base_url = ALPHA, port = 9001,
				port_source = "default", status = "up", models = { "m1", "m2" } })
			helpers.assert_eq(views[2], { id = "beta", display_name = "Beta", base_url = BETA, port = 9002,
				reason = "not_running" })
			views[1].models[1] = "changed"
			helpers.assert_eq(Servers.result("alpha").models[1], "m1", "the row's list is a copy")
			world.sweep(Servers, { ["9001"] = NEEDS_KEY, ["9002"] = { ok = false, status = 0, body = "", probe_error = true } })
			views = Servers.views()
			helpers.assert_eq({ views[1].status, views[1].reason }, { "needs_key", "needs_key" })
			helpers.assert_eq({ views[2].status, views[2].reason }, { "unavailable", "unavailable" })
			world.sweep(Servers, {})
			views = Servers.views()
			helpers.assert_eq({ views[1].status, views[1].reason }, { "down", "no_answer" })
			helpers.assert_nil(views[1].models)
		end)
	end)

	helpers.it("a stopped server at the user's own address and a configured row still show their verdict", function()
		run(function(Servers, world)
			world.entries = { entry({ base_url = "http://10.0.0.2/v1" }),
				entry({ id = "own", provider = "openai", base_url = "http://[::1]:7777/v1" }) }
			world.sweep(Servers, { ["7777"] = models("own") }, { alpha = { running = false }, beta = { running = false } })
			local views = Servers.views()
			helpers.assert_eq(#views, 3)
			helpers.assert_eq(views[1].reason, "no_answer")
			helpers.assert_eq(views[1].port_source, "user")
			helpers.assert_nil(views[1].port, "an address without a port")
			helpers.assert_eq(views[3].status, "up")
			helpers.assert_eq(views[3].display_name, "OpenAI-like")
		end)
	end)

	helpers.it("a pause keeps the verdicts with their age and the resume restores them", function()
		run(function(Servers, world)
			world.sweep(Servers, { ["9001"] = models("m") })
			helpers.assert_eq(Servers.resume(), false, "nothing was paused")
			helpers.assert_eq(world.logged("info", "resumed"), 0)
			helpers.assert_eq(Servers.pause(), true)
			helpers.assert_eq(world.logged("info", "paused"), 1)
			helpers.assert_eq(Servers.pause(), true)
			helpers.assert_eq(world.logged("info", "paused"), 1, "one pause, one line")
			helpers.assert_eq(Servers.is_paused(), true)
			helpers.assert_eq(Servers.is_held(), false)
			helpers.assert_eq(Servers.result("alpha").status, "up")
			helpers.assert_eq(Servers.resume(), true)
			helpers.assert_eq(world.logged("info", "resumed"), 1)
			helpers.assert_eq(Servers.is_paused(), false)
			helpers.assert_eq(Servers.is_stale(), false, "the age did not grow")
		end)
	end)

	helpers.it("a pause during a port scan holds the verdicts until the next sweep", function()
		run(function(Servers, world)
			world.sweep(Servers, { ["9001"] = models("m") })
			Servers.rescan(yes)
			helpers.assert_eq(Servers.pause(), false, "the scan still closes")
			helpers.assert_eq(Servers.is_held(), true)
			world.scans[2].operation.settled = true
			helpers.assert_eq(Servers.pause(), true)
			helpers.assert_eq(Servers.result("alpha").status, "up")
			Servers.resume()
			helpers.assert_eq(Servers.is_held(), false)
			helpers.assert_eq(Servers.is_stale(), true)
		end)
	end)

	helpers.it("a cancel drops queued probes and outdates the verdicts", function()
		run(function(Servers, world)
			world.sweep(Servers, { ["9001"] = models("m") })
			Servers.rescan(yes)
			world.scanned()
			helpers.assert_eq(Servers.cancel(), true)
			world.pump()
			helpers.assert_eq(#world.calls, 2, "only the first sweep's probes")
			helpers.assert_eq(Servers.is_stale(), true)
			helpers.assert_eq(Servers.is_sweeping(), false)
		end)
	end)
end)
