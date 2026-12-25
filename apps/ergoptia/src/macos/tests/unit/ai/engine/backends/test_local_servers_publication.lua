--- tests/unit/ai/engine/backends/test_local_servers_publication.lua

--- ==============================================================================
--- MODULE: Local Servers Publication Tests
--- DESCRIPTION:
--- The stateful side of ai/engine/local_servers/local_servers.lua: the sweep's
--- log line, pause and resume, the port scans, the pending address and key, the
--- configured view and the failure reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.local_servers_fixture")

local ALPHA = "http://127.0.0.1:8001/v1"
local BETA = "http://127.0.0.1:8002/v1"
local DOWN = { ok = false, status = 0 }
local NEEDS_KEY = { ok = false, status = 401 }

local function run(scenario) Fixture.run({}, scenario) end

local function swept_line(world)
	for index = #world.logs, 1, -1 do
		if world.logs[index].text:find("Local servers swept", 1, true) then return world.logs[index].text end
	end
end

helpers.describe("Local server sweep report", function()
	helpers.it("says that none answers", function()
		run(function(Servers, world)
			Fixture.sweep(Servers, { alpha = { ALPHA, DOWN }, beta = { BETA, DOWN } })
			helpers.assert_eq(swept_line(world), "Local servers swept: none answers.")
		end)
	end)

	helpers.it("names each answering server, its address and where its port came from", function()
		run(function(Servers, world)
			Servers.set_port_scans({ alpha = { source = "config", base_url = ALPHA },
				beta = { source = "cli", base_url = "http://127.0.0.1:9999/v1" } })
			Fixture.sweep(Servers, { alpha = { ALPHA, Fixture.listing("m") }, beta = { BETA, NEEDS_KEY } })
			helpers.assert_eq(swept_line(world), "Local servers swept: alpha=up at " .. ALPHA
				.. " (port from config), beta=needs_key at " .. BETA .. ".")
		end)
		run(function(Servers, world)
			Servers.set_port_scans({ alpha = { base_url = ALPHA } })
			Fixture.sweep(Servers, { alpha = { ALPHA, Fixture.listing("m") } })
			helpers.assert_eq(swept_line(world), "Local servers swept: alpha=up at " .. ALPHA .. ".")
		end)
	end)

	helpers.it("names the server answering a shared address and the row it hides", function()
		local catalogue = Fixture.catalogue()
		catalogue.servers.beta = Fixture.row(ALPHA, { fingerprint = { model_field = "owned_by", equals = "beta" } })
		Fixture.run({ catalogue = catalogue }, function(Servers, world)
			Fixture.sweep(Servers, { alpha = { ALPHA, Fixture.listing("m") }, beta = { ALPHA, Fixture.listing("m") } })
			helpers.assert_eq(swept_line(world), "Local servers swept: alpha=up at " .. ALPHA
				.. ", beta at " .. ALPHA .. " answers as alpha.")
		end)
		Fixture.run({ catalogue = catalogue }, function(Servers, world)
			local answer = Fixture.listing("m", { owned_by = "beta" })
			Fixture.sweep(Servers, { alpha = { ALPHA, answer }, beta = { ALPHA, answer } })
			helpers.assert_contains(swept_line(world), "answers as beta")
		end)
	end)

	helpers.it("warns for a server that could not be probed and logs a raising callback", function()
		run(function(Servers, world)
			Servers.sweep({ { id = "alpha", base_url = ALPHA } }, function() error("socket refused") end,
				function() error("menu gone") end)
			helpers.assert_eq(world.logged("warn", "Local server 'alpha' was not probed"), 1)
			helpers.assert_eq(world.logged("warn", "socket refused"), 1)
			helpers.assert_eq(world.logged("error", "Local server sweep observer callback raised"), 1)
			helpers.assert_eq(world.logged("error", "menu gone"), 1)
		end)
	end)

	helpers.it("goes stale at the shared detection age", function()
		run(function(Servers, world)
			local age = require("core.timing.engine.timings").sec("llm", "local_server_detection_max_age_ms")
			Fixture.sweep(Servers, { alpha = { ALPHA, DOWN } })
			world.now = world.now + age - 0.001
			helpers.assert_eq(Servers.is_stale(), false)
			world.now = world.now + 0.001
			helpers.assert_eq(Servers.is_stale(), true)
		end)
	end)
end)

