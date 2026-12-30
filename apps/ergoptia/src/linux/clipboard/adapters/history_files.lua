--- clipboard/adapters/history_files.lua

--- ==============================================================================
--- MODULE: Clipboard History Files (Linux)
--- DESCRIPTION:
--- The files of the history of copies: one of encrypted lines, one encrypted file
--- for each picture, in a folder of the driver's state directory only its owner
--- can open. That folder is beside the logs, never in the configuration a backup
--- or an export takes.
---
--- FEATURES & RATIONALE:
--- 1. Each write waits for the disk in libuv's threads, never in the loop that
---    reads the keyboard; a file is put in place by a rename once it is whole.
--- 2. Forgetting wins over a write under way: its bytes never reach their name.
--- 3. At the end of the session what is still being written is finished at once.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local PrivateFile = require("core.fs.engine.private_file")
local NativeDirectory = require("core.fs.engine.native_directory")
local Timings = require("core.timing.engine.timings")

local LOG = "clipboard.adapters.history_files"

local FOLDER_MODE = tonumber("700", 8)
local FILE_MODE = tonumber("600", 8)
local TEMPORARY = ".tmp"
-- Between two blocks of a picture, the keyboard is read.
local PAUSE_SEC = Timings.sec("adapters", "clipboard_history_slice_pause_ms")

local Store = {}
Store.__index = Store

--- Makes the folder of a path, closed to everyone else.
function Store:make_folder(path)
	if NativeDirectory.kind(path) == "directory" then return true end
	local made, reason = self.uv.fs_mkdir(path, FOLDER_MODE)
	if not made then
		Logger.error(LOG, "The clipboard history folder could not be made: %s.", tostring(reason))
		return false
	end
	return true
end

function Store:ready()
	return self:make_folder(self.folder:match("^(.+)/[^/]+$")) and self:make_folder(self.folder) and self:make_folder(self.pictures_folder)
end

--- Writes the pieces of a file one after the other, then puts it in place.
--- @param path string
--- @param next_piece function Gives each piece, then nil.
--- @param write_now function Writes the whole file at once, for the end of the session.
--- @param done function Receives whether the file is in place.
function Store:write_pieces(path, next_piece, write_now, done)
	self.writes = self.writes + 1
	local temporary = path .. "." .. self.uv.os_getpid() .. "-" .. self.writes .. TEMPORARY
	local job = { write_now = write_now, temporary = temporary }
	self.writing[path], self.unfinished[temporary] = job, true
	local function finish(descriptor, reason)
		local function settled()
			self.unfinished[temporary] = nil
			if job.dropped then
				os.remove(temporary)
				return
			end
			self.writing[path] = nil
			local placed = reason == nil and os.rename(temporary, path) == true
			if not placed then
				os.remove(temporary)
				Logger.error(LOG, "A file of the clipboard history could not be written: %s.", tostring(reason or "rename refused"))
			end
			done(placed)
		end
		if descriptor then self.uv.fs_close(descriptor, settled) else settled() end
	end
	self.uv.fs_open(temporary, "wx", FILE_MODE, function(open_error, descriptor)
		if open_error then return finish(nil, open_error) end
		local function step()
			if job.dropped then return finish(descriptor) end
			local called, piece = pcall(next_piece)
			if not called then return finish(descriptor, "encryption refused") end
			if piece == nil then return self.uv.fs_fsync(descriptor, function(sync_error) finish(descriptor, sync_error) end) end
			self.uv.fs_write(descriptor, piece, -1, function(write_error, written)
				if write_error or written ~= #piece then return finish(descriptor, write_error or "short write") end
				self.after(PAUSE_SEC, step)
			end)
		end
		step()
	end)
end

--- Gives up the write under way of a path: its bytes never get their name.
function Store:drop(path)
	self.waiting[path] = nil
	local job = self.writing[path]
	if job then
		job.dropped = true
		self.writing[path] = nil
	end
	return job
end

