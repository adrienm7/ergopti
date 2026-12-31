--- tests/support/diagnostics/global_switcher_world.lua

--- ==============================================================================
--- MODULE: Global Switcher Probe World
--- DESCRIPTION:
--- Controlled ports for the isolated global switcher probe: pinned files, a
--- hardware state helper, private keyboard events, two fixture applications and
--- the probe's own repeating timer. A test runs the whole probe and breaks one
--- answer at a time. Nothing here posts input or is native evidence.
--- ==============================================================================

local helpers = require("tests.helpers")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text._generated.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local SCRIPT = repo .. "/" .. ids.tools .. "/diagnostics/native_global_switcher/global-switcher.lua"

local M = {}

M.DIRECTORY = SCRIPT:match("^(.+)/[^/]+$")
M.CONFIG = M.DIRECTORY .. "/probe-config.json"
M.TYPES = { keyDown = 10, keyUp = 11, flagsChanged = 12 }

local DIGEST = string.rep("A", 64)

local function attributes(world, path)
	local answer = world.fault("attributes", path)
	if answer ~= nil then return answer or nil end
	if path == M.DIRECTORY .. "/cancel" then return nil end
	if path == M.CONFIG then return { mode = "file", dev = 7, ino = 1 } end
	if path == "/pin/source" then return { mode = "file", dev = 7, ino = 2 } end
	return { mode = "file", dev = 7, ino = 3 }
end

local function open(world, path, mode)
	assert(mode == "rb", "the probe must only read")
	if world.fault("open", path) then return nil end
	return {
		read = function(_, format)
			local content = world.fault("content", path) or (path == M.CONFIG and "config") or "pinned bytes"
			if math.type(format) == "integer" then return content:sub(1, format) end
			assert(format == "*a", "invalid native read format")
			return content
		end,
		close = function()
			if world.fault("close", path) then return nil end
			return true
		end,
	}
end

