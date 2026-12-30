--- _shared/tests/lua/dictionary/packed_words.lua

--- ==============================================================================
--- MODULE: The Words A Release Publishes, Small (Shared Tests)
--- DESCRIPTION:
--- One language packed as a release publishes it, the list that names it and a
--- folder to receive it: a download is then followed to the file in place, with
--- the real checks and the real unpacking.
--- ==============================================================================

local M = {}

local Sha256 = require("core.crypto.engine.sha256")

--- The unpacked words of the language, and the same in a gzip file.
M.TEXT = "11\ndictionary\ncontext\n"

local function little_endian(value, count)
	local bytes = {}
	for index = 1, count do
		bytes[index] = string.char(value % 256)
		value = math.floor(value / 256)
	end
	return table.concat(bytes)
end

--- A gzip file whose only block holds the text as it is.
function M.gzip(text)
	return "\31\139\8" .. ("\0"):rep(7) .. "\1" .. little_endian(#text, 2) .. little_endian(65535 - #text, 2) .. text
		.. ("\0"):rep(4) .. little_endian(#text, 4)
end

M.PACKED = M.gzip(M.TEXT)

local DIGEST = Sha256.digest(M.PACKED):gsub(".", function(sign) return string.format("%02x", sign:byte()) end)

M.URL = "https://example.org/v1.2.3/fr.gz"
M.NAME = "words-fr-" .. DIGEST:sub(1, 16) .. ".txt"

--- word_downloads.json, for this language alone.
M.LISTED = { release_download = "https://example.org/{tag}/{asset}",
	languages = { { code = "fr", asset = "fr.gz", bytes = #M.PACKED, sha256 = DIGEST } } }

--- Runs body(folder) over a new empty folder, removed after it.
function M.with_folder(body)
	local folder = os.tmpname()
	os.remove(folder)
	os.execute("mkdir -p '" .. folder .. "'")
	local ok, failure = pcall(body, folder)
	os.execute("rm -rf -- '" .. folder .. "'")
	if not ok then error(failure, 0) end
end

--- The text of a file, or nil.
function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

--- @param path string
--- @param bytes string
function M.write(path, bytes)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(bytes))
	assert(handle:close())
end

--- The names of the files of a folder, sorted.
function M.names(folder)
	local listing = assert(io.popen("ls -1 '" .. folder .. "' 2>/dev/null"))
	local names = {}
	for name in listing:lines() do names[#names + 1] = name end
	listing:close()
	return names
end

return M
