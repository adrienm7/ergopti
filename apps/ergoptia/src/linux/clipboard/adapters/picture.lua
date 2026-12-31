--- clipboard/adapters/picture.lua

--- ==============================================================================
--- ADAPTER: Clipboard Picture (Linux)
--- DESCRIPTION:
--- Puts one picture on the clipboard, animated or not: a file in a private folder that
--- the clipboard names, and the picture itself.
---
--- FEATURES & RATIONALE:
--- 1. Discussion applications take a file and keep it moving; most of them take the
---    picture alone as one still. Both are offered, the file first.
--- 2. One file at most: a new picture removes the last one.
--- 3. The formats need the owner of owner.lua. Where it cannot run, the tool of the
---    session offers the file alone: it knows one format per copy.
--- ==============================================================================

local M = {}

local DisplayServer = require("core.ui.engine.display_server")
local Logger = require("core.logger.engine.shim")
local OwedRestore = require("clipboard.adapters.owed_restore")
local Owner = require("clipboard.adapters.owner")
local Paths = require("settings.engine.paths")
local PrivateFile = require("core.fs.engine.private_file")
local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local Utils = require("core.text.engine.utils_core")

local LOG = "clipboard.picture"
local KINDS = { "gif", "webp", "png", "jpeg" }
local FILES = "text/uri-list"

--- The folder the picture waits in: the one of the session, emptied at logout.
--- @return string
local function folder()
	local session = os.getenv("XDG_RUNTIME_DIR")
	return session and session:sub(1, 1) == "/" and session or (Paths.state(""):gsub("/+$", ""))
end

--- The address of a file, each part of its path encoded.
--- @param path string Absolute.
--- @return string
local function address_of(path)
	return "file://" .. path:gsub("[^/]+", function(part) return Utils.percent_encode(part) end)
end

--- Offers the file alone, through the tool of the session.
--- @param address string
--- @return boolean
local function offer_file(address)
	local tool = DisplayServer.is_wayland() and SystemCommands.path("wl-copy") .. " --type " .. FILES
		or SystemCommands.path("xclip") .. " -selection clipboard -t " .. FILES .. " -in"
	local ran, taken = pcall(Shell.run, Shell.with_exact_stdin(tool .. " >/dev/null 2>&1", address .. "\r\n"))
	return ran and taken == true
end

--- Puts a picture on the clipboard.
--- @param bytes string
--- @param kind string "gif", "webp", "png" or "jpeg".
--- @param name string The name of its file, without the extension.
--- @return boolean copied
function M.copy(bytes, kind, name)
	local base = folder() .. "/" .. name .. "."
	for _, other in ipairs(KINDS) do os.remove(base .. other) end
	local path = base .. kind
	local kept, reason = PrivateFile.replace(path, bytes)
	if not kept then
		Logger.warn(LOG, "The picture to copy could not be written: %s.", tostring(reason))
		return false
	end
	-- What a paste borrowed goes back first: later, it would replace the picture.
	OwedRestore.settle()
	local address = address_of(path)
	if Owner.available() and Owner.write({
		{ name = FILES, data = address .. "\r\n" },
		{ name = "x-special/gnome-copied-files", data = "copy\n" .. address },
		{ name = "image/" .. kind, data = bytes },
	}) == true then return true end
	return offer_file(address)
end

return M
