--- _shared/hotstrings/engine/catalogue/editor_requests.lua

--- ==============================================================================
--- MODULE: Personal Hotstring Editor Requests (Shared)
--- DESCRIPTION:
--- The macOS and Linux answer to what the personal hotstring editor
--- (_shared/ui/hotstring_editor, bridge hsEditor) asks its host for beyond its
--- own data: the clipboard text for a new hotstring, an export saved where the
--- user chooses, and the editor's own file.
---
--- FEATURES & RATIONALE:
--- 1. One reply per request, through the page function the request names, so a
---    page never waits for an answer that was only logged.
--- 2. The clipboard is read only when the page asks, which it does when the user
---    opens the form of a new hotstring. Content its owner marked as concealed (a
---    password manager) is refused by the adapter before it is read, and no
---    clipboard text ever reaches the log.
--- 3. An export goes only to the path the user picked in the native dialog; the
---    page proposes a name, which can never name a folder.
--- 4. The editor's own file (drafts, earlier versions) is one text the page
---    writes whole and this side never reads into: no engine loads it, and a
---    file that cannot be read is said so, never taken for an empty one.
--- 5. The driver owns the clipboard, the dialog, the disk and the page (ports).
---    The one exception to 4 is a write made while the page's save is refused,
---    which a driver passes through keep_drafts first.
--- ==============================================================================

local Base64 = require("core.lifecycle.engine.compat.base64")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local NativePath = require("core.fs.engine.native_path")
-- LuaJIT has no utf8 library.
local utf8_length = require("core.lifecycle.engine.compat.utf8").len

local M = {}

local LOG = "hotstring_editor.requests"




-- ===================================
-- ===================================
-- ======= 1/ Requests ===============
-- ===================================
-- ===================================

--- Answers a new hotstring's form with the clipboard text.
--- @param ports table
--- @param data table { max_chars = integer }
local function new_clipboard(ports, data)
	local max_chars = data.max_chars
	if type(max_chars) ~= "number" or max_chars < 1 then
		Logger.warn(LOG, "A clipboard request without its length limit was refused.")
		return ports.push("newEntryClipboard", { ok = false, reason = "invalid_request" })
	end
	local text, reason = ports.read_clipboard()
	if type(text) == "string" and text ~= "" then
		-- An invalid byte sequence has no length and cannot be typed.
		local length = utf8_length(text)
		if length == nil then text, reason = nil, "unreadable"
		elseif length > max_chars then text, reason = nil, "too_long" end
	elseif text ~= nil then
		text, reason = nil, "empty"
	end
	if text == nil then
		Logger.debug(LOG, "A new hotstring starts empty: clipboard %s.", tostring(reason))
		return ports.push("newEntryClipboard", { ok = false, reason = reason or "empty" })
	end
	return ports.push("newEntryClipboard", { ok = true, text = text })
end

--- Turns a proposed name into one file name every system accepts.
--- @param name string
--- @return string
local function file_name(name)
	return (name:gsub('[%c/\\:*?"<>|]', "_"):gsub("^[%.%s]+", "_"))
end

