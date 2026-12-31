--- clipboard/engine/history_watcher.lua

--- ==============================================================================
--- MODULE: Clipboard History Watcher (macOS)
--- DESCRIPTION:
--- Notices each copy the user makes and hands it, with its place, to the history.
--- macOS tells no one that the clipboard changed: its change count is looked at.
---
--- FEATURES & RATIONALE:
--- 1. Cheap: a look reads two numbers and the name of the application in front.
---    The content is read when the count moved, and nothing at all is read while
---    the history is off or the session locked.
--- 2. Never the driver's own use: a change this process made (own_writes.lua) is
---    passed over. While a function borrows the clipboard the look waits, for the
---    selection it asked another application to copy is not the user's copy.
--- 3. A copy is seen up to half a second late, when another application may be in
---    front: one the history leaves out counts as long as it was in front at this
---    look or the one before.
--- 4. A copy made on another device follows the same rules. It takes a while to
---    come: the looks go on, and a newer copy takes its place. The application in
---    front here is not where it was made, so none is named.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Ports = require("clipboard.engine.ports")
local Timings = require("core.timing.engine.timings")

local LOG = "clipboard.history"

local LOOK_SEC = Timings.sec("adapters", "clipboard_history_look_ms")

local Watcher = {}
Watcher.__index = Watcher





-- =============================
-- =============================
-- ======= 1/ Public API =======
-- =============================
-- =============================

--- Creates a watcher, at rest.
--- @param ports table { every(seconds, fn) -> handle; cancel(handle); count() ->
---   change count|nil; is_own(count) -> boolean; holder() -> who borrows the
---   clipboard|nil; front() and describe(front), see history_place.lua;
---   pictures() -> whether pictures are kept; read(pictures, here) -> content|nil,
---   reason, format, see history_pasteboard.lua; fetch(count, format, done) ->
---   cancel, see remote_copy.lua; copied(content, place) }
--- @return table watcher { start, stop }
function M.new(ports)
	Ports.check("watcher", ports)
	return setmetatable({ ports = ports, timer = nil, last = nil, secure = false, coming = nil }, Watcher)
end

--- Gives up the copy that another device is sending.
function Watcher:forget_coming()
	local coming = self.coming
	self.coming = nil
	if coming and coming.cancel then coming.cancel() end
end

--- Has the copy of another device brought here, then keeps it.
--- @param count integer Its change count.
--- @param uti string The format to bring.
--- @param front table Who is in front, see history_place.lua.
function Watcher:bring(count, uti, front)
	local ports = self.ports
	local place = ports.describe(front)
	place.app, place.label = "", ""
	local coming = {}
	self:forget_coming()
	self.coming = coming
	local cancel = ports.fetch(count, uti, function(here)
		if self.coming ~= coming then return end
		self.coming = nil
		-- Another copy since: the next look sees it.
		if here == nil or here ~= ports.count() then return end
		self.last = here
		self:keep(place, ports.read(ports.pictures(), true))
	end)
	coming.cancel = cancel
end

--- Keeps what was read, or says why it was not.
function Watcher:keep(place, content, reason)
	if content then return self.ports.copied(content, place) end
	Logger.debug(LOG, "A copy was not recorded (%s).", reason)
end

--- Looks at the clipboard once.
function Watcher:look()
	local ports = self.ports
	local front = ports.front()
	local secure = front.secure or self.secure
	self.secure = front.secure
	local count = ports.count()
	if count == nil or count == self.last then return end
	if ports.is_own(count) then
		self.last = count
		return
	end
	if ports.holder() then return end
	self.last = count
	self:forget_coming()
	-- What is copied in the driver's own windows is never of use elsewhere, and may be a recovery code.
	if secure or front.own then return end
	local content, reason, uti = ports.read(ports.pictures())
	if reason == "remote" then return self:bring(count, uti, front) end
	self:keep(content and ports.describe(front), content, reason)
end

--- Starts looking; what was copied before is not recorded.
function Watcher:start()
	if self.timer then return end
	self.last, self.secure = self.ports.count(), false
	self.timer = self.ports.every(LOOK_SEC, function() self:look() end)
end

--- Stops looking.
function Watcher:stop()
	if self.timer then self.ports.cancel(self.timer) end
	self.timer = nil
	self:forget_coming()
end

return M
