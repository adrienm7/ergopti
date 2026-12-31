--- common/core/fs/engine/whole_file.lua

--- ==============================================================================
--- MODULE: Whole File Reader (Shared)
--- DESCRIPTION:
--- Reads a whole file on macOS and Linux and says why it cannot, so an absent
--- file is never taken for an unreadable one. file_head.lua serves the callers
--- that treat both alike.
--- ==============================================================================

local M = {}

-- errno of an absent file, the third result of io.open.
local ENOENT = 2





-- =============================
-- =============================
-- ======= 1/ Public API =======
-- =============================
-- =============================

--- Whether an errno, the third result of io.open or os.remove, says that the file does not exist.
--- @param code integer|nil
--- @return boolean
function M.is_absent(code)
	return code == ENOENT
end

--- Opens a file to read its bytes, for a caller that needs only a part of it.
--- @param path string
--- @return file*|nil handle
--- @return string|nil err Why it did not open.
--- @return integer|nil code Its errno.
function M.open(path)
	return io.open(path, "rb")
end

--- Reads a file: its content, nil when it does not exist; raises otherwise.
--- @param path string
--- @return string|nil content
function M.read(path)
	local fh, err, code = io.open(path, "rb")
	if not fh then
		if M.is_absent(code) then return nil end
		error(tostring(err), 0)
	end
	local content = fh:read("*a")
	fh:close()
	if content == nil then error("cannot read " .. path, 0) end
	return content
end

--- Reads a file that ships with the application; raises when it cannot, or when
--- the file is empty.
--- @param path string
--- @param owner string Name the error starts with.
--- @return string content
function M.read_shipped(path, owner)
	local fh, err = io.open(path, "rb")
	if not fh then error(owner .. ": cannot read " .. path .. ": " .. tostring(err), 0) end
	local read_ok, content, read_err = pcall(fh.read, fh, "*a")
	local close_ok, closed, close_err = pcall(fh.close, fh)
	if not read_ok or type(content) ~= "string" then
		error(owner .. ": cannot read " .. path .. ": " .. tostring(read_ok and read_err or content), 0)
	end
	if not close_ok or closed ~= true then
		error(owner .. ": cannot close " .. path .. ": " .. tostring(close_ok and close_err or closed), 0)
	end
	if content == "" then error(owner .. ": " .. path .. " is empty", 0) end
	return content
end

return M
