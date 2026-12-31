--- common/clipboard/engine/history.lua

--- ==============================================================================
--- MODULE: Clipboard History (Shared)
--- DESCRIPTION:
--- What the history of copies keeps, for how long, and what the user makes of
--- it, on macOS and Linux; Windows holds the same rules in
--- clipboard/engine/history.ahk. Pure: the watcher says what was copied and
--- when, the store writes what changed. Every number comes from clipboard.json
--- and from the settings, which hold the only defaults.
--- The vectors of the clipboard package (history_vectors.json) prove both.
---
--- FEATURES & RATIONALE:
--- 1. A copy made again moves first and keeps its pin, name, group and rank;
---    it stays sensitive if it was once.
--- 2. A pinned copy never leaves by itself, but turning the history off
---    forgets it too.
--- 3. Sizes count code points: an emoji is one character on every system.
--- ==============================================================================

local M = {}

local Pattern = require("clipboard.engine.pattern")
local TextUtils = require("core.text.engine.utils_core")

local MS_IN_A_MINUTE = 60000
local DAY_MS = 86400000

-- The white space of Unicode past ASCII, in UTF-8.
local SPACES = { ["\194\133"] = true, ["\194\160"] = true, ["\225\154\128"] = true, ["\226\128\168"] = true,
	["\226\128\169"] = true, ["\226\128\175"] = true, ["\226\129\159"] = true, ["\227\128\128"] = true }
for byte = 0x80, 0x8A do SPACES["\226\128" .. string.char(byte)] = true end

-- Every setting of a history, and the type of its value.
local SETTINGS = { days = "number", longest = "number", most = "number", heaviest = "number", codeMinutes = "number",
	sensitiveMinutes = "number", private = "boolean", pictures = "boolean", pictureCount = "number",
	pictureDays = "number", pictureSize = "number", pictureTotal = "number" }

local History = {}
History.__index = History





-- ========================
-- ========================
-- ======= 1/ Texts =======
-- ========================
-- ========================

--- The text without the Unicode white space at both ends.
--- @param text string
--- @return string
function M.trim(text)
	local from, to = 1, #text
	while from <= to do
		local char = text:match("^[%z\1-\127\194-\244][\128-\191]*", from)
		if not char or not (SPACES[char] or char:find("^%s$")) then break end
		from = from + #char
	end
	while to >= from do
		local start = to
		while start > from and text:byte(start) >= 0x80 and text:byte(start) < 0xC0 do start = start - 1 end
		local char = text:sub(start, to)
		if not (SPACES[char] or char:find("^%s$")) then break end
		to = start - 1
	end
	return text:sub(from, to)
end