--- The combined session and hardware state after the posts so far.
local function frame(world, request)
	local held, flags = {}, 0
	if world.down[55] then held[#held + 1], flags = 55, 0x100000 end
	if world.down[48] then held[#held + 1] = 48 end
	local value = { version = 1, request = request, source = "hid_system", held = {}, flags = 0,
		listen_access = true, post_access = true,
		session = { version = 1, request = request, source = "combined_session", held = held, flags = flags } }
	world.fault("frame", value)
	return value
end

local function hardware_task(world, executable, callback, arguments)
	world.constructed[#world.constructed + 1] = { executable = executable, argument = arguments[1] }
	local reply = world.fault("constructor", #world.constructed)
	if reply ~= nil then return reply or nil end
	local task = { running = false }
	function task.isRunning(self)
		local answer = world.fault("is_running", self)
		if answer ~= nil then
			if answer == "raise" then error("native query refused") end
			return answer
		end
		return self.running
	end
	function task.start(self)
		world.starts = world.starts + 1
		local answer = world.fault("start", self)
		if answer ~= nil then return answer end
		self.running = true
		world.pending[#world.pending + 1] = function()
			local request = tonumber(arguments[1])
			local outcome = { code = 0, stdout = "hardware:" .. request, stderr = "" }
			world.fault("completion", outcome, self)
			self.running = world.fault("still_running") or false
			callback(outcome.code, outcome.stdout, outcome.stderr)
		end
		return self
	end
	return task
end

local function key_event(world, key, down)
	if key == 55 then world.command = down end
	local event = { key = key, down = down, command = world.command == true,
		properties = { [2] = 303, [3] = 1649760492 } }
	function event.getType(self)
		return self.key == 55 and M.TYPES.flagsChanged or (self.down and M.TYPES.keyDown or M.TYPES.keyUp)
	end
	function event.getFlags(self) return { cmd = self.command } end
	function event.getKeyCode(self) return self.key end
	function event.setProperty(self, name, value) self.properties[name] = value; return self end
	function event.getProperty(self, name)
		local answer = world.fault("property", self, name)
		if answer ~= nil then return answer end
		return self.properties[name]
	end
	function event.post(self)
		world.posts[#world.posts + 1] = { key = self.key, down = self.down, tag = self.properties[1],
			command = self.command }
		world.down[self.key] = self.down or nil
		if not world.fault("swallow", self) then
			local seen = world.fault("observed_as", self) or self
			world.consumed[#world.consumed + 1] = world.observer(seen)
			world.fault("observed", self)
		end
		if self.properties[1] == 0x47534F04 and not world.fault("no_effect") then world.front = 202 end
		local answer = world.fault("post", self)
		if answer ~= nil then return answer end
		return self
	end
	world.fault("event", event)
	return event
end

local function applications(world)
	local function application(pid)
		return {
			pid = function() return pid end,
			bundleID = function() return world.fault("bundle", pid) or (pid == 101 and "fixture.a" or "fixture.b") end,
			activate = function(_, all)
				world.activations[#world.activations + 1] = { pid = pid, all = all }
				local answer = world.fault("activate", pid)
				if answer ~= nil then return answer end
				world.front = pid
				return true
			end,
		}
	end
	return {
		get = function(pid) return application(pid) end,
		frontmostApplication = function()
			local pid = world.fault("front") or world.front
			return pid and application(pid) or nil
		end,
	}
end

--- Builds the Hammerspoon namespace.
local function hammerspoon(world)
	local hs = { processInfo = { processID = 303 }, fs = { attributes = function(path) return attributes(world, path) end } }
	hs.hash = { new = function(kind)
		assert(kind == "SHA256", "unexpected digest kind")
		local context = {}
		function context.append(self, bytes) self.bytes = bytes; return self end
		function context.finish(self) return self end
		function context.value() return world.fault("digest") or DIGEST end
		return context
	end }
	hs.json = {
		decode = function(text)
			if text == "config" then return world.config end
			local request = tonumber(text:match("^hardware:(%d+)"))
			local answer = world.fault("decode", text)
			if answer ~= nil then return answer end
			return frame(world, request)
		end,
		write = function(value, path, pretty, replace)
			assert(path == world.config.result and pretty == true and replace == true)
			world.publications = world.publications + 1
			world.report = value
			return world.fault("write") == nil
		end,
	}
	hs.task = { new = function(...) return hardware_task(world, ...) end }
	hs.accessibilityState = function(prompt)
		assert(prompt == false, "the probe must never prompt")
		return not world.fault("untrusted")
	end
	hs.application = applications(world)
	hs.eventtap = { event = { types = M.TYPES,
		properties = { eventSourceUserData = 1, eventSourceUnixProcessID = 2, eventSourceStateID = 3 },
		newKeyEvent = function(key, down) return key_event(world, key, down) end } }
	hs.eventtap.new = function(types, observer)
		world.tapped, world.observer = types, observer
		local tap = { enabled = false }
		function tap.start(self)
			self.enabled = true
			local answer = world.fault("tap_start")
			if answer ~= nil then return answer end
			return self
		end
		function tap.isEnabled(self)
			local answer = world.fault("tap_enabled", self)
			if answer ~= nil then return answer end
			return self.enabled
		end
		function tap.stop(self)
			local answer = world.fault("tap_stop")
			if answer ~= nil then return answer end
			self.enabled = false
			return self
		end
		world.tap = tap
		return tap
	end
	hs.timer = {
		absoluteTime = function() return world.fault("time") or world.clock end,
		doEvery = function(interval, callback)
			local timer = { interval = interval, active = true, callback = callback }
			function timer.running(self)
				local answer = world.fault("timer_running", self)
				if answer ~= nil then return answer end
				return self.active
			end
			function timer.stop(self)
				local answer = world.fault("timer_stop")
				if answer ~= nil then return answer end
				self.active = false
				return self
			end
			world.timer = timer
			return timer
		end,
	}
	return hs
end

--- Advances the probe by whole timer ticks, 100 ms apart.
function M.tick(world, count)
	for _ = 1, count do
		world.step = world.step + 1
		world.clock = world.step * 100000000
		local pending = world.pending
		world.pending = {}
		for _, complete in ipairs(pending) do complete() end
		world.fault("before_tick")
		if world.timer and world.timer.active then world.timer.callback() end
	end
	return world
end

local function pin(path, ino)
	return { path = path, dev = 7, ino = ino, sha256 = DIGEST:lower() }
end

--- Loads the actual probe.
--- @param faults table|nil Named hooks changing one answer.
--- @return table world Posts, publications and ports; `tick` advances it.
function M.start(faults)
	local world = { faults = faults or {}, step = 0, clock = 0, posts = {}, pending = {}, constructed = {},
		activations = {}, consumed = {}, down = {}, publications = 0, starts = 0 }
	world.fault = function(name, ...)
		local hook = world.faults[name]
		if hook then return hook(world, ...) end
	end
	world.config = { pins = { pin("/pin/source", 2), pin("/pin/hardware", 3) }, hardware = "/pin/hardware",
		result = "/out/result.json", fixture_a = 101, fixture_b = 202, bundle_a = "fixture.a",
		bundle_b = "fixture.b" }
	world.fault("config", world.config)
	local env = setmetatable({}, { __index = _G })
	world.env, env._G = env, env
	env.hs = hammerspoon(world)
	env.io = { open = function(path, mode) return open(world, path, mode) end }
	world.fault("prepare", env)
	assert(loadfile(SCRIPT, "t", env))()
	world.owner = env.globalSwitcherNativeProbe
	return world
end

--- Loads the probe and advances it far enough to settle.
function M.run(faults, ticks)
	local world = M.tick(M.start(faults), ticks or 120)
	return world, world.report
end

return M
