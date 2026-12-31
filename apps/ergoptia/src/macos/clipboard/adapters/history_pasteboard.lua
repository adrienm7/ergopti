--- clipboard/adapters/history_pasteboard.lua

--- ==============================================================================
--- MODULE: Clipboard History Pasteboard (macOS)
--- DESCRIPTION:
--- Reads what the user copied for the clipboard history, and puts a picture of
--- the history back on the pasteboard.
---
--- FEATURES & RATIONALE:
--- 1. The types are read before the content: a copy marked as not to be kept is
---    never read, not even to be thrown away.
--- 2. A copied file is not a text: its name is on the pasteboard beside it, and
---    its icon as a picture. Only a picture given as PNG is taken with a file.
--- 3. A copy that comes from another device (Universal Clipboard) is not read
---    until it is here: reading it sooner waits for the device on the main thread.
--- 4. A picture is kept as PNG, whatever the application gave: TIFF, what most
---    give, is five to ten times heavier.
--- ==============================================================================

local M = {}

local Clipboard = require("clipboard.adapters.clipboard")
local Logger = require("core.logger.engine.logger")
local MacosHost = require("core.text._generated.identifiers").macos_host

local LOG = "clipboard.history"

local PICTURE_MIME = "image/png"
local PNG, TIFF, FILE = "public.png", "public.tiff", "public.file-url"
local TEXT = MacosHost.pasteboard_text
-- What macOS adds to a copy made on another device of the user.
local REMOTE = MacosHost.pasteboard_remote_copy
-- hs.image gives an encoded picture as a data URL.
local PNG_URL = "^data:image/png;base64,(.+)$"





-- ==========================
-- ==========================
-- ======= 1/ Reading =======
-- ==========================
-- ==========================

--- The change count, or nil.
--- @return integer|nil count
function M.count()
	return (Clipboard._change_count())
end

--- The format of a copy that the history would read.
--- @param types table Set of the pasteboard's types.
--- @param pictures boolean
--- @return string|nil uti
local function wanted(types, pictures)
	if types[TEXT] and not types[FILE] then return TEXT end
	if not pictures then return nil end
	return types[PNG] and PNG or types[TIFF] and not types[FILE] and TIFF or nil
end

--- The bytes of the copied picture, as PNG.
--- @param types table Set of the pasteboard's types.
--- @return string|nil bytes
local function picture_bytes(types)
	if types[PNG] then return hs.pasteboard.readDataForUTI(nil, PNG) end
	if not types[TIFF] or types[FILE] then return nil end
	local image = hs.pasteboard.readImage()
	local url = image and image:encodeAsURLString(false, "PNG")
	local encoded = type(url) == "string" and url:match(PNG_URL)
	return encoded and hs.base64.decode(encoded) or nil
end

--- What was copied: its text, else its picture where one is wanted.
--- @param types table Set of the pasteboard's types.
--- @param pictures boolean
--- @return table|nil content
local function content_of(types, pictures)
	local text = not types[FILE] and Clipboard.read() or nil
	if text and text ~= "" then return { text = text } end
	if not pictures then return nil end
	local ok, bytes = pcall(picture_bytes, types)
	if not ok then
		Logger.warn(LOG, "A copied picture could not be read.")
		return nil
	end
	if type(bytes) ~= "string" or bytes == "" then return nil end
	return { mime = PICTURE_MIME, data = bytes }
end

--- Reads the current copy.
--- @param pictures boolean Whether a picture is wanted.
--- @param here boolean|nil Whether a copy of another device was brought here.
--- @return table|nil content { text } or { mime, data }
--- @return string|nil reason "unreadable", "marked", "remote", "changed" or "nothing".
--- @return string|nil uti With "remote": the format to bring here first.
function M.read(pictures, here)
	local before = M.count()
	local types = Clipboard.types()
	if before == nil or types == nil then return nil, "unreadable" end
	if Clipboard.is_marked_private(types) then return nil, "marked" end
	if types[REMOTE] and not here then
		local uti = wanted(types, pictures)
		if uti then return nil, "remote", uti end
		return nil, "nothing"
	end
	local content = content_of(types, pictures)
	-- Another application copied in between: what was read has not the types checked.
	if M.count() ~= before then return nil, "changed" end
	if not content then return nil, "nothing" end
	return content
end





-- ==========================
-- ==========================
-- ======= 2/ Writing =======
-- ==========================
-- ==========================

--- Puts a picture on the pasteboard.
--- @param bytes string
--- @return boolean written
function M.write_picture(bytes)
	local ok, written = pcall(hs.pasteboard.writeDataForUTI, PNG, bytes)
	if ok and written == true then return true end
	Logger.error(LOG, "A picture of the history could not be put on the clipboard.")
	return false
end

--- The base64 of a picture, for the page.
--- @param bytes string
--- @return string
function M.base64(bytes)
	return hs.base64.encode(bytes)
end

return M