--- Saves an export where the user chooses.
--- @param ports table
--- @param data table { name = string, content = string }
local function export_file(ports, data)
	if type(data.name) ~= "string" or data.name == "" or type(data.content) ~= "string" then
		Logger.warn(LOG, "An export without its name or its content was refused.")
		return ports.push("exportResult", { ok = false, reason = "invalid_request" })
	end
	local path = ports.save_path(file_name(data.name))
	if type(path) ~= "string" or path == "" then
		return ports.push("exportResult", { ok = false, reason = "cancelled" })
	end
	if ports.write_file(path, data.content) ~= true then
		Logger.error(LOG, "The hotstring export could not be written.")
		return ports.push("exportResult", { ok = false, reason = "save_failed" })
	end
	Logger.success(LOG, "Hotstrings exported (%d byte(s)).", #data.content)
	return ports.push("exportResult", { ok = true, path = path })
end

--- Sends the editor's own file: "" when it does not exist yet.
--- @param ports table
local function store_read(ports)
	local content, status = ports.read_store()
	if status == "absent" then content = "" end
	if type(content) ~= "string" then
		Logger.error(LOG, "The editor's drafts and versions could not be read.")
		return ports.push("editorStore", { ok = false, reason = "unreadable" })
	end
	return ports.push("editorStore", { ok = true, content = content })
end

--- Writes the editor's own file.
--- @param ports table
--- @param data table { content = string }
local function store_write(ports, data)
	if type(data.content) ~= "string" or data.content == "" then
		Logger.warn(LOG, "A write of the editor's drafts and versions without its text was refused.")
		return
	end
	if ports.write_store(data.content) ~= true then
		Logger.error(LOG, "The editor's drafts and versions could not be written.")
	end
end

--- Reads the files the user picks for the import dialog, on a host whose web
--- view cannot open a file input (macOS). The bytes travel as Base64.
--- @param ports table
local function import_pick(ports)
	if ports.pick_files == nil then
		return ports.push("importFiles", { ok = false, reason = "unsupported" })
	end
	local files, unread = {}, {}
	for _, path in ipairs(ports.pick_files()) do
		local name = NativePath.basename(path) or path
		local content = ports.read_file(path)
		if type(content) == "string" then
			files[#files + 1] = { name = name, data = Base64.encode(content) }
		else
			unread[#unread + 1] = name
		end
	end
	if #unread > 0 then Logger.warn(LOG, "%d picked file(s) could not be read for the import.", #unread) end
	return ports.push("importFiles", { ok = true, files = Json.array(files), unread = Json.array(unread) })
end

local HANDLERS = {
	import_pick = import_pick,
	new_clipboard = new_clipboard,
	export_file = export_file,
	store_read = store_read,
	store_write = store_write,
}




-- ===================================
-- ===================================
-- ======= 2/ Public API =============
-- ===================================
-- ===================================

--- The editor's own file, beside the personal hotstrings it belongs to.
--- @param personal_path string The personal hotstrings file.
--- @return string path
function M.store_path(personal_path)
	return (assert(personal_path:match("^(.+)%.toml$"), "the personal hotstrings file is not a TOML path")) .. ".editor.json"
end

--- The drafts file the page asks to write, holding again every draft of the
--- present one that the new text drops. The page forgets a draft as soon as it
--- has sent its save; used while that save is refused, the only copy stays.
--- @param current string The present drafts file.
--- @param proposed string The text the page sends.
--- @return string text `proposed` itself when it drops nothing or either is no drafts file.
function M.keep_drafts(current, proposed)
	local before, after = Json.decode_lossless(current), Json.decode_lossless(proposed)
	if not (type(before) == "table" and Json.is_array(before.drafts)
		and type(after) == "table" and Json.is_array(after.drafts)) then return proposed end
	local function identity(draft) return tostring(draft.at) .. "\0" .. tostring(draft.section) end
	local present, drafts, restored = {}, {}, false
	for _, draft in ipairs(after.drafts) do
		present[identity(draft)] = true
		drafts[#drafts + 1] = draft
	end
	for _, draft in ipairs(before.drafts) do
		if not present[identity(draft)] then
			drafts[#drafts + 1] = draft
			restored = true
		end
	end
	if not restored then return proposed end
	after.drafts = Json.array(drafts)
	return Json.encode(after)
end

--- Answers one page message when it is one of these requests.
--- @param ports table { push = fn(function_name, payload), read_clipboard = fn() -> text|nil, reason,
---   save_path = fn(default_name) -> path|nil, write_file = fn(path, text) -> boolean,
---   read_store = fn() -> text|nil, status, write_store = fn(text) -> boolean,
---   pick_files = fn() -> paths and read_file = fn(path) -> bytes|nil, only where
---   the web view opens no file input }.
--- @param action any The message's action.
--- @param data any The message's data.
--- @return boolean handled
function M.handle(ports, action, data)
	local handler = HANDLERS[action]
	if handler == nil then return false end
	handler(ports, type(data) == "table" and data or {})
	return true
end

return M
