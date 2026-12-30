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
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Timings = require("core.timing.engine.timings")

local LOG = "clipboard.history"

local LOOK_SEC = Timings.sec("adapters", "clipboard_history_look_ms")

local PORTS = { "every", "cancel", "count", "is_own", "holder", "front", "describe", "read", "pictures", "copied" }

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
---   pictures() -> whether pictures are kept; read(pictures) -> content|nil,
---   reason, see history_pasteboard.lua; copied(content, place) }
--- @return table watcher { start, stop }
function M.new(ports)
	for _, name in ipairs(PORTS) do
		if type(ports[name]) ~= "function" then error("The clipboard watcher needs its " .. name .. " port.", 2) end
	end
	return setmetatable({ ports = ports, timer = nil, last = nil, secure = false }, Watcher)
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
	-- What is copied in the driver's own windows is never of use elsewhere, and may be a recovery code.
	if secure or front.own then return end
	local content, reason = ports.read(ports.pictures())
	if not content then
		Logger.debug(LOG, "A copy was not recorded (%s).", reason)
		return
	end
	ports.copied(content, ports.describe(front))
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
end

return M