--- Opens an empty history.
--- @param opts table { rules = decoded clipboard.json, settings = what the user
---   chose, every one (settings.lua reads them), on_change? = function(kind, clip) with kind "kept" (added or
---   changed) or "gone" }
--- @return table history
function M.new(opts)
	if type(opts) ~= "table" or type(opts.rules) ~= "table" then error("The clipboard history needs its rules.", 2) end
	local self = setmetatable({ clips = {}, settings = {}, codes = {}, last_id = 0,
		meaning = opts.rules.meaning, code_longest = opts.rules.codeLongest,
		on_change = opts.on_change or function() end }, History)
	self.codes[1] = Pattern.compile(opts.rules.kinds.code.pattern)
	for _, part in ipairs(opts.rules.parts) do
		if part.kind == "code" then self.codes[#self.codes + 1] = Pattern.compile(part.pattern) end
	end
	if type(opts.settings) ~= "table" then error("The clipboard history needs its settings.", 2) end
	self:configure(opts.settings)
	for name in pairs(SETTINGS) do
		if self.settings[name] == nil then error("The clipboard history needs its setting " .. name .. ".", 2) end
	end
	return self
end

--- Changes some settings; a name the rules do not know is a defect.
--- @param changes table
function History:configure(changes)
	for name, value in pairs(changes) do
		if type(value) ~= SETTINGS[name] then error("Unknown clipboard setting or value: " .. tostring(name), 2) end
		self.settings[name] = value
	end
end





-- =========================
-- =========================
-- ======= 2/ Limits =======
-- =========================
-- =========================

--- Whether a copy is a code a site sends, which leaves sooner.
--- @param clip table
--- @return boolean
function History:is_code(clip)
	if clip.code == nil then
		clip.code = false
		if clip.picture == nil and TextUtils.utf8_len(clip.text) < self.code_longest then
			local text = M.trim(clip.text)
			for _, whole in ipairs(self.codes) do
				if whole(text) then clip.code = true end
			end
		end
	end
	return clip.code
end

--- The moment a copy leaves, math.huge for one that stays.
--- @param clip table
--- @return number at In milliseconds.
function History:end_of(clip)
	local settings, meaning = self.settings, self.meaning
	local function after(minutes) return minutes == meaning.never and -math.huge or clip.at + minutes * MS_IN_A_MINUTE end
	if settings.days == meaning.nothing then return -math.huge end
	if clip.pinned then return math.huge end
	if clip.sensitive and settings.sensitiveMinutes ~= meaning.likeOthers then return after(settings.sensitiveMinutes) end
	local ends = settings.days > 0 and clip.at + settings.days * DAY_MS or math.huge
	if clip.picture and settings.pictureDays > 0 then ends = math.min(ends, clip.at + settings.pictureDays * DAY_MS) end
	if settings.codeMinutes ~= meaning.likeOthers and self:is_code(clip) then ends = math.min(ends, after(settings.codeMinutes)) end
	return ends
end

--- The next moment a copy leaves, so that the host waits for it and no longer.
--- @return number|nil at In milliseconds, nil when none leaves by itself.
function History:next_end()
	local soonest = math.huge
	for _, clip in ipairs(self.clips) do soonest = math.min(soonest, self:end_of(clip)) end
	return soonest < math.huge and soonest or nil
end

--- Takes out the copies a test chooses, in place.
--- @param chosen function clip -> boolean
--- @return table removed The last copied first.
function History:take(chosen)
	local kept, removed = {}, {}
	for _, clip in ipairs(self.clips) do
		if chosen(clip) then removed[#removed + 1] = clip else kept[#kept + 1] = clip end
	end
	self.clips = kept
	for _, clip in ipairs(removed) do self.on_change("gone", clip) end
	return removed
end

--- Forgets the copies whose time has come.
--- @param now number In milliseconds.
--- @return table removed
function History:tidy(now)
	return self:take(function(clip) return now >= self:end_of(clip) end)
end

--- Forgets the oldest copies once there are too many or they weigh too much.
--- @return table removed
function History:bound()
	local settings, unlimited = self.settings, self.meaning.unlimited
	local count, letters, pictures, bytes = 0, 0, 0, 0
	return self:take(function(clip)
		if clip.pinned then return false end
		count, letters = count + 1, letters + TextUtils.utf8_len(clip.text)
		if clip.picture then
			pictures, bytes = pictures + 1, bytes + clip.picture.bytes
			if settings.pictureCount ~= unlimited and pictures > settings.pictureCount then return true end
			if settings.pictureTotal ~= unlimited and bytes > settings.pictureTotal then return true end
		end
		return (settings.most ~= unlimited and count > settings.most) or letters > settings.heaviest
	end)
end

--- The space the history takes.
--- @return table usage { count, letters, pictures, bytes }
function History:usage()
	local usage = { count = #self.clips, letters = 0, pictures = 0, bytes = 0 }
	for _, clip in ipairs(self.clips) do
		usage.letters = usage.letters + TextUtils.utf8_len(clip.text)
		if clip.picture then
			usage.pictures, usage.bytes = usage.pictures + 1, usage.bytes + clip.picture.bytes
		end
	end
	return usage
end





-- ============================
-- ============================
-- ======= 3/ Recording =======
-- ============================
-- ============================

--- Whether what is copied in a place may be kept, and whether it has something
--- to hide.
--- @param place table { locked?, password?, private?, sensitive? }
--- @return boolean taken
--- @return boolean sensitive
function History:takes(place)
	local settings = self.settings
	if place.locked or settings.days == self.meaning.nothing then return false, false end
	if place.private and not settings.private then return false, false end
	local sensitive = (place.sensitive or place.password or place.private) == true
	return not sensitive or settings.sensitiveMinutes ~= self.meaning.never, sensitive
end

--- Puts a new copy first, in the place of the same one when there was one.
function History:put(clip, same)
	for index, before in ipairs(self.clips) do
		if same(before) then
			table.remove(self.clips, index)
			clip.pinned, clip.name, clip.group, clip.rank = before.pinned, before.name, before.group, before.rank
			clip.sensitive = clip.sensitive or before.sensitive
			self.on_change("gone", before)
			break
		end
	end
	table.insert(self.clips, 1, clip)
	self.on_change("kept", clip)
	self:bound()
	return clip
end

--- A new copy, with where it was made.
function History:begin(place, at, sensitive)
	-- Larger than any id the disk still holds: a copy may be made before the file is read.
	self.last_id = math.max(self.last_id + 1, at)
	return { id = self.last_id, at = at, text = "", pinned = false, name = "", group = "", rank = 0,
		sensitive = sensitive, app = place.app or "", label = place.label or "" }
end

--- Records a text.
--- @param text string
--- @param place table { app?, label?, locked?, password?, private?, sensitive? }
--- @param at number In milliseconds.
--- @return table|nil clip nil when it is not kept.
function History:copy(text, place, at)
	local taken, sensitive = self:takes(place)
	if not taken or M.trim(text) == "" or TextUtils.utf8_len(text) > self.settings.longest then return nil end
	local clip = self:begin(place, at, sensitive)
	clip.text = text
	return self:put(clip, function(before) return before.picture == nil and before.text == text end)
end

--- Records a picture; its bytes stay with the host.
--- @param picture table { mime, bytes = its size, digest = what tells the same picture }
--- @param place table See `copy`.
--- @param at number In milliseconds.
--- @return table|nil clip nil when it is not kept.
function History:copy_picture(picture, place, at)
	local settings = self.settings
	local taken, sensitive = self:takes(place)
	if not taken or not settings.pictures then return nil end
	if settings.pictureSize ~= self.meaning.unlimited and picture.bytes > settings.pictureSize then return nil end
	local clip = self:begin(place, at, sensitive)
	clip.picture = { mime = picture.mime, bytes = picture.bytes, digest = picture.digest }
	return self:put(clip, function(before)
		return before.picture ~= nil and before.picture.digest == picture.digest
	end)
end





-- ================================
-- ================================
-- ======= 4/ What is asked =======
-- ================================
-- ================================

--- The copy an id names.
--- @param id number
--- @return table|nil
function History:find(id)
	for _, clip in ipairs(self.clips) do
		if clip.id == id then return clip end
	end
	return nil
end

--- Pins a copy, names it, groups it or ranks it; a name or a group pins it.
--- @param id number
--- @param changes table { pinned?, name?, group?, rank? }
--- @return table|nil clip nil when it is gone.
function History:patch(id, changes)
	local clip = self:find(id)
	if not clip then return nil end
	if changes.pinned ~= nil then clip.pinned = changes.pinned end
	if changes.rank ~= nil then clip.rank = changes.rank end
	if changes.name ~= nil then clip.name = M.trim(changes.name) end
	if changes.group ~= nil then clip.group = M.trim(changes.group) end
	if (changes.name or changes.group) and (clip.name ~= "" or clip.group ~= "") then clip.pinned = true end
	self.on_change("kept", clip)
	return clip
end

--- Removes copies.
--- @param ids table Array of ids.
--- @return table removed What `restore` puts back.
function History:remove(ids)
	local asked = {}
	for _, id in ipairs(ids) do asked[id] = true end
	return self:take(function(clip) return asked[clip.id] == true end)
end

--- Removes everything but the pinned copies.
--- @return table removed
function History:clear()
	return self:take(function(clip) return not clip.pinned end)
end

--- Puts copies back at their place in time: what was removed, or what the disk held.
--- @param clips table
function History:restore(clips)
	for _, clip in ipairs(clips) do
		self.last_id = math.max(self.last_id, clip.id)
		self.clips[#self.clips + 1] = clip
		self.on_change("kept", clip)
	end
	-- table.sort is not stable: copies of one moment keep the order they had.
	local place = {}
	for index, clip in ipairs(self.clips) do place[clip] = index end
	table.sort(self.clips, function(a, b)
		if a.at ~= b.at then return a.at > b.at end
		return place[a] < place[b]
	end)
end

return M
