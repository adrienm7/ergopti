--- common/dictionary/engine/word_files.lua

--- ==============================================================================
--- MODULE: Word Files Of A Computer (Shared)
--- DESCRIPTION:
--- Keeps on this computer the words of the languages the user writes, as the
--- phone does (Languages.java): the file a release publishes for each
--- (common/dictionary/data/word_downloads.json), downloaded once, checked
--- before it is kept, unpacked into a file named after its digest
--- (common/dictionary/engine/words/packed.lua).
---
--- FEATURES & RATIONALE:
--- 1. Checked before it exists: the file is downloaded into a name of its own,
---    its size and SHA-256 are compared with the release's, it is unpacked, and
---    only then renamed into place. A file in place is therefore whole.
--- 2. One download at a time, in the order the languages are chosen, and never
---    twice the same: a language asked again while it comes waits for it.
--- 3. The words of an earlier version stay in use until the new ones are in
---    place, then leave; those of a language no longer written leave at once.
--- 4. Every effect is a dependency, so the suite replays the whole transaction
---    without network or disk; the file is unpacked in Lua (data/inflate.lua),
---    a slice per loop turn, so no computer needs a program for it.
--- 5. A build that no release publishes downloads nothing: its tag is nil.
--- 6. A download that failed is asked for again later, as long as its language is
---    written: a computer started without a network gets its words afterwards.
--- 7. A release puts its files up after the application can be installed: the
---    first time the server has no file for a language, it is not published yet,
---    a warning; still missing at a later try, it is a fault.
--- 8. Two kinds (packed.lua): the words, packed, and the next-word model, kept
---    as it comes; each has its own object, its own names and its own queue.
--- ==============================================================================

local M = {}
local Files = {}
Files.__index = Files

local Logger = require("core.logger.engine.shim")
local Packed = require("dictionary.engine.words.packed")
local Inflate = require("dictionary.engine.words.data.inflate")

local LOG = "dictionary.word_files"

--- Why a system gives up a download it started: nothing would tell when it ends.
M.UNFOLLOWED = "the end of the download could not be followed"

--- What a server answers for a file it does not have.
local NOT_FOUND = 404

--- What a file is named while it comes, then once unpacked, beside the name it takes once checked.
local PART = ".part"
local PACKED = ".gz"

--- @param deps table { dir, kind = Packed.WORDS or Packed.MODELS, offers = its offers for this version,
---   list(dir) -> names|nil, ensure_dir(dir) -> boolean,
---   fetch(url, path, bytes, done(ok, why, offline, status)), size(path) -> bytes|nil, sha256(path, done(digest, why)),
---   read(path) -> bytes|nil, write(path, bytes) -> boolean, defer(fn) runs fn on a later loop turn,
---   later(fn) runs fn once, when a failed download may be asked for again,
---   rename(from, to) -> ok, why,
---   delete(path) -> boolean, arrived(code) told once the words of a language are in place }
--- @return table
function M.new(deps)
	for _, name in ipairs({ "list", "ensure_dir", "fetch", "size", "sha256", "read", "write", "defer", "later", "rename", "delete",
		"arrived" }) do
		if type(deps[name]) ~= "function" then error("word files: the " .. name .. " dependency", 2) end
	end
	if type(deps.dir) ~= "string" or deps.dir:sub(1, 1) ~= "/" then error("word files: an absolute folder", 2) end
	if type(deps.offers) ~= "table" then error("word files: the offers of this version", 2) end
	if deps.kind ~= Packed.WORDS and deps.kind ~= Packed.MODELS then error("word files: a kind of packed.lua", 2) end
	local offered = {}
	for _, offer in ipairs(deps.offers) do offered[offer.code] = offer end
	return setmetatable({ deps = deps, kind = deps.kind, offered = offered, queue = {}, running = nil,
		wanted = nil, retrying = false, refused = {}, awaited = {}, on_failure = function() end }, Files)
end

