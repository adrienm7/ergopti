--- _shared/clipboard/engine/history_window.lua

--- ==============================================================================
--- MODULE: Clipboard History Window
--- DESCRIPTION:
--- What the window of the clipboard history does on macOS and Linux alike: binds
--- the page's session (page_session.lua) to the driver's window, tells the page of
--- each change and pastes what was chosen once the window closed.
---
--- FEATURES & RATIONALE:
--- 1. The destination is retained before the window opens: once it is there, the
---    window itself has the focus.
--- 2. A locked session is shown nothing and receives nothing: the lock is asked
---    when the window opens and again when the paste is due.
--- 3. A driver gives its ports, so nothing here knows a window nor a keyboard.
--- ==============================================================================

local M = {}

local Session = require("clipboard.engine.page_session")
local Timings = require("core.timing.engine.timings")

local LOG = Session.APP_ID
local MILLISECONDS = 1000

local PORTS = { "later", "destination", "insert", "copy", "keys", "base64", "close" }

--- Pastes once the window closed and the focus went back.
--- @param ports table
--- @param owner table
--- @param content table { text } or { picture, mime }
--- @return boolean scheduled
local function paste_later(ports, owner, content)
	local Logger, destination = ports.logger, owner.destination
	if destination == nil then
		Logger.warn(LOG, "Paste refused: nothing could receive it when the history opened.")
		return false
	end
	local delay = Timings.ms("ui", "hotstring_palette_insert_delay_ms") / MILLISECONDS
	local armed = ports.later(delay, function()
		-- Locked meanwhile: the keys would go to the lock screen.
		if ports.owner.is_away() then return end
		Logger.start(LOG, "Pasting from the clipboard history…")
		local ok, inserted = pcall(ports.insert, content, destination)
		-- The error of an insertion may quote what it was given.
		if ok and inserted then Logger.success(LOG, "Pasted from the clipboard history.")
		else Logger.warn(LOG, "What was chosen in the clipboard history could not be pasted.") end
	end)
	if not armed then return false end
	if ports.give_focus_back then ports.give_focus_back(destination) end
	return true
end

--- Tells the page of a change, once however many come together.
local function tell_changes(ports, owner, session)
	if not owner.ready or owner.telling then return end
	owner.telling = true
	ports.later(0, function()
		owner.telling = false
		if not session.closed then ports.window:send(owner, session:state()) end
	end)
end

--- The owner of a new window.
local function create(ports, service, rules, clean)
	local owner = { destination = ports.destination(), ready = false }
	local session = Session.new({
		service = service, rules = rules, clean = clean,
		keys = ports.keys, base64 = ports.base64, copy = ports.copy,
		locked = ports.owner.is_away,
		paste = function(content) return paste_later(ports, owner, content) end,
		send = function(state) ports.window:send(owner, state) end,
		cancel = function() ports.close(owner) end,
	})
	owner.session = {
		handle = function(_, payload)
			if payload == "ready" then owner.ready = true end
			return session:handle(payload)
		end,
		close = function()
			ports.owner.observe(nil)
			session:close()
		end,
	}
	ports.owner.observe(function() tell_changes(ports, owner, session) end)
	return owner
end

--- Gives a driver the function that opens its window.
--- @param ports table { window = its session_window, owner = its history_owner,
---   logger, later(seconds, fn) -> armed, destination() -> what will receive the
---   paste or nil, insert(content, destination) -> inserted, copy(content) ->
---   written, keys() -> see page_session.lua, base64(bytes), close(owner),
---   give_focus_back(destination)|nil }
--- @return function open Opens the history, or brings forward the window already
---   open; returns whether it did.
function M.opener(ports)
	for _, name in ipairs(PORTS) do
		if type(ports[name]) ~= "function" then error("The clipboard history window needs « " .. name .. " ».", 2) end
	end
	return function()
		local service, rules, clean = ports.owner.service()
		if not service then
			ports.logger.error(LOG, "The clipboard history cannot open: it did not start.")
			return false
		end
		if ports.owner.is_away() then
			ports.logger.warn(LOG, "The clipboard history does not open in a locked session.")
			return false
		end
		return ports.window:open(function() return create(ports, service, rules, clean) end)
	end
end

return M
