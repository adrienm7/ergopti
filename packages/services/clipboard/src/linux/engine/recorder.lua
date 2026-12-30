--- clipboard/engine/recorder.lua

--- ==============================================================================
--- MODULE: Clipboard Recorder (Linux)
--- DESCRIPTION:
--- Decides what of the clipboard's changes is something the user copied, and hands
--- it to the history. It is told of each change (selection_watch.lua), reads what
--- is offered, then the content, and refuses everything that is not the user's own
--- copy or that must not be kept.
---
--- FEATURES & RATIONALE:
--- 1. Never a password manager's: its application, and the mark password managers
---    put on a copy, are checked before the content is asked for, and the mark
---    again after, since another copy may have come in between.
--- 2. Never Ergopti's own use (own_use.lua). The user's clipboard it gives back
---    after a paste is not a new copy either, unless it was too quick to be seen
---    the first time.
--- 3. What was refused stays refused: Ergopti giving a password back after a paste
---    does not make it a copy of the application then in front.
--- 4. Only digests are kept to compare; logs say why, never what.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local OwnUse = require("clipboard.adapters.own_use")
local Reader = require("clipboard.adapters.selection_reader")
local Timings = require("core.timing.engine.timings")
local Utf8 = require("core.lifecycle.engine.compat.utf8")

local LOG = "clipboard.recorder"

-- An application may announce one copy as several changes, and the driver's own
-- use ends within this time.
local SETTLE_SEC = Timings.sec("adapters", "clipboard_history_settle_ms")
-- The most bytes one character takes in UTF-8.
local LONGEST_CHARACTER = 4
-- The heaviest picture read when the user set no limit.
local HEAVIEST_PICTURE_BYTES = Timings.count("limits", "clipboard_picture_bytes")

local Recorder = {}
Recorder.__index = Recorder

--- Opens a recorder.
--- @param ports table { service = clipboard/engine/service.lua's, reader =
---   selection_reader.lua's, place() -> { app, label, secure, password, private },
---   locked(done(boolean)), after(seconds, fn) -> handle, cancel(handle) }
--- @return table recorder { begin, changed, stop }
function M.new(ports)
	return setmetatable({ ports = ports, reading = false, again = false, stopped = false,
		-- What the clipboard held before the watch, until something is copied.
		before = nil,
		-- The digest of the last copy of another application, and whether it was refused.
		last = nil, refused = false }, Recorder)
end





-- ==========================
-- ==========================
-- ======= 1/ Reading =======
-- ==========================
-- ==========================

--- Reads the clipboard's content after its offered formats.
--- @param done function Receives (content, picture), or nil and why: "concealed",
---   "nothing", "unreadable" or "refused".
function Recorder:read(done)
	local reader, settings = self.ports.reader, self.ports.service.history.settings
	reader.offers(function(offers)
		if self.stopped then return end
		if not offers then return done(nil, "unreadable") end
		if offers.concealed then return done(nil, "concealed") end
		local picture = not offers.text
		if picture and not offers.picture then return done(nil, "nothing") end
		if picture and not settings.pictures then return done(nil, "refused") end
		local function content(bytes)
			if self.stopped then return end
			if not bytes then return done(nil, "unreadable") end
			-- Another application may have copied while this one was read.
			reader.offers(function(now)
				if self.stopped then return end
				if not now or now.concealed then return done(nil, "concealed") end
				done(bytes, picture)
			end)
		end
		if picture then
			reader.picture(settings.pictureSize > 0 and settings.pictureSize or HEAVIEST_PICTURE_BYTES, content)
		else
			reader.text(settings.longest * LONGEST_CHARACTER, content)
		end
	end)
end

--- Looks at what the clipboard already holds, which is not copied now.
function Recorder:begin()
	OwnUse.follow(true)
	self.reading = true
	self:read(function(content, picture)
		self.before, self.refused = content and OwnUse.digest(content) or nil, true
		self:finish()
		Logger.debug(LOG, "The clipboard held %s before.", content and (picture and "a picture" or "a text") or "nothing to compare")
	end)
end

--- One read is over; a change that came meanwhile is looked at now.
function Recorder:finish()
	self.reading = false
	if self.again then
		self.again = false
		self:settle()
	end
end





-- ==========================
-- ==========================
-- ======= 2/ Judging =======
-- ==========================
-- ==========================

--- The clipboard changed.
function Recorder:changed()
	if self.stopped then return end
	-- Where it was copied is known now: the user may already be leaving.
	self.place = self.ports.place()
	self:settle()
end

--- Waits for the change to be over, then looks at it.
function Recorder:settle()
	if self.timer then self.ports.cancel(self.timer) end
	self.timer = self.ports.after(SETTLE_SEC, function()
		self.timer = nil
		if self.reading then self.again = true else self:judge() end
	end)
end

--- Another application's copy that is not kept.
function Recorder:refuse(reason)
	self.last, self.refused, self.before = nil, true, nil
	OwnUse.replaced()
	Logger.debug(LOG, "A copy was not kept: %s.", reason)
	self:finish()
end

--- Decides about what the clipboard holds now.
function Recorder:judge()
	if OwnUse.is_probing() then
		-- The application answers the driver's own Ctrl+C. A slow answer may stay
		-- on the clipboard: giving it back later does not make it the user's.
		self.refused = true
		return
	end
	self.reading = true
	-- It may have left the front since, or come to it: either is enough.
	local place, now = self.place, self.ports.place()
	if place.secure or now.secure then return self:refuse("a password manager is in front") end
	local generation = OwnUse.generation()
	self.ports.locked(function(locked)
		if self.stopped then return end
		place.locked = locked
		if not self.ports.service.history:takes(place) then return self:refuse("nothing is kept from there") end
		self:read(function(content, picture)
			if generation ~= OwnUse.generation() then
				-- The driver used the clipboard meanwhile: what was read may be its own.
				self.again = true
				return self:finish()
			end
			if not content then return self:refuse(picture) end
			self:keep(content, picture, place)
		end)
	end)
end

--- Keeps a content, once it is known to be a new copy of the user.
function Recorder:keep(content, picture, place)
	local digest = OwnUse.digest(content)
	local kind = OwnUse.kind_of(digest)
	local known = self.before == digest or kind == OwnUse.KIND.WRITTEN
		or kind == OwnUse.KIND.RESTORED and (self.refused or self.last == digest)
	if known then return self:finish() end
	self.before, self.last, self.refused = nil, digest, false
	OwnUse.replaced()
	local kept
	if picture then
		kept = self.ports.service:copied_picture({ mime = Reader.PICTURE, data = content }, place)
	else
		-- A program may announce text and give anything: what is not text cannot be shown.
		kept = Utf8.len(content) ~= nil and self.ports.service:copied(content, place)
	end
	Logger.debug(LOG, "A copied %s was %s.", picture and "picture" or "text", kept and "kept" or "left out")
	self:finish()
end

--- Stops; a read under way is dropped.
function Recorder:stop()
	if not self.stopped then OwnUse.follow(false) end
	self.stopped = true
	if self.timer then self.ports.cancel(self.timer) end
	self.timer = nil
	self.ports.reader.cancel()
end

return M
