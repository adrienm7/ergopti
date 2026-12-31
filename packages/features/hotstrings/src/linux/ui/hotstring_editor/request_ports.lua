--- hotstrings/ui/hotstring_editor/request_ports.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Request Ports (Linux)
--- DESCRIPTION:
--- The clipboard, the save dialog and the files the shared request handler of the
--- personal hotstring editor (hotstrings/engine/catalogue/editor_requests.lua)
--- reads and writes through. The bridge owns the page and the folder.
--- ==============================================================================

local M = {}

local EditorRequests = require("hotstrings.engine.catalogue.editor_requests")
local Logger = require("core.logger.engine.shim")

local LOG = "bridge.hsEditor"

--- Builds the handler's ports. The adapters are loaded when a request needs them.
--- @param host table { push = function(name, payload) -> boolean: calls the page,
---   personal_path = function() -> string|nil: the personal hotstrings file,
---   save_refused = function() -> boolean: whether the page's last save was,
---   store_failed = function(): tells the user their drafts were not written,
---   save_title = function() -> string: the save dialog's title }
--- @return table ports
function M.new(host)
	local function store_path()
		local path = host.personal_path()
		return path and EditorRequests.store_path(path)
	end
	return {
		push = host.push,
		read_clipboard = function() return require("clipboard.adapters.clipboard").read_for_display() end,
		save_path = function(default_name)
			local start = require("settings.engine.paths").home() .. "/" .. default_name
			local path, why = require("apps.ui.chooser").pick_path(require("core.process.adapters.shell_runner"),
				host.save_title(), false, start, nil, { save = true, filter = "*.json" })
			if not path then Logger.info(LOG, "No export file chosen: %s.", tostring(why)) end
			return path
		end,
		write_file = function(path, text)
			return require("core.fs.adapters.file_system").write(path, text) == true
		end,
		read_store = function()
			local target = store_path()
			if not target then return nil, "error" end
			return require("core.fs.adapters.file_system").read_with_status(target)
		end,
		write_store = function(text)
			local target = store_path()
			if target then
				-- write() truncates in place; this publication replaces the file whole.
				local FileSystem = require("core.fs.adapters.file_system")
				local content, status = FileSystem.read_with_status(target)
				if status == "ok" and host.save_refused() then text = EditorRequests.keep_drafts(content, text) end
				if FileSystem.write_if_unchanged(target, text, { status = status, content = content }) == true then
					return true
				end
			end
			-- The page has closed its form and lists the draft already.
			host.store_failed()
			return false
		end,
	}
end

return M
