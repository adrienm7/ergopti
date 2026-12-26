--- tests/unit/metrics/engine/keystats/test_topology_runtime.lua

--- ==============================================================================
--- MODULE: Linux Topology Sampler Runtime
--- DESCRIPTION:
--- The daemon's side of window topology and capture presence: the source it
--- binds, the cadence of the readings, the real procfs scan, the one sampler it
--- ticks, and how a failure is reported once and a stop closes what is open.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Timings = require("core.timing.engine.timings")
local Capture = require("metrics.engine.system.capture_presence")

local TOPO_MS = Timings.ms("keystats", "topo_tick_ms")
local LOG_TAG = "metrics.engine.system.topology_metrics"
local NEEDS_X11 = "platform_reason.window_topology_needs_x11"

--- Loads a fresh module over a recording logger.
--- @param body function Receives the module and a world { rows, logs, record, level }.
local function with_module(body)
	local world = { rows = {}, logs = {} }
	world.record = function(kind, fields) world.rows[#world.rows + 1] = { kind = kind, fields = fields } end
	world.level = function(level)
		local found = {}
		for _, entry in ipairs(world.logs) do
			if entry.level == level then
				helpers.assert_eq(entry.tag, LOG_TAG)
				found[#found + 1] = entry.text
			end
		end
		return found
	end
	local recorder = setmetatable({}, { __index = function(_, level)
		return function(tag, format, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end })
	local shim, name = "core.logger.engine.shim", "metrics.engine.system.topology_metrics"
	local previous_shim, previous = package.loaded[shim], package.loaded[name]
	package.loaded[shim], package.loaded[name] = recorder, nil
	local ok, err = xpcall(function() body(require(name), world) end, debug.traceback)
	package.loaded[shim], package.loaded[name] = previous_shim, previous
	if not ok then error(err, 0) end
end

--- A sampler over a clock the case moves.
local function sampler_over(module, world, topology, processes)
	world.now = 0
	return module.new({
		record = world.record,
		topology = topology,
		processes = processes or function() return {} end,
		now_ms = function() return world.now end,
	})
end

local function window(x)
	return { window = 7, x = x, y = 0, w = 800, h = 600, state = "normal" }
end

--- Runs a body where this very process counts as a capture program.
local function with_self_as_capture(body)
	local handle = assert(io.open("/proc/self/comm", "rb"))
	local own = handle:read("*l"):lower()
	handle:close()
	local list = Capture.PROGRAMS.linux
	list[#list + 1] = own
	local Directory = require("core.fs.engine.native_directory")
	local entries = Directory.entries
	local pid = tostring(require("luv").os_getpid())
	-- A process that has just exited is listed first: it has no name to read.
	Directory.entries = function(path)
		assert(path == "/proc", "the scan lists procfs")
		return { { name = "999999999" }, { name = pid } }
	end
	local ok, err = xpcall(function() body(own) end, debug.traceback)
	Directory.entries = entries
	list[#list] = nil
	if not ok then error(err, 0) end
end

local function open_files()
	local uv = require("luv")
	local scan = assert(uv.fs_scandir("/proc/self/fd"))
	local count = 0
	while uv.fs_scandir_next(scan) do count = count + 1 end
	return count
end

helpers.describe("Linux topology sampler: what it is built from", function()
	it("linux-topology-source: the reason given is the one reported, X11 by default", function()
		with_module(function(module)
			helpers.assert_eq(module.window_topology_availability(), { measured = false, reason = NEEDS_X11 })
			module.bind_topology_source(nil, "platform_reason.other")
			helpers.assert_eq(module.window_topology_availability().reason, "platform_reason.other")
			module.bind_topology_source(nil)
			helpers.assert_eq(module.window_topology_availability().reason, NEEDS_X11)
			module.bind_topology_source(function() end)
			module._reset()
			helpers.assert_eq(module.window_topology_availability(), { measured = false, reason = NEEDS_X11 })
		end)
	end)

	it("linux-topology-source: a source that is no function is refused by name", function()
		with_module(function(module)
			local ok, reason = pcall(module.bind_topology_source, {})
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(reason), "topology source")
		end)
	end)

	it("linux-topology-ports: a sampler without a recorder or its ports is refused by name", function()
		with_module(function(module)
			local function nothing() end
			local cases = {
				{ nil, "recorder" },
				{ { processes = nothing, now_ms = nothing }, "sampler needs a recorder" },
				{ { record = nothing, now_ms = nothing }, "needs its ports" },
				{ { record = nothing, processes = nothing }, "needs its ports" },
			}
			for _, case in ipairs(cases) do
				local ok, reason = pcall(module.new, case[1])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(reason), case[2])
			end
		end)
	end)

	it("linux-topology-bound: the scan stops at 4096 processes", function()
		with_module(function(module)
			local entries, reads = {}, 0
			for index = 1, 4097 do entries[index] = { name = tostring(index) } end
			module.process_names("/proc", function() return entries end, function() reads = reads + 1 end)
			helpers.assert_eq(reads, 4096)
		end)
	end)
end)

helpers.describe("Linux topology sampler: its readings", function()
	it("linux-topology-cadence: the window is polled once per topology period", function()
		with_module(function(module, world)
			local polls = 0
			local sampler = sampler_over(module, world, function() polls = polls + 1 end)
			sampler.tick()
			sampler.tick()
			world.now = TOPO_MS - 1
			sampler.tick()
			helpers.assert_eq(polls, 1)
			world.now = TOPO_MS
			sampler.tick()
			world.now = 2 * TOPO_MS - 1
			sampler.tick()
			helpers.assert_eq(polls, 2)
		end)
	end)

	it("linux-topology-silence: a source that raises or answers nothing changes nothing", function()
		with_module(function(module, world)
			local answer = window(0)
			local sampler = sampler_over(module, world, function()
				if answer == "raise" then error("x11 gone") end
				return answer
			end)
			for _, step in ipairs({ window(0), "raise", window(300), false, window(300) }) do
				answer = step or nil
				sampler.tick()
				world.now = world.now + TOPO_MS
			end
			helpers.assert_eq(#world.rows, 1)
			helpers.assert_eq(world.rows[1].kind, "window_move")
			helpers.assert_eq(world.rows[1].fields.app, "", "the recorder names the application, not the sampler")
		end)
	end)

	it("linux-topology-rebind: another source starts from a new baseline", function()
		with_module(function(module, world)
			local sampler = sampler_over(module, world, function() return window(0) end)
			sampler.tick()
			sampler.set_topology(function() return window(500) end)
			for _ = 1, 3 do
				world.now = world.now + TOPO_MS
				sampler.tick()
			end
			helpers.assert_eq(#world.rows, 0)
		end)
	end)

	it("linux-capture-unreadable: only an unreadable process list is logged, and capture rows name no app", function()
		with_module(function(module, world)
			local names = { "obs" }
			local sampler = sampler_over(module, world, nil, function() return names end)
			sampler.tick()
			helpers.assert_eq(#world.level("debug"), 0)
			helpers.assert_eq(world.rows[1].fields.app, "")
			names = nil
			world.now = Timings.ms("keystats", "av_state_slow_tick_ms")
			sampler.tick()
			helpers.assert_eq(#world.level("debug"), 1)
			sampler.close()
			helpers.assert_eq(world.rows[2].fields.app, "")
		end)
	end)
end)

helpers.describe("Linux topology daemon: the one sampler", function()
	it("linux-topology-procfs: the daemon's tick names a running capture program from procfs", function()
		with_self_as_capture(function(own)
			with_module(function(module, world)
				collectgarbage("collect")
				collectgarbage("stop")
				local before = open_files()
				module.daemon_tick(world.record)
				local after = open_files()
				collectgarbage("restart")
				helpers.assert_eq(world.rows[1] and world.rows[1].kind, "screen_recording_start")
				helpers.assert_eq(world.rows[1].fields.exe, own)
				helpers.assert_eq(after, before, "a scan leaves no file open")
				helpers.assert_eq(#world.level("error"), 0)
				module.daemon_stop()
				helpers.assert_eq(world.rows[2] and world.rows[2].kind, "screen_recording_end")
				module.daemon_stop()
				helpers.assert_eq(#world.rows, 2, "a stopped daemon has nothing left to close")
				helpers.assert_eq(#world.level("error"), 0)
			end)
		end)
	end)

	it("linux-topology-start: the log says whether windows are measured", function()
		with_module(function(module, world)
			module.start(world.record)
			helpers.assert_contains(world.level("info")[1], NEEDS_X11)
			module.bind_topology_source(function() return nil end)
			module.start(world.record)
			local measured = world.level("info")[2]
			helpers.assert_contains(measured, "Window topology and")
			helpers.assert_true(not measured:find("not measured", 1, true))
		end)
	end)

	it("linux-topology-one: one sampler serves every tick and follows a new source", function()
		with_module(function(module, world)
			local started, start = 0, module.start
			module.start = function(record)
				started = started + 1
				return start(record)
			end
			module.daemon_tick(world.record)
			module.daemon_tick(world.record)
			helpers.assert_eq(started, 1)
			local polls = 0
			module.bind_topology_source(function() polls = polls + 1 end)
			module.daemon_tick(world.record)
			helpers.assert_eq(polls, 1, "the running sampler reads the source bound after it started")
			module.daemon_stop()
			module.daemon_tick(world.record)
			helpers.assert_eq(started, 2, "a tick after a stop starts again")
			module.daemon_stop()
		end)
	end)

end)

helpers.describe("Linux topology daemon: a failure, a stop and a reset", function()
	it("linux-topology-failure: a failing tick is logged once and recording stays off", function()
		with_module(function(module, world)
			local starts = 0
			module.start = function()
				starts = starts + 1
				error("no sampler")
			end
			module.daemon_tick(world.record)
			module.daemon_tick(world.record)
			helpers.assert_eq(starts, 1)
			helpers.assert_eq(#world.level("error"), 1)
			helpers.assert_contains(world.level("error")[1], "no sampler")
			module._reset()
			module.daemon_tick(world.record)
			helpers.assert_eq(starts, 2, "a reset module tries again")
		end)
	end)

	it("linux-topology-stop: an interval that cannot be closed is reported", function()
		with_module(function(module, world)
			module.start = function()
				return { tick = function() end, close = function() error("writer closed") end }
			end
			module.daemon_tick(world.record)
			module.daemon_stop()
			helpers.assert_contains(world.level("error")[1], "writer closed")
			module.daemon_stop()
			helpers.assert_eq(#world.level("error"), 1)
		end)
	end)

	it("linux-topology-reset: a reset forgets the running sampler", function()
		with_module(function(module, world)
			local ticks = 0
			module.start = function()
				return { tick = function() ticks = ticks + 1 end, close = function() end }
			end
			module.daemon_tick(world.record)
			module._reset()
			module.start = function() return { tick = function() end, close = function() end } end
			module.daemon_tick(world.record)
			helpers.assert_eq(ticks, 1)
		end)
	end)
end)
