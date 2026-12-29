--- clipboard/adapters/picture.lua

--- ==============================================================================
--- ADAPTER: Clipboard Picture (macOS)
--- DESCRIPTION:
--- Puts one picture on the pasteboard, animated or not: a file in the temporary folder
--- of the user that the pasteboard names, and the picture itself.
---
--- FEATURES & RATIONALE:
--- 1. Discussion applications take a file and keep it moving; most of them take the
---    picture alone as one still. Both are offered, the file first.
--- 2. One file at most: a new picture removes the last one.
--- ==============================================================================

local M = {}

local hs = hs
local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.logger")
local Utils = require("core.text.engine.utils_core")

local LOG = "clipboard.picture"
local FILE_NAME = "ergopti-picture."
local FILE_TYPE = "public.file-url"
-- The pasteboard's name of each kind of picture.
local PICTURE_TYPES = { gif = "com.compuserve.gif", webp = "org.webmproject.webp", png = "public.png",
	jpeg = "public.jpeg" }

--- Writes one format of the pasteboard.
--- @param name string
--- @param data string
--- @param add boolean False replaces what the pasteboard holds.
--- @return boolean
local function offer(name, data, add)
	local ran, written = pcall(hs.pasteboard.writeDataForUTI, name, data, add)
	return ran and written == true
end

--- Puts a picture on the pasteboard.
--- @param bytes string
--- @param kind string "gif", "webp", "png" or "jpeg".
--- @return boolean copied
function M.copy(bytes, kind)
	local base = assert(os.getenv("TMPDIR"), "macOS gives every user a TMPDIR"):gsub("/+$", "") .. "/" .. FILE_NAME
	for other in pairs(PICTURE_TYPES) do
		if FileSystem.exists(base .. other) then FileSystem.delete(base .. other) end
	end
	local path = base .. kind
	if FileSystem.write(path, bytes) ~= true then
		Logger.warn(LOG, "The picture to copy could not be written.")
		return false
	end
	local address = "file://" .. path:gsub("[^/]+", Utils.percent_encode)
	if not offer(FILE_TYPE, address, false) then return false end
	if not offer(PICTURE_TYPES[kind], bytes, true) then
		Logger.info(LOG, "The pasteboard took the file of a picture, not the picture itself.")
	end
	return true
end

return M
