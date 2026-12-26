--- keyboard/adapters/capsword_touch.lua

--- ==============================================================================
--- MODULE: CapsWord Touch Reader (macOS)
--- DESCRIPTION:
--- Reads the fingers resting on every trackpad while one CapsWord is on. The
--- gestures engine reads them too, but only while Gestures is on, which it is
--- not by default: a finger laid on the trackpad then reached nobody.
---
--- FEATURES & RATIONALE:
--- 1. Only While Needed: start() at an activation the gestures engine cannot
---    serve, stop() at its end; nothing is attached while CapsWord is off.
--- 2. Stopped Outside Its Own Callback: the finger that ends CapsWord is reported
---    from a native frame callback, so the devices are released on the next turn
---    of the run loop. The callback is inert at once.
--- 3. A New Finger: a trackpad repeats its frames while a finger rests, so the
---    shared contact watch tells one that lands from one already there.
--- 4. No Touch API, No Touch: a Mac without the touchdevice module, or whose
---    trackpad refuses a watcher, is reported once; clicks, motion and scrolling
---    still end CapsWord through the event tap.
--- ==============================================================================

local M = {}

local Logger         = require("core.logger.engine.logger")
local TimerScheduler = require("core.events.timer_scheduler")
local Policy         = require("keyboard.engine.caps_word_auto_off")
local Timings        = require("core.timing.engine.timings")
local LOG = "capsword"

-- The copy Hammerspoon carries, else the one Ergopti ships.
local MODULES = { "hs._asm.undocumented.touchdevice", "vendor.hs_asm.undocumented.touchdevice" }

-- The native watchers of the running session, retained so none is collected.
local _watchers = {}
-- Watchers whose stop was refused, retried at the next start or stop.
local _debt = {}
-- Identity of the running session; a frame of another one is ignored.
local _session = nil
local _unavailable_logged = false
-- The contacts of the running CapsWord, and what a landing calls; nil while none.
local _contacts, _on_landing = nil, nil

local NANOSECONDS_PER_MILLISECOND = 1000000

local function now_ms()
	return TimerScheduler.now_ns() / NANOSECONDS_PER_MILLISECOND
end

--- The touch API, nil when this Mac has none.
--- @return table|nil touchdevice
local function touch_api()
	for _, name in ipairs(MODULES) do
		local ok, api = pcall(require, name)
		if ok and type(api) == "table" then return api end
	end
	return nil
end

--- Stops the given watchers, retaining the ones that refuse.
--- @param watchers table Dense array of native watchers.
local function release(watchers)
	for _, watcher in ipairs(_debt) do watchers[#watchers + 1] = watcher end
	_debt = {}
	for _, watcher in ipairs(watchers) do
		local called, result = pcall(function() return watcher:stop() end)
		if not called or result == false then
			_debt[#_debt + 1] = watcher
			Logger.error(LOG, "A CapsWord trackpad watcher did not stop; retained for retry: %s.", tostring(result))
		end
	end
end

--- Reads the trackpads until stop().
--- @param on_frame function Called with (device id, touches) for every frame.
--- @return boolean reading Whether at least one trackpad is read.
function M.start(on_frame)
	assert(type(on_frame) == "function", "capsword_touch.start needs its frame callback")
	assert(_session == nil, "capsword_touch.start needs the previous session stopped")
	local api = touch_api()
	local listed, ids = false, nil
	if api then listed, ids = pcall(api.devices) end
	local session = {}
	for _, id in ipairs(listed and type(ids) == "table" and ids or {}) do
		local called, watcher = pcall(function()
			return api.forDeviceID(id):frameCallback(function(_device, touches)
				if _session == session and type(touches) == "table" then on_frame(id, touches) end
			end)
		end)
		local started, result = false, watcher
		if called and watcher then started, result = pcall(function() return watcher:start() end) end
		if started and result ~= false then
			_watchers[#_watchers + 1] = watcher
		else
			if called and watcher then release({ watcher }) end
			Logger.error(LOG, "A trackpad could not be read for CapsWord: %s.", tostring(result))
		end
	end
	if #_watchers == 0 then
		if not _unavailable_logged then
			_unavailable_logged = true
			Logger.warn(LOG, "No trackpad can be read — a light touch will not end CapsWord.")
		end
		return false
	end
	_session = session
	return true
end

--- Reads one frame of the running CapsWord, whoever received it.
--- @param source any Device identity.
--- @param touches table The touches resting now.
function M.observe(source, touches)
	if not _contacts then return end
	local contacts = {}
	for index, touch in ipairs(touches) do contacts[index] = { id = touch.pathIndex or index } end
	if _contacts.observe(source, contacts, now_ms()) then _on_landing() end
end

--- Starts watching the fingers of a new CapsWord.
--- @param on_landing function Called when a finger lands.
--- @param fed boolean|nil True when the gestures engine calls observe() itself;
---   the trackpads are read here otherwise.
function M.begin(on_landing, fed)
	M.stop()
	-- How long after its activation a finger counts as already resting on the pad.
	local resting_ms = Timings.ms("ui", "capsword_resting_contact_ms")
	_contacts, _on_landing = Policy.new_contact_watch(now_ms(), resting_ms), on_landing
	if not fed then M.start(M.observe) end
end

--- Stops reading. The frames are ignored at once, the devices released after
--- the callback that may be running.
function M.stop()
	_session, _contacts, _on_landing = nil, nil, nil
	if #_watchers == 0 and #_debt == 0 then return end
	local watchers = _watchers
	_watchers = {}
	local _, scheduled = TimerScheduler.after(0, function() release(watchers) end)
	if scheduled ~= true then release(watchers) end
end

return M
