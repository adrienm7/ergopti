--- keyboard/adapters/event_tap_gate.lua

--- ==============================================================================
--- MODULE: Event Tap Gate
--- DESCRIPTION:
--- The one constructor of the driver's event taps. macOS enables an event tap
--- only for a process trusted for Accessibility, so while the permission is
--- missing the gate is closed: an owner's start is recorded instead of reaching
--- macOS, and every recorded tap starts, in the order it was asked for, when
--- the permission is granted.
---
--- FEATURES & RATIONALE:
--- 1. The boot never waits for the permission: a refused tap used to roll back
---    its owner's start, and with it the whole boot, so the menu, the remap
---    engine, keep-awake, the AI models and the windows were missing too.
--- 2. Owners keep their contract: a tap has the native start(), stop() and
---    isEnabled(). While the gate is closed isEnabled() answers whether the tap
---    is asked for, so a switch turned on or off meanwhile, a saved preference
---    and a watchdog read what the user chose, and nothing is demoted.
--- 3. Removed while running: close() releases every live tap at once, since a
---    live tap of a process macOS no longer trusts can hold the user's keys and
---    clicks. The same taps start again when the permission comes back.
--- 4. A tap for one action does not wait (`{ waits = false }`): an action asked
---    for while the gate is closed must be refused now, not run later. Closing
---    the gate ends it; only its owner starts it again.
--- 5. Weak references: the gate never keeps a tap its owner dropped.
--- 6. Listeners hear each change after the taps have moved: they re-read what
---    they could not see while the taps were off.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "keyboard.event_tap_gate"

-- Open until the boot reads the permission: a module loaded alone (a test, a
-- probe) gets the native behavior.
local _open = true

-- Tap handle -> its record. The record never refers to the handle, so a tap
-- its owner dropped is collected.
local _records = setmetatable({}, { __mode = "k" })
local _start_serial = 0

local _listeners = {}
local _listener_names = {}





-- ==================================
-- ==================================
-- ======= 1/ Native Boundary =======
-- ==================================
-- ==================================

--- Reads whether macOS runs one tap.
--- @param native userdata The native tap.
--- @return boolean enabled False also when the state cannot be read.
local function native_enabled(native)
	local ok, enabled = pcall(function() return native:isEnabled() end)
	return ok and enabled == true
end

--- Lists the taps asked for, in the order their owners started them. macOS
--- hands events to the last started tap first, so the order must survive.
--- @return table[] records
local function asked_for()
	local records = {}
	for _, record in pairs(_records) do
		if record.wanted then records[#records + 1] = record end
	end
	table.sort(records, function(left, right) return left.serial < right.serial end)
	return records
end

--- Starts one recorded tap and reads back what macOS did.
--- @param record table
--- @return boolean started
--- @return string|nil detail Exact failure.
local function start_native(record)
	local ok, err = pcall(function() return record.native:start() end)
	if native_enabled(record.native) then return true end
	return false, ok and "macOS did not enable it" or tostring(err)
end

--- Tells every listener of a change; one that raises never costs the others.
--- @param open boolean
local function publish(open)
	for _, name in ipairs(_listener_names) do
		local ok, err = xpcall(_listeners[name], debug.traceback, open)
		if not ok then Logger.error(LOG, "Event tap gate listener '%s' failed: %s.", name, tostring(err)) end
	end
end





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Creates one event tap. Same arguments and handle methods as hs.eventtap.new.
--- @param types table Event types.
--- @param callback function Native event callback.
--- @param options table|nil `{ waits = false }` for a tap that serves one action.
--- @return any tap The gated tap, or what the constructor returned when that is no tap:
---   its owner reports it, as it would without the gate.
function M.new(types, callback, options)
	local native = hs.eventtap.new(types, callback) -- ungated-tap-ok: the gate itself
	if type(native) ~= "userdata" and type(native) ~= "table" then return native end
	local record = {
		native = native,
		waits = not (type(options) == "table" and options.waits == false),
		wanted = false,
		serial = 0,
	}
	local tap = {}
	local methods = {}

	function methods.start()
		_start_serial = _start_serial + 1
		record.wanted, record.serial = true, _start_serial
		if not _open then return tap end
		local result = native:start()
		if result == native then return tap end
		return result
	end

	function methods.stop()
		record.wanted = false
		local result = native:stop()
		if result == native then return tap end
		return result
	end

	function methods.isEnabled()
		if not _open then return record.waits and record.wanted end
		return native:isEnabled()
	end

	-- A capability the native tap lacks stays absent: owners probe for it.
	setmetatable(tap, { __index = function(_, name)
		local method = methods[name]
		if method ~= nil and type(native[name]) ~= "function" then return nil end
		return method
	end })
	_records[tap] = record
	return tap
end

--- Whether macOS lets the driver's event taps run.
--- @return boolean
function M.is_open()
	return _open
end

--- Registers, or replaces, one listener of the gate.
--- @param name string Stable listener identity.
--- @param callback function fn(open), called after the taps have moved.
function M.on_change(name, callback)
	assert(type(name) == "string" and name ~= "", "event_tap_gate.on_change needs a listener name")
	assert(type(callback) == "function", "event_tap_gate.on_change needs a callback")
	if _listeners[name] == nil then _listener_names[#_listener_names + 1] = name end
	_listeners[name] = callback
end

--- Releases every live tap and records the next starts instead of running them.
--- @param reason string Why, for the log.
--- @return boolean changed False when the gate was already closed.
function M.close(reason)
	if not _open then return false end
	_open = false
	local released = 0
	for _, record in ipairs(asked_for()) do
		local ok, err = pcall(function() return record.native:stop() end)
		if ok and not native_enabled(record.native) then
			released = released + 1
		else
			Logger.error(LOG, "An event tap could not be released: %s.", tostring(err))
		end
		if not record.waits then record.wanted = false end
	end
	Logger.warn(LOG, "Event taps wait for the Accessibility permission (%s); %d released.", tostring(reason), released)
	publish(false)
	return true
end

--- Starts every tap asked for, in the order their owners started them.
--- @param reason string Why, for the log.
--- @return boolean changed False when the gate was already open.
function M.open(reason)
	if _open then return false end
	_open = true
	local started, records = 0, asked_for()
	for _, record in ipairs(records) do
		local ok, detail = start_native(record)
		if ok then
			started = started + 1
		else
			record.refused = true
			Logger.error(LOG, "An event tap did not start after the grant (%s); it is tried again.", tostring(detail))
		end
	end
	Logger.info(LOG, "Event taps started (%s): %d of %d.", tostring(reason), started, #records)
	publish(true)
	return true
end

--- Tries again the taps macOS refused right after the grant.
--- @return number remaining How many are still refused.
function M.retry_refused()
	if not _open then return 0 end
	local remaining = 0
	for _, record in ipairs(asked_for()) do
		if record.refused then
			if native_enabled(record.native) or start_native(record) then
				record.refused = nil
				Logger.info(LOG, "An event tap refused at the grant now runs.")
			else
				remaining = remaining + 1
			end
		end
	end
	return remaining
end

--- Forgets the taps and the listeners, and opens the gate (tests only).
function M._reset_for_test()
	_open, _start_serial = true, 0
	_records = setmetatable({}, { __mode = "k" })
	_listeners, _listener_names = {}, {}
end

return M
