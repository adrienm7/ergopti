--- clipboard/adapters/backends.lua

--- ==============================================================================
--- MODULE: Clipboard Programs (Linux)
--- DESCRIPTION:
--- The programs that reach the clipboard of the running session, and how each is
--- called: wl-clipboard on Wayland, xclip or xsel on X11. clipboard.lua decides
--- what is read, written and given back.
---
--- FEATURES & RATIONALE:
--- 1. Every run is bounded: a stalled display would freeze the text insertion.
--- 2. A program gives the commands it can answer and leaves out the others: xsel
---    reads and writes a text, nothing more.
--- ==============================================================================

local M = {}

local SystemCommands = require("core.process.engine.system_commands")

--- Seconds a clipboard operation may take before it is abandoned. A stalled
--- display can block setters as well as readers and freeze the injection path.
M.IO_TIMEOUT_S = 1

--- One run of a clipboard tool, abandoned after a while.
--- @param tool string Program name.
--- @param arguments string Its arguments, already quoted.
--- @param seconds string|number|nil M.IO_TIMEOUT_S by default.
--- @return string command
local function timed(tool, arguments, seconds)
	return string.format("%s %s %s %s", SystemCommands.path("timeout"), seconds or M.IO_TIMEOUT_S, SystemCommands.path(tool), arguments)
end

--- The same run, silent about why the tool refuses.
--- @return string command
function M.quiet(tool, arguments, seconds)
	return timed(tool, arguments, seconds) .. " 2>/dev/null"
end

--- The Wayland commands (wl-clipboard).
--- @return table
local function wayland_backend(shell)
	return {
		name  = "wl-clipboard",
		-- --no-newline: wl-paste appends one, and an expansion that grows a
		-- trailing newline every time it round-trips is a corruption.
		read  = M.quiet("wl-paste", "--no-newline"),
		write = SystemCommands.path("wl-copy"),
		-- A file manager publishes a copied selection under this target
		-- (RFC 2483); the plain read gets its text form, if any.
		read_uri_list = M.quiet("wl-paste", "--no-newline --type text/uri-list"), -- system-api: wl-paste's arguments
		-- Every MIME type the owner offers, one per line: a borrower
		-- checks it before replacing formats it could not put back.
		list_types = M.quiet("wl-paste", "--list-types"),
		-- wl-paste exits 1 on an empty clipboard and on a failed read
		-- alike; only its message tells them apart.
		owned = function()
			local empty = shell.exec_checked("{ " .. timed("wl-paste", "--list-types 2>&1 >/dev/null; } | ") -- system-api: wl-paste's arguments
				.. SystemCommands.path("grep") .. " -qx 'Nothing is copied'") -- system-api: wl-paste's answer
			if empty then return false end
			return nil
		end,
		-- Gives an empty clipboard back empty, not as an owned "" entry.
		clear = function() return shell.exec_checked(timed("wl-copy", "--clear")) == true end,
		-- One advertised type's exact bytes, for a multi-format snapshot.
		read_target = function(target) return M.quiet("wl-paste", "--no-newline --type " .. shell.quote(target)) end, -- system-api: wl-paste's arguments
		write_picture = function(mime, path)
			return timed("wl-copy", "--type " .. shell.quote(mime)) .. " < " .. shell.quote(path) .. " >/dev/null 2>&1"
		end,
	}
end

--- The X11 commands through xclip.
--- @return table
local function xclip_backend(shell)
	local Selection = require("clipboard.adapters.x11_selection_stamp")
	return {
		name  = "xclip",
		read  = M.quiet("xclip", "-selection clipboard -o"), -- system-api: xclip's arguments
		write = SystemCommands.path("xclip") .. " -selection clipboard -in", -- system-api: xclip's arguments
		read_uri_list = M.quiet("xclip", "-selection clipboard -t text/uri-list -o"), -- system-api: xclip's arguments
		-- The ICCCM TARGETS answer: every target the owner can convert to.
		list_types = M.quiet("xclip", "-selection clipboard -t TARGETS -o"), -- system-api: xclip's arguments
		-- xclip exits 1 on an ownerless clipboard and on a failed read alike.
		owned = function() return (Selection.owned()) end,
		-- Gives an unowned clipboard back unowned, not as an owned "" entry.
		clear = function() return Selection.disown() == true end,
		read_target = function(target) return M.quiet("xclip", "-selection clipboard -t " .. shell.quote(target) .. " -o") end, -- system-api: xclip's arguments
		write_picture = function(mime, path)
			return timed("xclip", "-selection clipboard -t " .. shell.quote(mime) .. " -in") .. " < " .. shell.quote(path) .. " >/dev/null 2>&1" -- system-api: xclip's arguments
		end,
	}
end

--- The commands for the running session, or nil when no tool is installed.
--- @param shell table shell_runner.lua: the caller's, which itself waits on files
---   that reach the clipboard.
--- @param display table display_server.lua, the caller's too.
--- @return table|nil { name, read, write, ... }; xsel lacks the optional ones.
function M.current(shell, display)
	if display.is_wayland() then
		return shell.has_command("wl-copy") and shell.has_command("wl-paste") and wayland_backend(shell) or nil
	end
	if not display.is_x11() then return nil end
	if shell.has_command("xclip") then return xclip_backend(shell) end
	if not shell.has_command("xsel") then return nil end
	return {
		name  = "xsel",
		read  = M.quiet("xsel", "--clipboard --output"),
		write = SystemCommands.path("xsel") .. " --clipboard --input",
	}
end

return M