--- The files of a language on this computer, by name.
function Files:names_of(code)
	local out = {}
	for _, name in ipairs(self.deps.list(self.deps.dir) or {}) do
		if self.kind.holds(name, code) then out[#out + 1] = name end
	end
	table.sort(out)
	return out
end

--- The words of a language on this computer, those of an earlier version included, or nil.
--- @return string|nil path
function Files:stored(code)
	local offer = self.offered[code]
	local names = self:names_of(code)
	for _, name in ipairs(names) do
		if offer and name == offer.name then return self.deps.dir .. "/" .. name end
	end
	return names[1] and self.deps.dir .. "/" .. names[1] or nil
end

--- Whether the words of a language are on this computer, or come.
--- @return boolean
function Files:expects(code)
	return self.offered[code] ~= nil or self:stored(code) ~= nil
end

--- Whether the words of a language are not here because their last download failed; they are asked for again.
--- @return boolean
function Files:failed(code)
	return self.refused[code] ~= nil and self:stored(code) == nil
end

--- @param listener function Told after each download that failed.
function Files:follow_failures(listener)
	self.on_failure = listener
end

--- Asks again later for the words still missing, once for every download that fails meanwhile.
function Files:retry()
	if self.retrying then return end
	self.retrying = true
	self.deps.later(function()
		self.retrying = false
		if self.wanted then self:sync(self.wanted) end
	end)
end

--- No language is written for now: nothing more is asked for, the files stay.
function Files:stop()
	self.wanted, self.queue = nil, {}
end

--- Deletes the words of a language, but one file.
function Files:clear(code, but)
	for _, name in ipairs(self:names_of(code)) do
		if name ~= but and not self.deps.delete(self.deps.dir .. "/" .. name) then
			Logger.error(LOG, "The earlier %s %s could not be deleted.", self.kind.what, name)
		end
	end
end

--- Says why the words of a language did not come, once for each reason.
--- @param offline boolean|nil Whether the computer has no network, which is no fault.
--- @param status integer|nil What the server answered, when it did.
function Files:tell(code, why, offline, status)
	if status == NOT_FOUND and not self.awaited[code] then
		-- Kept until the application ends; the next answer says whether the file came meanwhile.
		self.awaited[code] = true
		Logger.warn(LOG, "The %s of %s %s not published yet; %s asked for again later.", self.kind.what, code,
			self.kind.are, self.kind.again)
		-- Not the reason itself: the same answer again is told.
		self.refused[code] = ""
		return
	end
	-- Without a network there is nothing to fix, and a failure already told is not told at each retry.
	local report = self.refused[code] == why and Logger.debug or offline and Logger.info or Logger.error
	self.refused[code] = why
	report(LOG, "The %s of %s %s not downloaded: %s.", self.kind.what, code, self.kind.were, why)
end

--- Ends the download in progress and starts the next one.
--- @param offline boolean|nil See tell(), as status.
function Files:finish(offer, ok, why, offline, status)
	local part = self.deps.dir .. "/" .. offer.name .. PART
	-- What is left of a failed download; neither exists after a success.
	self.deps.delete(part .. PACKED)
	self.deps.delete(part)
	if ok then
		self:clear(offer.code, offer.name)
		Logger.success(LOG, "%s of %s in place (%d bytes downloaded).", self.kind.title, offer.code, offer.bytes)
		self.refused[offer.code] = nil
		self.deps.arrived(offer.code)
	else
		self:tell(offer.code, tostring(why), offline, status)
		self:retry()
		self.on_failure()
	end
	self.running = nil
	self:next()
end

--- Checks, unpacks and puts in place the file a download wrote.
function Files:check(offer, coming)
	if self.deps.size(coming) ~= offer.bytes then
		self:finish(offer, false, "the file is not " .. offer.bytes .. " bytes")
		return
	end
	self.deps.sha256(coming, function(digest, why)
		if digest ~= offer.sha256 then
			self:finish(offer, false, "its SHA-256 differs: " .. tostring(why or digest))
			return
		end
		if self.kind.packed then self:unpack(offer, coming) return end
		local renamed, rename_why = self.deps.rename(coming, self.deps.dir .. "/" .. offer.name)
		self:finish(offer, renamed, rename_why)
	end)
end

--- Unpacks a checked file a slice per loop turn (data/inflate.lua), then puts it in place.
function Files:unpack(offer, coming)
	local packed = self.deps.read(coming)
	if not packed then self:finish(offer, false, "the file downloaded cannot be read") return end
	local routine = coroutine.create(function() return Inflate.gunzip(packed, Packed.UNPACKED_MOST, coroutine.yield) end)
	local function slice()
		local resumed, text = coroutine.resume(routine)
		if not resumed then self:finish(offer, false, text) return end
		if coroutine.status(routine) ~= "dead" then self.deps.defer(slice) return end
		local part = coming:sub(1, -#PACKED - 1)
		if not self.deps.write(part, text) then self:finish(offer, false, "the words cannot be written") return end
		local renamed, rename_why = self.deps.rename(part, self.deps.dir .. "/" .. offer.name)
		self:finish(offer, renamed, rename_why)
	end
	slice()
end

--- Starts the next download waiting, if none runs.
function Files:next()
	if self.running then return end
	local offer = table.remove(self.queue, 1)
	if not offer then return end
	self.running = offer
	if not self.deps.ensure_dir(self.deps.dir) then
		self:finish(offer, false, "the folder " .. self.deps.dir .. " cannot be made")
		return
	end
	local coming = self.deps.dir .. "/" .. offer.name .. PART .. (self.kind.packed and PACKED or "")
	Logger.start(LOG, "Downloading the %s of %s (%d bytes)…", self.kind.what, offer.code, offer.bytes)
	self.deps.fetch(offer.url, coming, offer.bytes, function(ok, why, offline, status)
		if not ok then self:finish(offer, false, why, offline, status) return end
		self:check(offer, coming)
	end)
end

--- Makes the files follow the languages the user writes: the missing ones start to come, the others leave.
--- @param codes table The languages written, in the order chosen.
function Files:sync(codes)
	self.wanted = codes
	local wanted = {}
	for _, code in ipairs(codes) do wanted[code] = true end
	for code in pairs(self.offered) do
		if not wanted[code] then self:clear(code, nil) end
	end
	for _, code in ipairs(codes) do
		local offer = self.offered[code]
		local waiting = self.running == offer
		for _, queued in ipairs(self.queue) do waiting = waiting or queued == offer end
		if offer and not waiting and self:stored(code) ~= self.deps.dir .. "/" .. offer.name then
			self.queue[#self.queue + 1] = offer
		end
	end
	self:next()
end

return M
