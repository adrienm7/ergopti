--- metrics/engine/journal/ledger_ports.lua

--- ==============================================================================
--- MODULE: Ledger File Ports (Linux)
--- DESCRIPTION:
--- The file system as the ledger exporter and the identity resolver use it.
--- ==============================================================================

local M = {}

local SystemCommands = require("core.process.engine.system_commands")
local Publication = require("metrics.engine.journal.ledger_publication")

--- The file ports the daemon gives the exporter and the identity resolver.
--- @return table ports { read_with_status, write, write_new, append, mkdir, size, rename, sync, read_range, list, read }
function M.native()
	local FileSystem = require("core.fs.adapters.file_system")
	local NativeDirectory = require("core.fs.engine.native_directory")
	local uv = require("luv")
	local shell_quote = require("core.text.engine.utils_core").shell_quote
	local ports = { write = FileSystem.write, write_new = FileSystem.write_new, append = FileSystem.append,
		sync = Publication.sync }
	local function lstat(path)
		local called, stat, _, code = pcall(uv.fs_lstat, path)
		if not called then return nil, "error" end
		if type(stat) ~= "table" then return nil, code == "ENOENT" and "absent" or "error" end
		return stat
	end
	--- Exact bytes of a regular file, telling absence from a failed read.
	function ports.read_with_status(path)
		local stat, status = lstat(path)
		if not stat then return nil, status end
		if stat.type ~= "file" then return nil, "error" end
		local handle = io.open(path, "rb")
		if not handle then return nil, "error" end
		local content = handle:read("*a")
		handle:close()
		if type(content) ~= "string" then return nil, "error" end
		return content, "ok"
	end
	function ports.mkdir(path)
		local status = os.execute(SystemCommands.path("mkdir") .. " -p " .. shell_quote(path) .. " 2>/dev/null")
		return (status == true or status == 0) and NativeDirectory.kind(path) == "directory"
	end
	function ports.size(path)
		local stat = lstat(path)
		return stat and stat.type == "file" and tonumber(stat.size) or nil
	end
	function ports.rename(source, destination)
		local called, renamed = pcall(os.rename, source, destination)
		return called and renamed == true
	end
	function ports.read_range(path, offset, length)
		local handle = io.open(path, "rb")
		if not handle then return nil end
		local positioned = handle:seek("set", offset)
		local bytes = positioned == offset and handle:read(length) or nil
		handle:close()
		if length == 0 then return "" end
		return bytes
	end
	function ports.list(path)
		local entries, message, code = NativeDirectory.entries(path)
		if entries == nil and code == "ENOENT" then return {} end
		return entries, message
	end
	ports.read = ports.read_with_status
	return ports
end

return M
