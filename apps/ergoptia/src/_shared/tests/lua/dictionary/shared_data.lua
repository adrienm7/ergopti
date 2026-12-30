--- _shared/tests/lua/dictionary/shared_data.lua

--- The shared files a contract of the dictionary reads, wherever the suite runs from.
local M = {}

local NativePath = require("core.fs.engine.native_path")

M.ROOT = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do M.ROOT = assert(NativePath.dirname(M.ROOT)) end

--- @param path string Absolute.
--- @return string text
function M.read(path)
	local handle = assert(io.open(path, "rb"), "missing " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- @param name string A file of tests/corpus/dictionary.
--- @return table
function M.vectors(name)
	return assert(require("core.text.engine.json").decode(M.read(M.ROOT .. "/tests/corpus/dictionary/" .. name)))
end

return M
