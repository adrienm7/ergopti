--- common/clipboard/engine/service.lua

--- ==============================================================================
--- MODULE: Clipboard History Service (Shared)
--- DESCRIPTION:
--- Keeps the history of copies alive on macOS and Linux: records what the
--- driver's watcher saw, forgets each copy on time, writes the history encrypted
--- shortly after a change, and reads it back at the start. The driver gives the
--- ports (clock, timers, files, key store, cipher, pictures); this module knows
--- no system. The Windows twin is clipboard/engine/service.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is written in clear: without a key from the system's store the
---    history stays in memory, and the page says why.
--- 2. A key store that does not answer is not one without a key: the file is
---    then left alone, and asked again when the window opens.
--- 3. The file is read in slices, so thousands of copies never hold the driver.
--- 4. Logs carry counts and reasons, never what was copied nor where.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local History = require("clipboard.engine.history")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Timings = require("core.timing.engine.timings")

local LOG = "clipboard.history"

--- The history's file and its folder of pictures, in the driver's state folder.
M.FILE = "history"
M.PICTURES = "pictures"

-- Several changes in a row are written once.
local HISTORY_SAVE_DELAY_SEC = Timings.sec("adapters", "clipboard_history_save_delay_ms")
-- What is decrypted before the driver breathes, in bytes, and for how long.
local SLICE_BYTES = Timings.count("adapters", "clipboard_history_slice")
local SLICE_PAUSE_SEC = Timings.sec("adapters", "clipboard_history_slice_pause_ms")
-- A timer never sleeps longer: a computer's clock may be set, or it may sleep.
local LONGEST_WAIT_SEC = Timings.sec("adapters", "clipboard_history_longest_wait_ms")
local SEPARATOR = "\n"
-- What a line of the file says of a copy; the rest is found again.
local FIELDS = { "id", "at", "text", "pinned", "name", "group", "rank", "sensitive", "app", "label", "picture" }
local BLANK = { text = "", pinned = false, name = "", group = "", rank = 0, sensitive = false, app = "", label = "" }

local MILLISECONDS = 1000
local PORTS = { "now", "after", "cancel", "random_bytes", "digest", "read", "write", "delete", "pictures", "keys",
	"cipher" }

local Service = {}
Service.__index = Service





-- ==========================
-- ==========================
-- ======= 1/ Opening =======
-- ==========================
-- ==========================

--- The time the port `now` answers, from the clock of a computer.
--- @param seconds number Since 1970, with a fraction or not.
--- @param microseconds integer|nil What comes after whole seconds.
--- @return integer milliseconds
function M.milliseconds(seconds, microseconds)
	return math.floor(seconds * MILLISECONDS) + math.floor((microseconds or 0) / MILLISECONDS)
end

--- Opens the service; nothing is read before `start`.
--- @param opts table { rules = decoded clipboard.json, settings = what the user
---   chose (see history.lua), enabled = boolean, on_change? = function(), ports:
---   now() -> milliseconds since 1970; after(seconds, fn) -> handle;
---   cancel(handle); random_bytes(count) -> bytes; digest(bytes) -> text;
---   read(name) -> text|nil; write(name, text) -> boolean; delete(name) -> boolean;
---   pictures = { list() -> ids, seal(id, bytes, key, done(ok)), open(id, key,
---   done(bytes|nil)), delete(id) };
---   keys = { get(done(key|nil, reason)), with "absent" when the store holds none,
---   set(key, done(ok)), forget(done(ok)) }; cipher(key) -> { seal(text) -> line,
---   open(line) -> text|nil } }
--- @return table service
function M.new(opts)
	if type(opts) ~= "table" then error("The clipboard history needs its ports.", 2) end
	for _, name in ipairs(PORTS) do
		if opts[name] == nil then error("The clipboard history needs its " .. name .. " port.", 2) end
	end
	local self = setmetatable({ ports = opts, enabled = opts.enabled == true, lines = {}, undo = {}, bytes = {},
		generation = 0, key = nil, cipher = nil, asking = false, loaded = false, reason = nil,
		-- Whether the last write failed, and whether the file holds copies the user had forgotten.
		unwritten = false, leftover = false }, Service)
	self.changed_port = opts.on_change or function() end
	self.history = History.new({ rules = opts.rules, settings = opts.settings,
		on_change = function(_, clip) self.lines[clip] = nil end })
	return self