helpers.describe("Local server discovery pause", function()
	helpers.it("logs a pause and a resume once each", function()
		run(function(Servers, world)
			helpers.assert_eq(Servers.resume(), false)
			helpers.assert_eq(Servers.pause(), true)
			helpers.assert_eq(Servers.pause(), false)
			helpers.assert_eq(Servers.is_paused(), true)
			helpers.assert_eq(Servers.is_held(), false)
			helpers.assert_eq(Servers.resume(), true)
			helpers.assert_eq(Servers.resume(), false)
			helpers.assert_eq(Servers.is_paused(), false)
			helpers.assert_eq(world.logged("info", "discovery paused"), 1)
			helpers.assert_eq(world.logged("info", "discovery resumed"), 1)
		end)
	end)

	helpers.it("holds the verdicts when the pause cuts the port scan short", function()
		run(function(Servers)
			helpers.assert_eq(Servers.is_sweeping(), false)
			Servers.set_scanning(true)
			helpers.assert_eq(Servers.is_sweeping(), true)
			Servers.pause()
			helpers.assert_eq(Servers.is_held(), true)
			Servers.set_scanning(false)
			helpers.assert_eq(Servers.is_sweeping(), false)
		end)
	end)

	helpers.it("reports a probe in flight as sweeping", function()
		run(function(Servers)
			Servers.sweep({ { id = "alpha", base_url = ALPHA } }, function() return true end)
			helpers.assert_eq(Servers.is_sweeping(), true)
		end)
	end)

	helpers.it("requires a boolean scanning state", function()
		run(function(Servers)
			for _, value in ipairs({ "yes", 1 }) do
				helpers.assert_eq(pcall(Servers.set_scanning, value), false)
			end
			helpers.assert_eq(pcall(Servers.set_scanning), false)
		end)
	end)
end)

helpers.describe("Local server port scans", function()
	helpers.it("hands out copies, nothing before a scan", function()
		run(function(Servers)
			helpers.assert_nil(Servers.port_scan("alpha"))
			helpers.assert_eq(Servers.port_scans(), {})
			Servers.set_port_scans({ alpha = { running = true, pids = { 7 }, base_url = ALPHA, api_key = "k" } })
			local scan = Servers.port_scan("alpha")
			helpers.assert_eq(scan.api_key, "k")
			scan.base_url, scan.pids[1] = "changed", 8
			helpers.assert_eq(Servers.port_scan("alpha").base_url, ALPHA)
			helpers.assert_eq(Servers.port_scans().alpha.pids, { 7 })
			local ok, err = pcall(Servers.set_port_scans, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "results are required")
		end)
	end)

	helpers.it("gives a keyless loopback request the key its server's settings hold", function()
		run(function(Servers)
			Servers.set_port_scans({ alpha = { running = true, pids = {}, base_url = ALPHA, port = 8001, api_key = "k" } })
			helpers.assert_eq(Servers.discovered_key("alpha", ALPHA), "k")
			helpers.assert_eq(Servers.discovered_key("alpha", "http://example.org:8001/v1"), "")
		end)
	end)
end)

helpers.describe("Local server pending settings and view", function()
	helpers.it("merges an address and a key until the entry holds them", function()
		run(function(Servers)
			helpers.assert_eq(Servers.pending("alpha"), {})
			Servers.set_pending("alpha", { base_url = BETA })
			Servers.set_pending("alpha", { token = "t", model = "ignored" })
			helpers.assert_eq(Servers.pending("alpha"), { base_url = BETA, token = "t" })
			Servers.clear_pending("alpha")
			helpers.assert_eq(Servers.pending("alpha"), {})
		end)
	end)

	for _, case in ipairs({ { "an unknown server", "gamma", {} }, { "no fields", "alpha", "text" } }) do
		helpers.it("refuses pending settings for " .. case[1], function()
			run(function(Servers)
				local ok, err = pcall(Servers.set_pending, case[2], case[3])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "a server id and fields are required")
			end)
		end)
	end

	helpers.it("appends configured endpoints to the view and keeps the catalogue", function()
		run(function(Servers)
			local custom = { base_url = BETA }
			helpers.assert_eq(Servers.configure_views({ "mine" }, { mine = custom }, 0), true)
			helpers.assert_eq(Servers.view_order(), { "alpha", "beta", "mine" })
			helpers.assert_eq(Servers.view_servers().mine, custom)
			helpers.assert_eq(Servers.view_servers().alpha, Servers.SERVERS.alpha)
			helpers.assert_eq(Servers.ORDER, { "alpha", "beta" })
			helpers.assert_nil(Servers.SERVERS.mine)
		end)
	end)

	helpers.it("renews the view only for a new source or a changed pending setting", function()
		run(function(Servers)
			local function configure(generation) return Servers.configure_views({}, {}, generation) end
			configure(1)
			helpers.assert_eq(configure(1), false)
			helpers.assert_eq(configure(2), true, "a new entry identity")
			Servers.set_pending("alpha", { token = "t" })
			helpers.assert_eq(configure(2), true, "a typed key")
			helpers.assert_eq(configure(2), false)
			Servers.set_pending("alpha", { token = "t" })
			helpers.assert_eq(configure(2), false, "the same key again changes nothing")
			Servers.clear_pending("beta")
			helpers.assert_eq(configure(2), false, "nothing waited for beta")
			Servers.clear_pending("alpha")
			helpers.assert_eq(configure(2), true)
		end)
	end)

	for _, case in ipairs({
		{ "without a source identity", { {}, {}, nil }, "source identity is required" },
		{ "with a member without descriptor", { { "mine" }, {}, 1 }, "membership is invalid" },
		{ "shadowing a catalogue server", { { "alpha" }, { alpha = {} }, 1 }, "membership is invalid" },
	}) do
		helpers.it("refuses a view " .. case[1], function()
			run(function(Servers)
				local ok, err = pcall(Servers.configure_views, case[2][1], case[2][2], case[2][3])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), case[3])
				helpers.assert_eq(Servers.view_order(), { "alpha", "beta" })
			end)
		end)
	end
