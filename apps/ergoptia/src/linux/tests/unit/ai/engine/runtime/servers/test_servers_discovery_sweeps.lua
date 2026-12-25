--- tests/unit/ai/engine/runtime/servers/test_servers_discovery_sweeps.lua

--- ==============================================================================
--- MODULE: Local Server Sweep And Row Tests
--- DESCRIPTION:
--- Proves what one sweep scans, probes, logs and publishes, and the rows the menu
--- reads from it, a pause included.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local World = require("tests.support.ai.engine.runtime.discovery_world")
local run = World.run
local yes = World.yes
local models = World.models
local entry = World.entry
local probe = World.probe
local ALPHA = World.ALPHA
local BETA = World.BETA
local NEEDS_KEY = World.NEEDS_KEY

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
		end, { discovery = { alpha = { name = "alpha" } } })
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
end)

helpers.describe("Local server sweeps (2)", function()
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
		end, catalogue)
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
end)

helpers.describe("Local server sweeps (3)", function()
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
end)

helpers.describe("Local server sweeps (4)", function()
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
end)

helpers.describe("Local server rows and pauses (2)", function()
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
