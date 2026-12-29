--- _shared/tests/lua/dictionary/dictionary_fixture.lua

--- ==============================================================================
--- MODULE: Dictionary Fixture (Shared Tests)
--- DESCRIPTION:
--- Small data files written to a temporary directory, so a test of the
--- dictionary layer chooses their text itself, and what its reader tests share.
--- ==============================================================================

local M = {}

local WINDOWS = package.config:sub(1, 1) == "\\"

-- Lower case, upper case and base, as charset.txt spells them.
M.CHARSET = table.concat({
	"# letter upper base", "", "a A a", "b B b", "c C c", "d D d", "e E e", "é É e", "f F f", "o O o", "œ Œ oe", "t T t", "ÿ Ÿ y", "",
}, "\n")





-- ===============================
-- ===============================
-- ======= 1/ Data folders =======
-- ===============================
-- ===============================

--- Runs one shell command on a quoted path.
--- @param command string Command for POSIX shells.
--- @param windows_command string Command for cmd.exe.
--- @param path string
local function on_path(command, windows_command, path)
	if WINDOWS then
		os.execute(windows_command .. ' "' .. path:gsub("/", "\\") .. '" >nul 2>nul')
	else
		os.execute(command .. " '" .. path:gsub("'", "'\\''") .. "'")
	end
end

--- Writes files under a new folder, passes the folder to `callback` and
--- removes it, whether the callback raises or not.
--- @param files table Relative path → text; 
--- @param callback function Receives the folder's absolute path.
function M.with_files(files, callback)
	local reserved = os.tmpname()
	os.remove(reserved)
	local root = reserved:gsub("\\", "/") .. "_dictionary"
	on_path("mkdir -p", "mkdir", root)
	local ok, failure = pcall(function()
		for name, text in pairs(files) do
			local handle = assert(io.open(root .. "/" .. name, "wb"))
			assert(handle:write(text))
			assert(handle:close())
		end
		callback(root)
	end)
	on_path("rm -rf --", "rmdir /s /q", root)
	if not ok then error(failure, 0) end
end





-- ===========================================
-- ===========================================
-- ======= 2/ Reader port and refusals =======
-- ===========================================
-- ===========================================

--- Asserts that `callback` raises an error whose text ends with `message`:
--- only a source position may come before it.
--- @param helpers table Test helpers.
--- @param callback function
--- @param message string
function M.raises(helpers, callback, message)
	local failure = tostring(helpers.assert_throws(callback, "expected the error: " .. message))
	helpers.assert_eq(failure:sub(-#message), message, "the end of the error")
end

--- The reader port over the files on disk, as a driver's adapter answers it.
--- @param path string
--- @return string|nil Whole bytes, or nil when the file cannot be opened.
function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = assert(handle:read("*a"))
	assert(handle:close())
	return text
end

--- A reader port over texts held in memory: a module that opened a file itself
--- would not find them.
--- @param files table Absolute path → text.
--- @return function read_file
--- @return table calls Each call's exact arguments, in order.
function M.memory_reader(files)
	local calls = {}
	return function(...)
		calls[#calls + 1] = { n = select("#", ...), ... }
		return files[(...)]
	end, calls
end

--- Runs `callback` while recording the files opened through io.open.
--- @param callback function
--- @return table paths In opening order.
function M.opened_files(callback)
	local native, paths = io.open, {}
	io.open = function(path, mode)
		paths[#paths + 1] = path
		return native(path, mode)
	end
	local ok, failure = pcall(callback)
	io.open = native
	if not ok then error(failure, 0) end
	return paths
end

return M
