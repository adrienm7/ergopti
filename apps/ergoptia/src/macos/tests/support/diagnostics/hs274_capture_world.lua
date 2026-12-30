--- tests/support/diagnostics/hs274_capture_world.lua

--- Doubles of everything the native capture consumer wires together: the target
--- window, the context owner and probe, the capture transport and receiver, the
--- aggregator, the native timers and the files it writes.
local helpers = require("tests.helpers")

local M = {}
M.ROOT = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/")
M.DRIVER = helpers.driver_root():sub(1, -2)
M.REPO = M.DRIVER:match("^(.*)/[^/]+/[^/]+/[^/]+/[^/]+$")

-- The table of path ids is data: the consumer reads the real one.
local PATH_TABLE = M.REPO .. "/" .. require("core.text.engine.repo_paths").manifest_rel
	:gsub("[^/]+$", "_generated/paths.lua")

local FIXTURE = M.ROOT .. "hs274-hammerspoon.lua"
local MODULES = { "core.process.adapters.shell_runner", "core.fs.adapters.json_codec",
	"metrics.engine.capture.physical_delivery", "metrics.engine.capture.physical_transport",
	"metrics.engine.capture.physical_clock", "metrics.engine.aggregator.state",
	"metrics.engine.aggregator.core", "metrics.engine.aggregator.events" }

M.CONFIG = {
	repo = M.REPO, result = "/private/result.json", stop = "/private/stop", stream = "/private/stream",
	diagnostics = "/private/diagnostics", permission_request = "/private/request",
	permission_ready = "/private/ready", cli = "/private/capture-cli", target_pid = 42,
	context_limit = 8, batch_limit = 4, frame_limit = 1024, keycodes = { ["4"] = 0, ["5"] = 11 },
	clock = { numer = 125, denom = 3 },
}

