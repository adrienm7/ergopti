--- tests/unit/ai/engine/remote/late/test_remote_late_local_detection.lua

--- ==============================================================================
--- MODULE: Remote API Local Server Detection And Views
--- DESCRIPTION:
--- Where each local server is looked for, which are probed after a port scan,
--- what the menu and the model selector read about them, and how a pause or a
--- removed entry retires their probes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local lmstudio, compat = Fixture.lmstudio, Fixture.compat

--- Loads a backend whose port scan the test answers.
local function world_of(...)
	local w = Fixture.new()
	w.api.set_entries({ ... })
	w.scans = {}
	w.api._scan_ports = function(entries, on_done)
		w.scans[#w.scans + 1] = { entries = entries, done = on_done }
		return true
	end
	return w
end

--- Answers a scan: every catalogue server is stopped but the ones given.
local function answer_scan(w, running)
	local results = {}
	for _, id in ipairs(w.servers.ORDER) do
		results[id] = { id = id, running = false, pids = {}, base_url = w.servers.SERVERS[id].base_url, detail = "no process" }
	end
	for id, scan in pairs(running or {}) do
		results[id] = { id = id, running = true, pids = { 1 }, base_url = scan.base_url, source = scan.source, api_key = scan.api_key }
	end
	w.scans[#w.scans].done(results)
end

local LISTENING = { lmstudio = { base_url = "http://127.0.0.1:4242/v1", source = "listening" } }

--- Finds one server's view.
local function view_of(w, id)
	for _, view in ipairs(w.api.local_server_views()) do if view.id == id then return view end end
	return nil
end

helpers.describe("local server detection", function()

	helpers.it("scans every described server, then probes the running ones and reports once", function()
		local w = world_of()
		local calls, on_done = Fixture.recorder()
		helpers.assert_eq(w.api.detect_local_servers(on_done), true)
		helpers.assert_eq(#w.scans, 1)
		helpers.assert_eq(#w.scans[1].entries, #w.servers.ORDER)
		local first = w.scans[1].entries[1]
		helpers.assert_eq(first.id, w.servers.ORDER[1])
		helpers.assert_eq(first.descriptor, w.servers.DISCOVERY[first.id])
		helpers.assert_eq(first.base_url, w.servers.SERVERS[first.id].base_url)
		helpers.assert_eq(w.servers.is_sweeping(), true, "the menu shows the search during the scan")
		helpers.assert_eq(#w.sent, 0)
		answer_scan(w, LISTENING)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:4242/v1/models")
		w.assert_logged("debug", "Local server 'lmstudio' probed at http://127.0.0.1:4242/v1 (port from listening).")
		w.assert_logged("debug", "Local server 'jan' is not probed: no process.")
		helpers.assert_eq(#calls, 0)
		w.sent[1].answer(Fixture.models_answer("m"))
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(calls[1][1], true)
		helpers.assert_eq(w.servers.is_sweeping(), false)
		-- An unchanged second search says so
		w.api.detect_local_servers(on_done)
		helpers.assert_eq(#w.scans, 2)
		answer_scan(w, LISTENING)
		w.sent[2].answer(Fixture.models_answer("m"))
		helpers.assert_eq(calls[2][1], false)
	end)

	helpers.it("probes an address the user set even when no process was found", function()
		local w = world_of(lmstudio())
		w.api.detect_local_servers()
		answer_scan(w)
		helpers.assert_eq(#w.sent, 1)
		w.assert_logged("debug", "Local server 'lmstudio' probed at http://127.0.0.1:9999/v1 (address set by the user).")
	end)

	helpers.it("probes a configured entry beside the catalogue", function()
		local w = world_of(compat())
		w.api.detect_local_servers()
		answer_scan(w)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:5555/v1/models")
	end)

	helpers.it("lists a configured entry during the scan, and probes one added meanwhile", function()
		local w = world_of(compat())
		w.api.detect_local_servers()
		helpers.assert_true(view_of(w, "configured:g1") ~= nil)
		w.api.set_entries({ compat({ id = "g2", base_url = "http://127.0.0.1:6666/v1" }) })
		answer_scan(w)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:6666/v1/models")
	end)

	helpers.it("joins the running scan", function()
		local w = world_of()
		local first, on_first = Fixture.recorder()
		local second, on_second = Fixture.recorder()
		w.api.detect_local_servers(on_first)
		helpers.assert_eq(w.api.detect_local_servers(on_second), true)
		helpers.assert_eq(w.api.detect_local_servers(), true)
		helpers.assert_eq(#w.scans, 1)
		answer_scan(w)
		helpers.assert_eq(#first, 1)
		helpers.assert_eq(#second, 1)
	end)
end)

helpers.describe("local server detection (part 2)", function()

	helpers.it("contains a callback that raises", function()
		local w = world_of()
		local second, on_second = Fixture.recorder()
		w.api.detect_local_servers(function() error("observer broke") end)
		w.api.detect_local_servers(on_second)
		answer_scan(w)
		helpers.assert_eq(w.logged("error", "Local server detection callback raised: "), 1)
		helpers.assert_eq(w.logged("error", "observer broke"), 1)
		helpers.assert_eq(#second, 1)
	end)

	helpers.it("never scans or probes a server without a descriptor", function()
		local w = world_of()
		w.servers.DISCOVERY.jan = nil
		w.api.detect_local_servers()
		helpers.assert_eq(#w.scans[1].entries, #w.servers.ORDER - 1)
		for _, entry in ipairs(w.scans[1].entries) do helpers.assert_true(entry.id ~= "jan") end
		w.scans[1].done({})
		local scan = w.servers.port_scan("jan")
		helpers.assert_eq(scan.running, false)
		helpers.assert_eq(#scan.pids, 0)
		helpers.assert_eq(scan.base_url, w.servers.SERVERS.jan.base_url)
		helpers.assert_eq(scan.detail, "no discovery descriptor in local_servers.json")
		for _, request in ipairs(w.sent) do
			helpers.assert_nil(request.url:find(":1337", 1, true), "the undescribed server is not probed")
		end
	end)

	helpers.it("requires a callable callback", function()
		local w = world_of()
		Fixture.assert_raises(function() w.api.detect_local_servers(true) end, "api_remote.detect_local_servers: on_done must be a function")
		helpers.assert_eq(#w.scans, 0)
	end)

	helpers.it("reports a scan that could not start, and can search again", function()
		local w = world_of()
		local scan = w.api._scan_ports
		w.api._scan_ports = function() error("no task") end
		helpers.assert_eq(w.api.detect_local_servers(), false)
		helpers.assert_eq(w.logged("error", "The local server port scan could not start: "), 1)
		helpers.assert_eq(w.servers.is_sweeping(), false)
		w.api._scan_ports = scan
		helpers.assert_eq(w.api.detect_local_servers(), true)
		helpers.assert_eq(#w.scans, 1)
	end)

	helpers.it("reports a sweep that was refused", function()
		local w = world_of()
		local calls, on_done = Fixture.recorder()
		w.api.detect_local_servers(on_done)
		w.servers.sweep = function() return false end
		answer_scan(w)
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(calls[1][1], false)
		w.assert_logged("error", "The local server sweep was refused after its port scan.")
	end)

	helpers.it("runs the port scanner of the local server ports", function()
		local w = Fixture.new()
		local asked
		require("ai.engine.local_servers.ports").scan = function(entries, on_done)
			asked = { entries = entries, on_done = on_done }
			return "started"
		end
		local entries, on_done = {}, function() end
		helpers.assert_eq(w.api._scan_ports(entries, on_done), "started")
		helpers.assert_eq(asked.entries, entries)
		helpers.assert_eq(asked.on_done, on_done)
	end)
end)

helpers.describe("local server detection: pause", function()

	helpers.it("refuses a search during the pause and accepts it after", function()
		local w = world_of()
		helpers.assert_eq(w.api.pause_local_discovery(), true)
		helpers.assert_eq(w.api.detect_local_servers(), false)
		helpers.assert_eq(#w.scans, 0)
		w.assert_logged("info", "Local server detection refused: ")
		helpers.assert_eq(w.api.resume_local_discovery(), true)
		helpers.assert_eq(w.api.detect_local_servers(), true)
	end)

	helpers.it("drops the sweep of a scan the pause overtook", function()
		local w = world_of()
		local calls, on_done = Fixture.recorder()
		w.api.detect_local_servers(on_done)
		w.api.pause_local_discovery()
		answer_scan(w, LISTENING)
		helpers.assert_eq(#w.sent, 0)
		helpers.assert_eq(#calls, 0)
		w.assert_logged("info", "Local server sweep dropped after its port scan: ")
	end)

	helpers.it("cancels each probe in flight, and logs a cancellation that raises", function()
		local w = world_of(lmstudio())
		w.api.detect_local_servers()
		answer_scan(w)
		local client = w.clients.late8
		helpers.assert_eq(w.api.pause_local_discovery(), true)
		helpers.assert_eq(client.cancels, 1)
		helpers.assert_eq(w.logged("error", ""), 0)
		client.cancel_raise = "native gone"
		helpers.assert_eq(w.api.pause_local_discovery(), true)
		helpers.assert_eq(w.logged("error", "Local server 'lmstudio' probe cancellation raised at the pause: native gone"), 1)
	end)
end)

helpers.describe("local server views", function()

	helpers.it("shows where each server was looked for and what it answered", function()
		local w = world_of()
		helpers.assert_eq(#w.api.local_server_views(), #w.servers.ORDER)
		local view = view_of(w, "lmstudio")
		helpers.assert_eq(view.display_name, "LM Studio")
		helpers.assert_eq(view.base_url, "http://127.0.0.1:1234/v1")
		helpers.assert_eq(view.port, 1234)
		helpers.assert_nil(view.port_source)
		helpers.assert_eq(view.reason, "not_swept")
		helpers.assert_nil(view.status)

		w.api.detect_local_servers()
		answer_scan(w, LISTENING)
		w.sent[1].answer(Fixture.models_answer("b", "a"))
		view = view_of(w, "lmstudio")
		helpers.assert_eq(view.port, 4242)
		helpers.assert_eq(view.port_source, "listening")
		helpers.assert_eq(view.status, "up")
		helpers.assert_eq(table.concat(view.models, ","), "b,a")
		helpers.assert_nil(view.reason)
		view.models[1] = "changed"
		helpers.assert_eq(view_of(w, "lmstudio").models[1], "b", "a view is a copy of the verdict")

		local stopped = view_of(w, "jan")
		helpers.assert_eq(stopped.reason, "not_running")
		helpers.assert_nil(stopped.status)
		helpers.assert_nil(stopped.models)
	end)

	helpers.it("names why a probed server is not up", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 401 }, status = "needs_key", reason = "needs_key" },
			{ response = { ok = false, status = 0 }, status = "down", reason = "no_answer" },
			{ response = { ok = false, status = 0, error_kind = "native_dispatch" }, status = "unavailable", reason = "unavailable" },
		}) do
			local w = world_of(lmstudio())
			w.api.detect_local_servers()
			answer_scan(w)
			w.sent[1].answer(case.response)
			local view = view_of(w, "lmstudio")
			helpers.assert_eq(view.status, case.status)
			helpers.assert_eq(view.reason, case.reason)
			helpers.assert_eq(view.port_source, "user")
			helpers.assert_nil(view.models)
		end
	end)

	helpers.it("lists a configured entry under its provider's name, without a scan of its own", function()
		local w = world_of(compat())
		helpers.assert_nil(view_of(w, "configured:g1"), "the views follow the last refresh")
		helpers.assert_eq(w.api.refresh_local_server_views(), true)
		helpers.assert_eq(w.api.refresh_local_server_views(), false)
		local view = view_of(w, "configured:g1")
		helpers.assert_eq(view.display_name, w.api.PROVIDERS.openai_compat.label)
		helpers.assert_eq(view.port, 5555)
		helpers.assert_eq(view.port_source, "user")
		helpers.assert_eq(view.reason, "not_swept")
		-- Its entry is gone before the views are refreshed
		w.api.set_entries({})
		helpers.assert_nil(view_of(w, "configured:g1"))
	end)

	helpers.it("shows the name of the server that answered at a shared address", function()
		local w = world_of()
		w.servers.result = function(id) return id == "omlx" and { status = "up", models = {}, server = "vllm" } or nil end
		helpers.assert_eq(view_of(w, "omlx").display_name, "vLLM")
		helpers.assert_eq(view_of(w, "vllm").reason, "not_swept")
	end)
end)

helpers.describe("local server views (part 2)", function()

	helpers.it("shows no port for an address that names none", function()
		local w = world_of(lmstudio({ base_url = "http://localhost/v1" }))
		helpers.assert_nil(view_of(w, "lmstudio").port)
	end)
end)

--- Probes the configured entry once, so that its client exists.
--- @return table world, table client
local function probed(...)
	local w = world_of(compat(), ...)
	w.api.detect_local_servers()
	answer_scan(w)
	local client = w.clients.late8
	helpers.assert_eq(w.sent[1].client, "late8")
	w.sent[1].answer(Fixture.models_answer("m"))
	return w, client
end

--- Probes the entry again and returns the client that sent it.
local function next_sender(w)
	w.api.set_entries({ compat() })
	w.api.detect_local_servers()
	answer_scan(w)
	return w.sent[#w.sent].client
end

local function remove(w)
	w.api.set_entries({})
	w.api.refresh_local_server_views()
end

helpers.describe("local server views: a removed entry's probe client", function()

	helpers.it("is released once settled, so a new entry gets its own", function()
		local w, client = probed()
		remove(w)
		helpers.assert_eq(client.cancels, 1)
		helpers.assert_eq(next_sender(w), "late9")
		helpers.assert_eq(w.logged("error", ""), 0)
	end)

	helpers.it("is released at once when it is settled, whatever its observers do", function()
		local w, client = probed()
		client.onSettled = function() return false end
		remove(w)
		helpers.assert_eq(w.logged("error", ""), 0)
		helpers.assert_eq(next_sender(w), "late9")
	end)

	helpers.it("stays while its entry is listed, and a catalogue server's always stays", function()
		local w, client = probed()
		w.api.refresh_local_server_views()
		helpers.assert_eq(client.cancels, 0)
		local server = world_of(lmstudio())
		server.api.detect_local_servers()
		answer_scan(server)
		remove(server)
		helpers.assert_eq(server.clients.late8.cancels, 0)
	end)

	helpers.it("is kept until its native request settles", function()
		local w, client = probed()
		client.settled = false
		remove(w)
		helpers.assert_eq(client.cancels, 1)
		helpers.assert_eq(#client.observers, 1)
		w.api.refresh_local_server_views()
		helpers.assert_eq(client.cancels, 1, "one retirement at a time")
		helpers.assert_eq(#client.observers, 1)
		client.settled = true
		client.observers[1]()
		helpers.assert_eq(next_sender(w), "late9")
	end)

	helpers.it("is kept when its entry came back, or when the settlement was false", function()
		local w, client = probed()
		client.settled = false
		remove(w)
		w.api.set_entries({ compat() })
		w.api.refresh_local_server_views()
		client.settled = true
		client.observers[1]()
		helpers.assert_eq(next_sender(w), "late8")

		local early, owner = probed()
		owner.settled = false
		remove(early)
		owner.observers[1]()
		early.api.refresh_local_server_views()
		helpers.assert_eq(owner.cancels, 2, "a false settlement is retried")
		owner.settled = true
		helpers.assert_eq(next_sender(early), "late8")
	end)
end)

helpers.describe("local server views: a removed entry's probe client (part 2)", function()

	helpers.it("logs a retirement it cannot observe, and retries it", function()
		for _, break_client in ipairs({
			function(client) client.onSettled = function() return false end end,
			function(client) client.cancel_raise = "native gone" end,
		}) do
			local w, client = probed()
			client.settled = false
			break_client(client)
			remove(w)
			w.assert_logged("error", "Removed local discovery HTTP owner retained unresolved native cleanup.")
			w.api.refresh_local_server_views()
			helpers.assert_eq(client.cancels, 2)
		end
	end)
end)
