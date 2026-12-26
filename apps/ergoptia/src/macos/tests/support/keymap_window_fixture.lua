--- tests/support/keymap_window_fixture.lua

--- ==============================================================================
--- MODULE: Keymap Window Fixture
--- DESCRIPTION:
--- One focused window for the keymap output module to classify: its
--- application, title, focused field, native watchers and retained timers.
---
--- FEATURES & RATIONALE:
--- 1. Every native refusal is a switch on the world.
--- 2. Watcher callbacks are kept so a test delivers a focus change itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local Output = require("tests.support.keymap_output_fixture")

local Fixture = {}

local FAKED = {
	"core.logger.engine.logger",
	"core.events.timer_scheduler",
	"platform.focus.secure_field_detector",
	"platform.focus.window_manager",
	"onboarding.adapters.accessibility_permission",
	"diagnostics.engine.field_run.selftest",
}

--- A native watcher of one kind; `world.watch[kind]` selects its refusals.
local function watcher(world, kind, callback)
	local mode = world.watch[kind] or {}
	if mode.new == "nil" then return nil end
	if mode.new == "throw" then error(kind .. " watcher construction refused") end
	local handle = { kind = kind, callback = callback, running = false }
	world.watchers[#world.watchers + 1] = handle
	world.latest[kind] = handle
	function handle:start(events)
		self.events = events
		self.running = true
		-- A notification already queued may arrive before start() answers.
		if mode.start == "deliver" then self.callback("Other", "activated") end
		if mode.start == "false" then return false end
		if mode.start == "throw" then error(kind .. " watcher start refused by macOS") end
		return self
	end
	function handle:stop()
		local current = world.watch[kind] or {}
		if current.stop == "false" then return false end
		if current.stop == "throw" then error(kind .. " watcher stop refused by macOS") end
		self.running = false
		return self
	end
	return handle
end

local function reader(world, name, value)
	return function()
		if world.broken[name] == "throw" then error(name .. " unreadable") end
		if world.broken[name] == "nil" then return nil end
		if world.broken[name] == "number" then return 3 end
		world.clock = world.clock + (world.slow[name] or 0)
		return value()
	end
end

local function make_app(world)
	return {
		pid = reader(world, "pid", function() return world.pid end),
		name = reader(world, "app_name", function() return world.app_name end),
		newWatcher = function(_, callback) return watcher(world, "focus", callback) end,
	}
end

local function make_window(world)
	return {
		id = reader(world, "window_id", function() return world.window_id end),
		title = reader(world, "title", function() return world.title end),
		application = reader(world, "application", function() return world.app end),
		newWatcher = function(_, callback) return watcher(world, "title", callback) end,
	}
end

local function install_hs(world)
	local hs = _G.hs
	hs.application.watcher = {
		activated = "activated", deactivated = "deactivated", launched = "launched",
		new = function(callback) return watcher(world, "app", callback) end,
	}
	hs.application.frontmostApplication = reader(world, "front", function() return world.app end)
	hs.window.focusedWindow = reader(world, "focused_window", function()
		world.window_reads = world.window_reads + 1
		return world.window
	end)
	hs.timer.secondsSinceEpoch = function() return world.clock end
	hs.timer.absoluteTime = function() return world.clock * 1e9 end
	hs.uielement = world.uielement
end

local function install_fakes(world)
	package.loaded["core.logger.engine.logger"] = Output.logger(world)
	package.loaded["core.events.timer_scheduler"] = Output.scheduler(world)
	package.loaded["platform.focus.window_manager"] = { own_pid = function() return world.own_pid end }
	package.loaded["diagnostics.engine.field_run.selftest"] = {
		window_id = function() return world.scratch end,
	}
	package.loaded["onboarding.adapters.accessibility_permission"] = {
		is_unanswering = function(pid, now)
			world.asked = { pid = pid, now = now }
			return world.unanswering == true
		end,
		note_read = function(pid, seconds, now) world.noted = { pid = pid, seconds = seconds, now = now } end,
	}
	package.loaded["platform.focus.secure_field_detector"] = {
		isSecureApp = function(name) return name == "Vault" end,
		inspectFocusedElementWithReceipt = function()
			if world.broken.inspect then error("inspect exploded") end
			return world.secure, world.detail, world.element
		end,
		watchFocusedElementChanges = function(_, callback)
			local mode = world.watch.secure or {}
			if mode.new then return nil, "secure watcher refused" end
			local handle = watcher(world, "secure", callback)
			handle:start()
			if mode.uncommitted then return handle, "cleanup owed", false end
			return handle, nil, true
		end,
	}
end

--- Builds a fresh module instance looking at an ordinary editor field.
--- @return table utils
--- @return table world
function Fixture.new()
	local world = {
		clock = 1000, logs = {}, tags = {}, timers = {}, cancels = {}, refuse = {}, watch = {}, watchers = {},
		latest = {}, broken = {}, slow = {}, window_reads = 0,
		pid = 41, own_pid = 1, app_name = "Editor", window_id = 7, title = "Draft",
		secure = false, element = { "field" },
		uielement = { watcher = { focusedWindowChanged = "Focused!", titleChanged = "Titled!" } },
	}
	world.app = make_app(world)
	world.window = make_window(world)
	helpers.load_with_stubs("hotstrings.engine.expander.utils")
	local saved = {}
	for _, name in ipairs(FAKED) do saved[name] = package.loaded[name] end
	install_fakes(world)
	install_hs(world)
	package.loaded["hotstrings.engine.expander.utils"] = nil
	local utils = require("hotstrings.engine.expander.utils")
	-- The window manager is required at probe time, so its fake stays installed.
	for _, name in ipairs(FAKED) do
		if name ~= "platform.focus.window_manager" then package.loaded[name] = saved[name] end
	end
	package.loaded["hotstrings.engine.expander.utils"] = nil
	return utils, world
end

--- Runs the armed refresh timers (delay 0), not the periodic one.
function Fixture.refresh(world)
	local last = #world.timers
	for index = 1, last do
		local handle = world.timers[index]
		if handle.timer ~= nil and handle.delay == 0 then
			handle.timer = nil
			handle.fired = true
			handle.fn()
		end
	end
end

--- Fires every armed periodic (TTL) timer once.
function Fixture.expire(world)
	local last = #world.timers
	for index = 1, last do
		local handle = world.timers[index]
		if handle.timer ~= nil and handle.delay > 0 then
			handle.timer = nil
			handle.fired = true
			handle.fn()
		end
	end
end

--- @return integer Armed timers of one delay.
function Fixture.pending(world, delay)
	local count = 0
	for _, handle in ipairs(world.timers) do
		if handle.timer ~= nil and handle.delay == delay then count = count + 1 end
	end
	return count
end

--- Starts tracking and classifies the current window.
--- @return table utils
--- @return table world
function Fixture.classified(titles, patterns, setup)
	local utils, world = Fixture.new()
	if setup then setup(world) end
	utils.start_ignored_win_tracking(titles or {}, patterns or {})
	utils.is_ignored_window(titles or {}, patterns or {})
	Fixture.refresh(world)
	return utils, world
end

--- @return boolean|nil ignored, under the rules the test started with.
function Fixture.ignored(utils, titles, patterns)
	return (utils.is_ignored_window(titles or {}, patterns or {}))
end

Fixture.logged = Output.logged

return Fixture