end

--- Reads the history back. A second start is a defect of the caller.
function Service:start()
	if self.started then error("The clipboard history is already started.", 2) end
	self.started = true
	if self.enabled then return self:unlock() end
	-- Turned off while the driver was not running: what is left is forgotten now.
	if self.ports.read(M.FILE) or #self.ports.pictures.list() > 0 then self:forget() end
end

--- Asks the system's store for the key, and makes one when it holds none.
function Service:unlock()
	if self.key or self.asking or not self.enabled then return end
	self.asking = true
	local generation = self.generation
	local function settle(key, reason)
		if generation ~= self.generation then return end
		self.asking = false
		self.reason = reason
		if not key then
			Logger.warn(LOG, "The history stays in memory: the key store answered « %s ».", tostring(reason))
			self.changed_port()
			return
		end
		self.key, self.cipher = key, self.ports.cipher(key)
		self:load(generation)
	end
	self.ports.keys.get(function(key, reason)
		if type(key) == "string" and #key == Codec.KEY_BYTES then return settle(key, nil) end
		if reason ~= "absent" then return settle(nil, reason or "unavailable") end
		local made = self.ports.random_bytes(Codec.KEY_BYTES)
		if type(made) ~= "string" or #made ~= Codec.KEY_BYTES then return settle(nil, "random") end
		self.ports.keys.set(made, function(ok) settle(ok == true and made or nil, ok ~= true and "refused" or nil) end)
	end)
end





-- ===============================
-- ===============================
-- ======= 2/ Reading back =======
-- ===============================
-- ===============================

--- The copy a decrypted line tells, or nil.
local function clip_of(text)
	local ok, clip = pcall(Json.decode, text)
	if not ok or type(clip) ~= "table" or type(clip.id) ~= "number" or type(clip.at) ~= "number" then return nil end
	for name, usual in pairs(BLANK) do
		if clip[name] == nil then clip[name] = usual end
		if type(clip[name]) ~= type(usual) then return nil end
	end
	if clip.picture ~= nil and (type(clip.picture) ~= "table" or type(clip.picture.bytes) ~= "number") then return nil end
	return clip
end

--- Whether two copies are the same thing copied.
local function same(a, b)
	if a.picture or b.picture then
		return a.picture ~= nil and b.picture ~= nil and a.picture.digest == b.picture.digest
	end
	return a.text == b.text
end

