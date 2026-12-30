--- _shared/tests/lua/settings_migration/legacy_folder_locators/fixture.lua

--- ==============================================================================
--- MODULE: Legacy Folder Locators Fixture
--- DESCRIPTION:
--- The key, paths, texts and in-memory file ports both parts of the locators
--- contract share.
--- ==============================================================================

local M = {}

M.KEY = "ConfigDirPath"
local KEY = M.KEY

local FILE = "/r/paths.toml"
local BACKUP = FILE .. ".bak"
local FILE_STAGE, BACKUP_STAGE = FILE .. ".migration-stage", BACKUP .. ".migration-stage"
local OLD_TEXT, NEW_TEXT = KEY .. ' = "/h/old"\n', KEY .. ' = "/h/new"\n'
local REWRITES = { { key = KEY, old = { "/h/old" }, new = "/h/new" } }

--- File ports over a table; `refused` holds the operations that fail, and a
--- refused write leaves the partial text a full disk would.
local function files_fixture(files, refused)
	refused = refused or {}
	local operations = {}
	local function attempt(operation)
		operations[#operations + 1] = operation
		return not refused[operation]
	end
	local function relocate(from, to)
		if files[from] == nil then return false end
		files[to], files[from] = files[from], nil
		return true
	end
	return { files = files, operations = operations, ports = {
		exists = function(path) return files[path] ~= nil end,
		read = function(path) if refused["read " .. path] then return nil end return files[path] end,
		write = function(path, text)
			local accepted = attempt("write " .. path)
			files[path] = accepted and text or text:sub(1, 3)
			return accepted
		end,
		rename = function(from, to)
			if not attempt("rename " .. from .. " " .. to) then return nil, "busy" end
			if files[to] ~= nil then return nil, "exists" end
			if not relocate(from, to) then return nil, "absent" end
			return true
		end,
		replace = function(from, to) return attempt("replace " .. from .. " " .. to) and relocate(from, to) end,
		remove = function(path) attempt("remove " .. path); local had = files[path] ~= nil; files[path] = nil; return had end,
	} }
end



--- The message a call raises, or nil.
local function error_of(fn, ...)
	local ok, err = pcall(fn, ...)
	-- Without the source position the assertion may carry in front.
	return not ok and (tostring(err):gsub("^[^\n]-%.lua:%d+: ", "")) or nil
end

M.FILE = FILE
M.BACKUP = BACKUP
M.FILE_STAGE = FILE_STAGE
M.BACKUP_STAGE = BACKUP_STAGE
M.OLD_TEXT = OLD_TEXT
M.NEW_TEXT = NEW_TEXT
M.REWRITES = REWRITES
M.files_fixture = files_fixture
M.error_of = error_of

return M