end)

helpers.describe("Local server failure reports", function()
	--- Registers a recording handler.
	local function handled(Servers)
		local calls = {}
		Servers.set_failure_handler(function(id, kind, detail) calls[#calls + 1] = { id, kind, detail } end)
		return calls
	end

	helpers.it("reports each kind once until the server answers again", function()
		run(function(Servers, world)
			local calls = handled(Servers)
			helpers.assert_eq(Servers.report_failure("alpha", "404", "gone", "m"), "model_missing")
			helpers.assert_eq(calls[1], { "alpha", "model_missing", { status = 404, message = "gone", model = "m" } })
			helpers.assert_eq(world.logged("warn", "'alpha' request failed: model_missing (HTTP 404)"), 1)
			helpers.assert_eq(Servers.report_failure("alpha", 404), "model_missing")
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(world.logged("warn", "request failed"), 1)
			Servers.report_failure("alpha", nil)
			helpers.assert_eq(calls[2][2], "not_running")
			helpers.assert_eq(calls[2][3].status, 0)
			Servers.report_success("alpha")
			Servers.report_failure("alpha", nil)
			helpers.assert_eq(#calls, 3)
		end)
	end)

	helpers.it("reports again after a sweep finds the server up, not one that only wants a key", function()
		run(function(Servers)
			local calls = handled(Servers)
			Servers.report_failure("alpha", 401)
			Fixture.sweep(Servers, { alpha = { ALPHA, NEEDS_KEY } })
			Servers.report_failure("alpha", 401)
			helpers.assert_eq(#calls, 1)
			Fixture.sweep(Servers, { alpha = { ALPHA, Fixture.listing("m") } })
			Servers.report_failure("alpha", 401)
			helpers.assert_eq(#calls, 2)
		end)
	end)

	helpers.it("ignores an unknown server and a failure the user cannot fix", function()
		run(function(Servers, world)
			local calls = handled(Servers)
			helpers.assert_nil(Servers.report_failure("gamma", 0))
			helpers.assert_nil(Servers.report_failure("alpha", 500))
			helpers.assert_eq(#calls, 0)
			helpers.assert_eq(world.logged("warn", "request failed"), 0)
		end)
	end)

	helpers.it("keeps a failure unreported until the menu registers its handler", function()
		run(function(Servers)
			helpers.assert_eq(Servers.report_failure("alpha", 401), "needs_key")
			local calls = handled(Servers)
			Servers.report_failure("alpha", 401)
			helpers.assert_eq(#calls, 1)
		end)
	end)

	helpers.it("contains a raising handler and refuses a handler that is no function", function()
		run(function(Servers, world)
			Servers.set_failure_handler(function() error("menu closed") end)
			helpers.assert_eq(Servers.report_failure("alpha", 401), "needs_key")
			helpers.assert_eq(world.logged("error", "menu closed"), 1)
			local ok, err = pcall(Servers.set_failure_handler, "menu")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "the handler must be a function")
			Servers.set_failure_handler(nil)
			Servers.report_success("alpha")
			Servers.report_failure("alpha", 401)
			helpers.assert_eq(world.logged("error", "menu closed"), 1)
		end)
	end)
end)