--- Decrypts the file, a slice at a time, then puts its copies under those made since.
function Service:load(generation)
	local lines, found, read, refused = {}, {}, {}, 0
	-- What a deletion left behind is never read back: the next write takes its place.
	local kept = not self.leftover and self.ports.read(M.FILE) or ""
	for line in kept:gmatch("[^" .. SEPARATOR .. "]+") do lines[#lines + 1] = line end
	local at = 1
	local function finish()
		local earlier = {}
		for _, clip in ipairs(found) do
			local again = false
			for _, recent in ipairs(self.history.clips) do
				if same(clip, recent) then
					self.lines[recent] = nil
					again = true
					-- Copied again while the file was read: it keeps what the user made of it.
					recent.pinned = recent.pinned or clip.pinned
					recent.sensitive = recent.sensitive or clip.sensitive
					if recent.name == "" then recent.name = clip.name end
					if recent.group == "" then recent.group = clip.group end
				end
			end
			if not again then earlier[#earlier + 1] = clip end
		end
		self.history:restore(earlier)
		-- A copy read back is written again as it was, not encrypted again.
		for _, clip in ipairs(earlier) do self.lines[clip] = read[clip] end
		self.loaded = true
		if refused > 0 then Logger.warn(LOG, "%d line(s) of the history did not open and were dropped.", refused) end
		Logger.info(LOG, "History read: %d copy(ies).", #earlier)
		-- What was copied before the key came has its picture still to write.
		for id, bytes in pairs(self.bytes) do self:seal_picture(id, bytes) end
		self:changed()
	end
	local function slice()
		if generation ~= self.generation then return end
		local done = 0
		while at <= #lines and done < SLICE_BYTES do
			local text = self.cipher.open(lines[at])
			local clip = text and clip_of(text)
			if clip then
				found[#found + 1], read[clip] = clip, lines[at]
			else
				refused = refused + 1
			end
			done, at = done + #lines[at], at + 1
		end
		if at > #lines then return finish() end
		self.ports.after(SLICE_PAUSE_SEC, slice)
	end
	slice()
end





-- ==========================
-- ==========================
-- ======= 3/ Writing =======
-- ==========================
-- ==========================

--- The encrypted line of a copy, kept until the copy changes.
function Service:line(clip)
	local line = self.lines[clip]
	if line == nil then
		local told = {}
		for _, name in ipairs(FIELDS) do
			if clip[name] ~= BLANK[name] then told[name] = clip[name] end
		end
		line = self.cipher.seal(Json.encode(told))
		self.lines[clip] = line
	end
	return line
end

--- Writes the history now, when it can be written at all.
--- @return boolean written
function Service:save()
	if self.saving then self.ports.cancel(self.saving) end
	self.saving = nil
	if not self.loaded then return false end
	local lines, named = {}, {}
	for _, clip in ipairs(self.history.clips) do
		lines[#lines + 1] = self:line(clip)
		if clip.picture then named[clip.id] = true end
	end
	for _, clip in ipairs(self.undo) do named[clip.id] = true end
	local written = self.ports.write(M.FILE, table.concat(lines, SEPARATOR))
	self.unwritten = not written
	if written then
		self.leftover = false
	else
		Logger.error(LOG, "The history could not be written.")
	end
	-- A picture no copy names is not kept, on the disk nor in memory.
	for _, id in ipairs(self.ports.pictures.list()) do
		if not named[id] then self.ports.pictures.delete(id) end
	end
	return written
end

--- Waits for the next copy to leave, no longer.
function Service:wait()
	if self.waiting then self.ports.cancel(self.waiting) end
	self.waiting = nil
	local ends = self.history:next_end()
	if not ends then return end
	local seconds = math.min(math.max((ends - self.ports.now()) / MILLISECONDS, SLICE_PAUSE_SEC), LONGEST_WAIT_SEC)
	self.waiting = self.ports.after(seconds, function()
		self.waiting = nil
		self:tidy()
	end)
end

--- Forgets what is past its time.
function Service:tidy()
	if #self.history:tidy(self.ports.now()) > 0 then self:changed() else self:wait() end
end

--- Something changed: it is written soon, and the page may be told.
function Service:changed()
	self.history:tidy(self.ports.now())
	self.history:bound()
	local kept = {}
	for _, clip in ipairs(self.history.clips) do kept[clip.id] = true end
	for _, clip in ipairs(self.undo) do kept[clip.id] = true end
	for id in pairs(self.bytes) do
		if not kept[id] then self.bytes[id] = nil end
	end
	if self.loaded and not self.saving then
		self.saving = self.ports.after(HISTORY_SAVE_DELAY_SEC, function()
			self.saving = nil
			self:save()
		end)
	end
	self:wait()
	self.changed_port()
end

--- Writes what is left and stops the timers.
function Service:stop()
	if self.saving or self.unwritten then self:save() end
	if self.waiting then self.ports.cancel(self.waiting) end
	self.waiting, self.started = nil, false
	self.generation = self.generation + 1
end





-- ===========================
-- ===========================
-- ======= 4/ Pictures =======
-- ===========================
-- ===========================

--- Encrypts a picture to its file; its bytes stay in memory until they are there.
function Service:seal_picture(id, bytes)
	if not self.loaded then return end
	local generation = self.generation
	self.ports.pictures.seal(id, bytes, self.key, function(ok)
		if generation ~= self.generation then
			-- Everything was forgotten meanwhile: this file must not outlive it.
			self.ports.pictures.delete(id)
			return
		end
		if ok then self.bytes[id] = nil
		else Logger.error(LOG, "A copied picture could not be written; it stays in memory.") end
	end)
end

--- Gives the bytes of a picture.
--- @param id number
--- @param done function Receives the bytes, or nil.
function Service:picture(id, done)
	if self.bytes[id] then return done(self.bytes[id]) end
	local clip = self.history:find(id)
	if not clip or not clip.picture or not self.key then return done(nil) end
	self.ports.pictures.open(id, self.key, function(bytes)
		if not bytes then Logger.warn(LOG, "A copied picture did not open.") end
		done(bytes)
	end)
end





-- =============================
-- =============================
-- ======= 5/ What comes =======
-- =============================
-- =============================

--- Records a text the watcher saw.
--- @param text string
--- @param place table See history.lua `copy`.
--- @return boolean kept
function Service:copied(text, place)
	if not self.enabled or not self.history:copy(text, place, self.ports.now()) then return false end
	self:changed()
	return true
end

--- Records a picture the watcher saw.
--- @param picture table { mime, data = its bytes }
--- @param place table
--- @return boolean kept
function Service:copied_picture(picture, place)
	if not self.enabled or not self.history:takes(place) then return false end
	local clip = self.history:copy_picture({ mime = picture.mime, bytes = #picture.data,
		digest = self.ports.digest(picture.data) }, place, self.ports.now())
	if not clip then return false end
	self.bytes[clip.id] = picture.data
	self:seal_picture(clip.id, picture.data)
	self:changed()
	return true
end

--- Applies the user's settings; turned off, the history is forgotten.
--- @param enabled boolean
--- @param settings table See history.lua.
function Service:configure(enabled, settings)
	self.history:configure(settings)
	local was = self.enabled
	self.enabled = enabled == true
	if not self.enabled then
		if was then self:forget() end
		return
	end
	self:unlock()
	self:changed()
end

--- Changes one copy (see history.lua `patch`).
--- @return boolean changed
function Service:patch(id, changes)
	if not self.history:patch(id, changes) then return false end
	self:changed()
	return true
end

--- Removes copies, which `restore` can put back until the next removal.
--- @param ids table
function Service:remove(ids)
	self.undo = self.history:remove(ids)
	self:changed()
end

--- Removes all but the pinned copies.
function Service:clear()
	self.undo = self.history:clear()
	self:changed()
end

--- Puts back what was removed last.
function Service:restore()
	local removed = self.undo
	self.undo = {}
	self.history:restore(removed)
	self:changed()
end

--- The window closed: what was removed is gone for good.
function Service:settle()
	if #self.undo == 0 then return end
	self.undo = {}
	self:changed()
end

--- Forgets everything, the pinned copies and the key included.
function Service:forget()
	self.generation = self.generation + 1
	for _, handle in pairs({ self.saving or false, self.waiting or false }) do
		if handle then self.ports.cancel(handle) end
	end
	self.saving, self.waiting = nil, nil
	self.history.clips, self.undo, self.bytes, self.lines = {}, {}, {}, {}
	self.key, self.cipher, self.loaded, self.asking, self.reason = nil, nil, false, true, nil
	local gone = self.ports.delete(M.FILE)
	self.leftover, self.unwritten = not gone, false
	for _, id in ipairs(self.ports.pictures.list()) do gone = self.ports.pictures.delete(id) and gone end
	if not gone then Logger.error(LOG, "A file of the forgotten history could not be deleted.") end
	local generation = self.generation
	self.ports.keys.forget(function(ok)
		if ok ~= true then Logger.warn(LOG, "The key of the forgotten history could not be removed from its store.") end
		if generation ~= self.generation then return end
		self.asking = false
		self:unlock()
	end)
	Logger.info(LOG, "The clipboard history was forgotten.")
	self.changed_port()
end

--- What the page and the menu say of the history.
--- @return table { count, letters, pictures, bytes, stored = whether it is written,
---   reason? = why it is not }
function Service:usage()
	local usage = self.history:usage()
	usage.stored, usage.reason = self.key ~= nil, self.reason
	return usage
end

return M
