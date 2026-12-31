--- platform/input/held_key_release.lua

--- ==============================================================================
--- MODULE: Release Of The Keys Held When A Keyboard Is Taken
--- DESCRIPTION:
--- Tells the desktop that the keys held on a keyboard went up, just before the
--- daemon takes that keyboard from it.
---
--- FEATURES & RATIONALE:
--- 1. The desktop saw the press on the real keyboard, so only that keyboard can
---    end it: once grabbed, its release reaches the daemon alone, and the virtual
---    keyboard's own release is dropped by the kernel, which never saw it go down.
---    The Enter that starts the daemon from a terminal then repeats for ever.
--- 2. A write to an evdev node is delivered to all its readers as the device's own
---    event. The descriptor that writes lives for this write only: the one the
---    reader keeps stays read-only.
--- ==============================================================================

local M = {}

local InputEvent = require("platform.input.event")
local Logger = require("core.logger.engine.shim")

local LOG = "platform.input.held_key_release"
local O_WRONLY = 0x0001 -- system-api: open(2)

--- Binds the writer of releases to the system calls of the reader's backend.
--- @param open function open(2).
--- @param write function write(2).
--- @param close function close(2).
--- @param flags integer The flags of open(2) besides the access mode.
--- @return function release (path, codes) -> boolean released, string|nil refused The call that refused.
function M.bind(open, write, close, flags)
	return function(path, codes)
		local events = {}
		for index, code in ipairs(codes) do
			events[index] = InputEvent.encode(InputEvent.EV_KEY, code, InputEvent.VALUE_UP)
		end
		events[#events + 1] = InputEvent.encode(InputEvent.EV_SYN, InputEvent.SYN_REPORT, 0)
		local bytes = table.concat(events)
		local fd = open(path, O_WRONLY + flags)
		if fd < 0 then return false, "open" end
		local written = tonumber(write(fd, bytes, #bytes))
		close(fd)
		if written ~= #bytes then return false, "write" end
		return true
	end
end

--- Releases for the desktop the keys held on a device about to be grabbed. A
--- refusal is logged and never stops the grab: a key left down beats no driver.
--- @param path string Device path.
--- @param release function|nil What bind() returned; nil where the backend cannot write.
--- @param pressed_keys function The reader's query: (slot, highest) -> table|nil held, string|nil reason.
--- @param slot string|nil The device's slot in the reader.
--- @param highest integer The highest key code to ask for.
function M.before_grab(path, release, pressed_keys, slot, highest)
	if type(release) ~= "function" then return end
	local held, unread = pressed_keys(slot, highest)
	if not held then
		Logger.warn(LOG, "Cannot read the keys held on %s: %s.", tostring(path), tostring(unread))
		return
	end
	local codes = {}
	for code in pairs(held) do codes[#codes + 1] = code end
	if #codes == 0 then return end
	table.sort(codes)
	local called, released, reason = pcall(release, path, codes)
	if called and released == true then
		Logger.debug(LOG, "Released %d held key(s) of %s for the desktop.", #codes, tostring(path))
	else
		Logger.warn(LOG, "%d held key(s) of %s may stay down on the desktop, refused by: %s.", #codes, tostring(path),
			tostring(called and reason or released))
	end
end

return M