--- Removes what a crash left half written in a folder.
--- @return table entries What the folder holds.
function Store:sweep(path)
	local entries = NativeDirectory.entries(path) or {}
	for _, entry in ipairs(entries) do
		local whole = path .. "/" .. entry.name
		if entry.name:sub(-#TEMPORARY) == TEMPORARY and not self.unfinished[whole] then os.remove(whole) end
	end
	return entries
end

--- Removes a file; one that is not there is gone too.
function Store:remove(path)
	self:drop(path)
	os.remove(path)
	return NativeDirectory.kind(path) == nil
end

function Store:write_text(path, text)
	local given = false
	self:write_pieces(path, function()
		if given then return nil end
		given = true
		return text
	end, function() return PrivateFile.replace(path, text) == true end, function()
		-- Changed again meanwhile: only the last text is written.
		local later = self.waiting[path]
		self.waiting[path] = nil
		if later then self:write_text(path, later) end
	end)
end

function Store:read(name)
	self:sweep(self.folder)
	local handle = io.open(self.folder .. "/" .. name, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

function Store:write(name, text)
	local path = self.folder .. "/" .. name
	if not self:ready() then return false end
	if self.ending then
		self:drop(path)
		return PrivateFile.replace(path, text) == true
	end
	if self.writing[path] then self.waiting[path] = text else self:write_text(path, text) end
	return true
end

function Store:delete(name) return self:remove(self.folder .. "/" .. name) end

local function picture_path(store, id) return string.format("%s/%d", store.pictures_folder, id) end

--- The pictures on the disk.
function Store:list_pictures()
	local ids = {}
	for _, entry in ipairs(self:sweep(self.pictures_folder)) do
		if entry.name:find("^%d+$") then ids[#ids + 1] = tonumber(entry.name) end
	end
	return ids
end

function Store:seal_picture(id, bytes, key, done)
	if not self:ready() then return done(false) end
	local path, cipher = picture_path(self, id), self.cipher(key)
	local function write_now()
		local pieces = {}
		for piece in cipher.sealing(id, bytes) do pieces[#pieces + 1] = piece end
		return PrivateFile.replace(path, table.concat(pieces)) == true
	end
	if self.ending then return done(write_now()) end
	self:write_pieces(path, cipher.sealing(id, bytes), write_now, done)
end

function Store:open_picture(id, key, done)
	local function work_through(sealed)
		local step = self.cipher(key).opening(id, sealed)
		local function work()
			local called, result = pcall(step)
			if called and result == true then return self.after(PAUSE_SEC, work) end
			done(called and result or nil)
		end
		work()
	end
	self.uv.fs_open(picture_path(self, id), "r", 0, function(open_error, descriptor)
		if open_error then return done(nil) end
		local function read_whole(size)
			self.uv.fs_read(descriptor, size, 0, function(read_error, sealed)
				self.uv.fs_close(descriptor, function()
					if read_error or #(sealed or "") ~= size then return done(nil) end
					work_through(sealed)
				end)
			end)
		end
		self.uv.fs_fstat(descriptor, function(stat_error, stat)
			if not stat_error then return read_whole(stat.size) end
			self.uv.fs_close(descriptor, function() done(nil) end)
		end)
	end)
end

function Store:delete_picture(id) return self:remove(picture_path(self, id)) end

--- The session ends: what is being written is finished here, and what comes
--- after is written at once.
function Store:finish()
	self.ending = true
	local jobs = {}
	for path, job in pairs(self.writing) do jobs[path] = { job = job, later = self.waiting[path] } end
	for path, left in pairs(jobs) do
		self:drop(path)
		-- The loop may never run again to do it.
		os.remove(left.job.temporary)
		local written
		if left.later then written = PrivateFile.replace(path, left.later) == true else written = left.job.write_now() end
		if not written then Logger.error(LOG, "A file of the clipboard history could not be finished.") end
	end
end

--- Opens the files.
--- @param opts table { folder = absolute path, pictures = the pictures' subfolder,
---   cipher = function(key) -> history_cipher.lua's, after?, uv? }
--- @return table files The `read`, `write`, `delete` and `pictures` ports of
---   clipboard/engine/service.lua, and `finish()`.
function M.new(opts)
	local store = setmetatable({
		uv = opts.uv or require("luv"), after = opts.after or require("core.events.timer_scheduler").after,
		folder = opts.folder, pictures_folder = opts.folder .. "/" .. opts.pictures, cipher = opts.cipher,
		-- The writes under way, by path: { write_now, dropped }.
		writing = {},
		-- The text that waits for the write under way of the same file.
		waiting = {},
		-- The unfinished files of this run; any other one was left by a crash.
		unfinished = {}, writes = 0,
		ending = false,
	}, Store)
	return {
		read = function(name) return store:read(name) end,
		write = function(name, text) return store:write(name, text) end,
		delete = function(name) return store:delete(name) end,
		finish = function() store:finish() end,
		pictures = {
			list = function() return store:list_pictures() end,
			seal = function(id, bytes, key, done) return store:seal_picture(id, bytes, key, done) end,
			open = function(id, key, done) return store:open_picture(id, key, done) end,
			delete = function(id) return store:delete_picture(id) end,
		},
	}
end

return M