local function timer_double(world, kind, delay, callback)
	local timer = { kind = kind, delay = delay, fire = callback, stops = 0 }
	function timer:stop()
		self.stops = self.stops + 1
		if world.options.stop_refused == delay then return false end
		return self
	end
	world.timers[#world.timers + 1] = timer
	if world.options.no_timer == delay then return nil end
	if world.options.no_poll and world.context and delay == 0.02 then return nil end
	return timer
end

local function native(world)
	local window = { id = function() return world.window_id end, delete = function()
		world.deleted = world.deleted + 1
		if world.options.delete == "raises" then error("independent delete exception") end
		if world.options.delete == "refuses" then return false end
		return true
	end }
	world.window = window
	return {
		json = {
			read = function(path) assert(path == M.ROOT .. "capture-config.json"); return M.CONFIG end,
			write = function(value, path, pretty, replace)
				assert(pretty == true and replace == true)
				if world.options.unwritable == path then return false end
				world.written[#world.written + 1] = { path = path, value = value }
				return true
			end,
		},
		accessibilityState = function(prompt)
			if prompt ~= nil then world.prompted[#world.prompted + 1] = prompt end
			return world.accessibility
		end,
		timer = {
			absoluteTime = function() return world.now end,
			doEvery = function(delay, fn) return timer_double(world, "every", delay, fn) end,
			doAfter = function(delay, fn) return timer_double(world, "after", delay, fn) end,
		},
		fs = { attributes = function(path, attribute)
			local found = world.existing[path]
			if attribute == "mode" then return found end
			return found and {} or nil
		end },
		window = { focusedWindow = function()
			if world.focus == "none" then return nil end
			local id = world.focus or world.window_id
			return { id = function() return id end }
		end },
		application = { frontmostApplication = function() return { pid = function() return 99 end } end },
		axuielement = { applicationElementForPID = function(pid)
			assert(pid == M.CONFIG.target_pid)
			return { attributeValue = function(_, name)
				assert(name == "AXFocusedUIElement")
				if world.role == "none" then return nil, "no element" end
				return { attributeValue = function(_, key) assert(key == "AXRole"); return world.role end }
			end }
		end },
	}
end

local function capture_modules(world)
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(executable, arguments, done, chunk)
			world.spawned = { executable = executable, arguments = arguments, done = done, chunk = chunk }
			return "native task"
		end,
	}
	package.loaded["core.fs.adapters.json_codec"] = {
		decode = function(line) return { line = line } end, encode = function() return "encoded" end,
	}
	package.loaded["metrics.engine.capture.physical_delivery"] = {
		new = function(spec) world.delivery = spec; return "receiver" end,
	}
	package.loaded["metrics.engine.capture.physical_transport"] = {
		new = function(spec)
			world.transport = spec
			return {
				start = function(cli, arguments)
					world.started = { cli, arguments }
					return world.options.start_refused ~= true
				end,
				stop = function() world.transport_stops = world.transport_stops + 1 end,
			}
		end,
	}
	package.loaded["metrics.engine.capture.physical_clock"] = {
		new = function(clock)
			assert(clock == M.CONFIG.clock)
			return function(ticks) return ticks * 2 end
		end,
	}
end

local function aggregator_modules(world)
	local state = { initialized = false, agg_batch = { kc_ngram = {} } }
	world.state = state
	package.loaded["metrics.engine.aggregator.state"] = state
	package.loaded["metrics.engine.aggregator.core"] = {
		reset_batch = function() world.resets[#world.resets + 1] = "batch" end,
		reset_ngram_ctx = function() world.resets[#world.resets + 1] = "ngram" end,
	}
	package.loaded["metrics.engine.aggregator.events"] = {
		walk_system_event = function(entry)
			world.walked[#world.walked + 1] = entry
			if world.options.revoked then state.initialized = false end
		end,
	}
end

local function sibling(world, path)
	if path == PATH_TABLE then return dofile(path) end
	if path == M.ROOT .. "hs274-target.lua" then
		if world.options.target_refused then error("independent target module refusal") end
		return { new = function(config, on_error)
			assert(config == M.CONFIG)
			world.target_failed = on_error
			return {
				request = function(_, phase, done) world.requested, world.on_target = phase, done end,
				hswindow = function()
					if world.options.window_absent then return nil end
					return world.window
				end,
				delete = world.window.delete,
			}
		end }
	end
	if path == M.ROOT .. "hs274-context.lua" then
		return { new = function(limit, observations, on_error)
			world.context = { limit = limit, observations = observations, failed = on_error, stops = 0 }
			return {
				start = function()
					world.context.started = true
					if world.options.context_fails_at_start then on_error("independent context failure") end
				end,
				stop = function()
					world.context.stops = world.context.stops + 1
					if world.options.context_stop_fails then error("independent context refusal") end
				end,
				inspect = function(window) assert(window == world.probe_view); return "inspection" end,
				history = { resolve = function(timestamp) return "resolved " .. timestamp end },
			}
		end }
	end
	assert(path == M.ROOT .. "hs274-context-probe.lua", path)
	return { new = function(view, observations, receipt, complete, failed)
		assert(observations == world.context.observations)
		if world.options.probe_refused then error("independent probe refusal") end
		world.probe_view = view
		world.probe = { receipt = receipt, complete = complete, failed = failed, starts = 0, stops = 0 }
		return {
			start = function() world.probe.starts = world.probe.starts + 1 end,
			stop = function() world.probe.stops = world.probe.stops + 1 end,
		}
	end }
end

local function file_double(world, path)
	local file = { text = "", flushed = "", closed = false }
	function file:write(...)
		if world.options.write_refused == path then return nil, "independent write refusal" end
		self.text = self.text .. table.concat({ ... })
		return self
	end
	function file:flush()
		if world.options.flush_refused == path then return nil, "independent flush refusal" end
		self.flushed = self.text
		return true
	end
	function file:close() self.closed = true; return world.options.close_refused ~= path end
	return file
end

local function environment(world)
	return setmetatable({
		dofile = function(path) return sibling(world, path) end,
		io = { open = function(path, mode)
			assert(mode == "w")
			world.files[path] = file_double(world, path)
			return world.files[path]
		end },
	}, { __index = _G })
end

--- Loads the consumer over a fresh world.
--- @param options table Faults of this case.
--- @param callback function Receives the world.
function M.scope(options, callback)
	helpers.with_stub_scope(MODULES, function()
		local world = { options = options, timers = {}, written = {}, prompted = {}, existing = {}, files = {},
			resets = {}, walked = {}, now = 1000, window_id = 7, role = "AXTextField", deleted = 0,
			transport_stops = 0, accessibility = options.accessibility ~= false }
		local previous_hs, previous_path = rawget(_G, "hs"), package.path
		local previous_owner = rawget(_G, "hs274_capture")
		-- The runner's own search path already starts like the consumer's.
		package.path = ""
		_G.hs = native(world)
		capture_modules(world)
		aggregator_modules(world)
		local ok, failure = xpcall(function()
			assert(loadfile(FIXTURE, "t", environment(world)))()
			world.package_path = package.path
			world.owner = _G.hs274_capture
			callback(world)
		end, debug.traceback)
		_G.hs, _G.hs274_capture, package.path = previous_hs, previous_owner, previous_path
		assert(ok, failure)
	end)
end

--- The last published result, or nil.
function M.result(world)
	for index = #world.written, 1, -1 do
		if world.written[index].path == M.CONFIG.result then return world.written[index].value end
	end
end

--- The timer created with this delay, newest first.
function M.timer(world, delay)
	for index = #world.timers, 1, -1 do
		if world.timers[index].delay == delay then return world.timers[index] end
	end
end

return M
