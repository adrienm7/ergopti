--- clipboard/adapters/owner.lua

--- ==============================================================================
--- MODULE: Multi-Format Clipboard Restore (Linux)
--- DESCRIPTION:
--- Puts a saved clipboard back with every format it held, through the native
--- owner child (clipboard/adapters/owner_worker.lua), so a borrower can run on
--- a clipboard holding HTML, an image or copied files next to its text, as
--- Windows (ClipboardAll) and macOS (readAllData) do.
---
--- FEATURES & RATIONALE:
--- 1. Probe before borrowing: the clipboard adapter asks available() before its
---    first write, so a session where the owner cannot run (no LuaJIT FFI, no
---    data-control on GNOME's Wayland) keeps the refusal instead of losing
---    formats on restore.
--- 2. The snapshot goes through a private mktemp file, never a heredoc: images
---    hold NUL bytes the shell cannot carry. The child removes it once read.
--- 3. The child's exit status is the receipt: 0 means the selection is taken.
--- 4. For a payload about to be pasted, the caller asks for a report: the child
---    then says which formats an application took (paste_report.lua).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local PasteReport = require("clipboard.adapters.paste_report")
local Shell = require("core.process.adapters.shell_runner")
local DisplayServer = require("core.ui.engine.display_server")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "clipboard.adapters.owner"

-- Seconds the owner may take to read the snapshot and take the selection
-- before it forks; a stalled display must not hold a borrower longer.
local OWNER_TIMEOUT_S = 3




-- ===============================================
-- ===============================================
-- ======= 1/ Command ============================
-- ===============================================
-- ===============================================

--- The owner backend of this session.
--- @return string|nil kind "x11" or "wayland".
--- @return string|nil soname The library the child loads.
local function session_backend()
	local Runtime = require("_generated.native_runtime")
	if DisplayServer.is_wayland() then return "wayland", Runtime.optional.wayland_client end
	if DisplayServer.is_x11() then return "x11", Runtime.x11 end
end

--- Composes the owner command line.
--- @param mode string "probe" or "own".
--- @param path string|nil Snapshot file for "own".
--- @param report_path string|nil Report file the child creates for "own".
--- @return string|nil command nil when the owner cannot run here.
local function owner_command(mode, path, report_path)
	local kind, soname = session_backend()
	if not kind then return nil end
	-- The child needs LuaJIT's FFI, which only the daemon's own interpreter is
	-- known to have.
	if not pcall(require, "ffi") then return nil end
	local loaded, uv = pcall(require, "luv")
	if not loaded or type(uv.exepath) ~= "function" then return nil end
	local executable = uv.exepath()
	if type(executable) ~= "string" or executable:sub(1, 1) ~= "/" then return nil end
	local worker = require("core.fs.engine.paths").driver_root() .. "/clipboard/adapters/owner_worker.lua"
	local parts = { SystemCommands.fill("@{timeout}"), tostring(OWNER_TIMEOUT_S), Shell.quote(executable), Shell.quote(worker), mode, kind,
		Shell.quote(soname) }
	if path then parts[#parts + 1] = Shell.quote(path) end
	if report_path then parts[#parts + 1] = Shell.quote(report_path) end
	return table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1"
end




-- ===============================================
-- ===============================================
-- ======= 2/ Public API =========================
-- ===============================================
-- ===============================================

--- Whether this session can restore a multi-format clipboard.
--- @return boolean
function M.available()
	local command = owner_command("probe")
	if not command then return false end
	return Shell.run(command) == true
end

--- Writes the snapshot file the child reads and removes.
--- @param path string
--- @param targets table
--- @return boolean written
local function write_snapshot(path, targets)
	local file = io.open(path, "wb")
	if not file then return false end
	local written = file:write(require("clipboard.adapters.owner_worker").encode(targets)) ~= nil
	return file:close() and written
end

--- A private file for one snapshot.
--- @return string|nil path
local function private_file()
	local runtime_dir = os.getenv("XDG_RUNTIME_DIR")
	local made, path = Shell.exec_checked(runtime_dir and runtime_dir ~= ""
		and SystemCommands.path("mktemp") .. " -p " .. Shell.quote(runtime_dir) .. " ergopti-clipboard.XXXXXX"
		or SystemCommands.path("mktemp"))
	path = made and path:match("^(/[^\n]+)\n?$") or nil
	if not path then Logger.error(LOG, "No private file for the clipboard snapshot.") end
	return path
end

--- Runs `use` on a private file holding these bytes, which is then removed.
--- @param bytes string
--- @param use function fn(path) -> boolean
--- @return boolean
function M.with_private_file(bytes, use)
	local path = private_file()
	if not path then return false end
	local file = io.open(path, "wb")
	local written = file ~= nil and file:write(bytes) ~= nil and file:close() == true
	local used = written and use(path) == true
	os.remove(path)
	return used
end

--- Takes the clipboard with every saved target.
--- @param targets table Ordered { { name, data } }.
--- @param reported boolean|nil True to learn which formats applications take.
--- @return boolean taken
--- @return table|nil report From paste_report.lua, nil when none was asked or possible.
function M.write(targets, reported)
	assert(type(targets) == "table" and #targets > 0, "clipboard owner needs at least one target")
	local path = private_file()
	if not path then return false end
	-- Beside the snapshot, whose random name nobody else holds.
	local report_path = reported and path .. ".taken" or nil
	local command = write_snapshot(path, targets) and owner_command("own", path, report_path) or nil
	local taken = command ~= nil and Shell.run(command) == true
	-- The child removes the file once read; one that never started leaves it.
	os.remove(path)
	local report = report_path and PasteReport.open(report_path) or nil
	if taken then return true, report end
	Logger.error(LOG, "The clipboard owner did not take the selection back.")
	if report then report.close() end
	return false
end

return M
