--- _shared/clipboard/engine/page_session.lua

--- ==============================================================================
--- MODULE: Clipboard History Session (Shared)
--- DESCRIPTION:
--- The page contract of the clipboard history (_shared/ui/clipboard_history)
--- for the macOS and Linux hosts; the Windows host answers the same messages
--- (clipboard/ui/clipboard_history.ahk). The page chooses and shows; the service
--- owns the copies, and the host inserts, copies and closes.
---
--- FEATURES & RATIONALE:
--- 1. A session is one window: a message with another token is refused.
--- 2. The page holds at most the beginning of a long copy: it asks for a whole
---    one by its id, and only a part or a cleaned link comes back as text.
--- 3. A locked session is given nothing: the window closes.
--- ==============================================================================

local M = {}

local TextUtils = require("core.text.engine.utils_core")

M.APP_ID = "clipboard_history"
M.BRIDGE_NAME = "clipboard_history_bridge"

local REQUIRED = { "service", "rules", "keys", "locked", "base64", "paste", "copy", "send", "cancel" }

local Session = {}
Session.__index = Session
local _serial = 0

--- Opens one session.
--- @param opts table { service = service.lua's, rules = decoded clipboard.json,
---   clean = whether links lose their trackers, keys() -> { modifier, modifier_label,
---   digits? }, locked() -> boolean, base64(bytes) -> text, paste(content) and
---   copy(content) -> committed, with content { text } or { picture = bytes, mime },
---   send(state), for an answer that comes later, cancel() }
--- @return table session
function M.new(opts)
	if type(opts) ~= "table" then error("The clipboard history needs its ports.", 2) end
	for _, name in ipairs(REQUIRED) do
		if opts[name] == nil then error("The clipboard history needs its " .. name .. " port.", 2) end
	end
	_serial = _serial + 1
	return setmetatable({ token = M.APP_ID .. "-" .. _serial, ports = opts, closed = false }, Session)
end

--- The state the page receives.
--- @param notice string|nil The key of a sentence to say.
--- @return table state
function Session:state(notice)
	local most, clips = self.ports.rules.partsUpTo, {}
	for index, clip in ipairs(self.ports.service.history.clips) do
		local length = TextUtils.utf8_len(clip.text)
		clips[index] = { id = clip.id, at = clip.at, pinned = clip.pinned, name = clip.name, group = clip.group,
			rank = clip.rank, sensitive = clip.sensitive, app = clip.app, label = clip.label, length = length,
			text = length > most and TextUtils.utf8_sub(clip.text, 1, most) or clip.text,
			picture = clip.picture and { mime = clip.picture.mime, bytes = clip.picture.bytes } or nil }
	end
	return { session = self.token, clips = clips, usage = self.ports.service:usage(), clean = self.ports.clean == true,
		undo = #self.ports.service.undo, keys = self.ports.keys(), notice = notice }
end

--- What the chosen copies are together, once every one is still there.
--- @param payload table { items, join }
--- @param done function Receives { text } or { picture, mime }, or nil.
function Session:content(payload, done)
	if type(payload.items) ~= "table" or #payload.items == 0 or type(payload.join) ~= "string" then return done(nil) end
	local texts = {}
	for index, item in ipairs(payload.items) do
		if type(item) ~= "table" then return done(nil) end
		if type(item.text) == "string" then
			texts[index] = item.text
		else
			local clip = self.ports.service.history:find(item.id)
			if not clip then return done(nil) end
			if clip.picture then
				-- A picture is given alone: no text can join it to another.
				if #payload.items > 1 then return done(nil) end
				return self.ports.service:picture(clip.id, function(bytes)
					done(bytes and { picture = bytes, mime = clip.picture.mime } or nil)
				end)
			end
			texts[index] = clip.text
		end
	end
	done({ text = table.concat(texts, payload.join) })
end

--- Pastes or copies, then closes the window.
function Session:give(payload)
	local waiting = true
	self:content(payload, function(content)
		if self.closed then return end
		if not content or self.ports[payload.action](content) ~= true then
			self.ports.send(self:state("clipboard_history.refused"))
			return
		end
		self.closed = true
		-- An answer that comes later (a picture read from the disk) closes the window itself.
		if not waiting then self.ports.cancel() end
	end)
	waiting = false
	return nil, self.closed
end

function Session:show_picture(payload)
	local id = payload.id
	local clip = self.ports.service.history:find(id)
	if not clip or not clip.picture then return nil, false end
	self.ports.service:picture(id, function(bytes)
		if self.closed or self.ports.locked() then return end
		self.ports.send({ session = self.token, picture = { id = id,
			url = bytes and ("data:" .. clip.picture.mime .. ";base64," .. self.ports.base64(bytes)) or "" } })
	end)
	return nil, false
end

--- The changes a message may ask of a copy.
local function changes_of(payload)
	local changes = {}
	if type(payload.pinned) == "boolean" then changes.pinned = payload.pinned end
	if type(payload.name) == "string" then changes.name = payload.name end
	if type(payload.group) == "string" then changes.group = payload.group end
	return changes
end

local HANDLERS = {
	paste = Session.give,
	copy = Session.give,
	picture = Session.show_picture,
	patch = function(self, payload)
		self.ports.service:patch(payload.id, changes_of(payload))
		return self:state(), false
	end,
	remove = function(self, payload)
		if type(payload.ids) ~= "table" then return nil, false end
		self.ports.service:remove(payload.ids)
		return self:state(), false
	end,
	clear = function(self)
		self.ports.service:clear()
		return self:state(), false
	end,
	undo = function(self)
		self.ports.service:restore()
		return self:state(), false
	end,
	forget = function(self)
		self.ports.service:forget()
		return self:state("clipboard_history.forgotten"), false
	end,
}

--- Handles one page message.
--- @param payload any "ready", or { action, session, … } (design page clipboard-history.md).
--- @return table|nil reply The state to push to the page.
--- @return boolean close Whether the host closes the window.
function Session:handle(payload)
	if self.closed then return nil, false end
	if self.ports.locked() then
		self.closed = true
		return nil, true
	end
	if payload == "ready" then
		self.ports.service:unlock()
		self.ports.service:tidy()
		local state = self:state()
		-- The page reads its own rules from the same file, handed once.
		state.rules = self.ports.rules
		return state, false
	end
	if type(payload) ~= "table" then return nil, false end
	-- The page may close before its first state arrived: it has no token yet.
	if payload.action == "cancel" and (payload.session == self.token or payload.session == "") then
		self.closed = true
		return nil, true
	end
	local handler = HANDLERS[payload.action]
	if payload.session ~= self.token or not handler then return nil, false end
	return handler(self, payload)
end

--- Ends the session: later messages are refused, and what was removed is gone.
function Session:close()
	self.closed = true
	self.ports.service:settle()
end

return M
