--- tests/unit/metrics/adapters/test_sensor_watcher_life.lua

--- The life of the connectivity and topology watchers as the log tells it,
--- under each one's own name, and the host clock and probes they read when no
--- port is given to them.
local helpers = require("tests.helpers")

local NS_PER_MS = 1000000
local VPN_MS, TOPO_MS = 20000, 1500
local LEVELS = { "start", "success", "warn", "error", "debug" }

--- Loads a fresh watcher with its host modules replaced and its log recorded.
--- @param name string Watcher module.
--- @param host table Replaced modules by name.
--- @param body function Receives the watcher and a reader of the records under one name.
local function with_watcher(name, host, body)
	local owned = { name, "core.logger.engine.logger" }
	for module_name in pairs(host) do owned[#owned + 1] = module_name end
	helpers.with_fresh_modules(owned, function()
		local records = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs(LEVELS) do
			logger[level] = function(tag, message, ...)
				records[#records + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		for module_name, double in pairs(host) do package.loaded[module_name] = double end
		body(helpers.load_with_stubs(name), function(tag)
			local levels, own = {}, {}
			for _, record in ipairs(records) do
				if record.tag == tag then levels[#levels + 1], own[#own + 1] = record.level, record end
			end
			return levels, own
		end)
	end)
end

--- The recorder, application and privacy ports every watcher needs.
local function recorder(rows)
	return { append = function(row) rows[#rows + 1] = row end, app = function() return "Editor" end,
		private = function() return false end }
end

helpers.describe("connectivity watcher life", function()
	--- A host network and clock whose answers the test gives.
	local function network_host(world)
		return {
			["core.network.adapters.info"] = {
				watch_host_reachability = function() return { stop = function() end } end,
				probe_vpn_status = function() world.probes = world.probes + 1; return world.starts end,
			},
			["core.events.timer_scheduler"] = { now_ns = function() return world.ns end },
		}
	end

	helpers.it("logs one paired start and one plain end", function()
		local world = { ns = 0, probes = 0, starts = true }
		with_watcher("metrics.adapters.network_watcher", network_host(world), function(watcher, levels)
			watcher.start(recorder({}))
			helpers.assert_eq(levels("keystats.network_watcher"), { "start", "success" })
			watcher.stop()
			helpers.assert_eq(levels("keystats.network_watcher"), { "start", "success", "debug" })
		end)
	end)

	helpers.it("reads the tunnels on the host clock", function()
		local world = { ns = 0, probes = 0, starts = false }
		with_watcher("metrics.adapters.network_watcher", network_host(world), function(watcher)
			watcher.start(recorder({}))
			watcher.tick()
			world.ns = VPN_MS * NS_PER_MS - 1
			watcher.tick()
			helpers.assert_eq(world.probes, 1)
			world.ns = VPN_MS * NS_PER_MS
			watcher.tick()
			helpers.assert_eq(world.probes, 2)
		end)
	end)

	helpers.it("reports a refused tunnel read by its reason alone", function()
		local world = { ns = 0, probes = 0, starts = false }
		with_watcher("metrics.adapters.network_watcher", network_host(world), function(watcher, levels)
			watcher.start(recorder({}))
			watcher.tick()
			local _, records = levels("keystats.network_watcher")
			helpers.assert_eq(records[3].level, "error")
			helpers.assert_contains(records[3].text, "the state is kept: ifconfig did not start.")
		end)
	end)

	helpers.it("names what a start lacks", function()
		with_watcher("metrics.adapters.network_watcher", {}, function(watcher)
			local ok, failure = pcall(watcher.start, {})
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "network watcher needs a recorder, an app and a privacy predicate")
		end)
	end)
end)

helpers.describe("topology watcher life", function()
	--- A host window list and clock whose answers the test gives.
	local function window_host(world)
		return {
			["platform.focus.window_info"] = {
				focused_topology = function() world.reads = world.reads + 1; return nil end,
				running_bundle_ids = function() return world.running end,
			},
			["core.events.timer_scheduler"] = { now_ns = function() return world.ns end },
		}
	end

	helpers.it("logs one paired start and one plain end", function()
		local world = { ns = 0, reads = 0, running = {} }
		with_watcher("metrics.adapters.topology_watcher", window_host(world), function(watcher, levels)
			watcher.start(recorder({}))
			watcher.tick()
			helpers.assert_eq(levels("keystats.topology_watcher"), { "start", "success" })
			watcher.stop()
			helpers.assert_eq(levels("keystats.topology_watcher"), { "start", "success", "debug" })
		end)
	end)

	helpers.it("reads the window on the host clock, from the first instant", function()
		local world = { ns = 0, reads = 0, running = {} }
		with_watcher("metrics.adapters.topology_watcher", window_host(world), function(watcher)
			watcher.start(recorder({}))
			watcher.tick()
			helpers.assert_eq(world.reads, 1)
			world.ns = TOPO_MS * NS_PER_MS - 1
			watcher.tick()
			helpers.assert_eq(world.reads, 1)
			world.ns = TOPO_MS * NS_PER_MS
			watcher.tick()
			helpers.assert_eq(world.reads, 2)
		end)
	end)

	helpers.it("keeps the capture state and says so when the application list is unreadable", function()
		local rows, world = {}, { ns = 0, reads = 0, running = nil }
		with_watcher("metrics.adapters.topology_watcher", window_host(world), function(watcher, levels)
			watcher.start(recorder(rows))
			watcher.tick()
			local _, records = levels("keystats.topology_watcher")
			helpers.assert_eq(records[3].level, "debug")
			helpers.assert_contains(records[3].text, "application list is unreadable")
			helpers.assert_eq(rows, {})
		end)
	end)

	helpers.it("names what a start lacks", function()
		with_watcher("metrics.adapters.topology_watcher", {}, function(watcher)
			local ok, failure = pcall(watcher.start, {})
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "topology watcher needs a recorder, an app and a privacy predicate")
		end)
	end)
end)
