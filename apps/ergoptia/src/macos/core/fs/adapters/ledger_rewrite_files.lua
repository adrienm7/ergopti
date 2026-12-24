--- core/fs/adapters/ledger_rewrite_files.lua

--- ==============================================================================
--- MODULE: Ledger Rewrite Files (Hammerspoon)
--- DESCRIPTION:
--- The file ports of the shared ledger rewrite
--- (_shared/metrics/engine/journal/ledger_rewrite.lua) over this Mac's data.sql:
--- bounded reads of the ledger, verified writes into the stage beside it, a
--- flush to disk that does not hold the run loop, and the final replacement.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local LedgerAppend = require("core.fs.adapters.ledger_append")
local ShellRunner = require("core.process.adapters.shell_runner")

local LOG = "core.fs.adapters.ledger_rewrite_files"

--- Suffix of the stage, the one the Windows rewrite uses.
M.STAGE_SUFFIX = ".migrating"

--- The identity of a ledger file, which a replacement changes and an append keeps.
--- @param path string
--- @return string|nil identity
function M.identity(path)
	local attributes = hs.fs.attributes(path)
	if type(attributes) ~= "table" or attributes.mode ~= "file" then return nil end
	return string.format("%s:%s", tostring(attributes.dev), tostring(attributes.ino))
end

--- Creates the ports of one ledger.
--- @param path string Absolute path of data.sql.
--- @param is_idle function Whether no ingest batch is waiting to be appended.
--- @param stage_suffix string|nil The stage's own suffix; two rewrites never share one.
--- @return table files
function M.new(path, is_idle, stage_suffix)
	local stage = path .. (stage_suffix or M.STAGE_SUFFIX)
	-- nil before the flush of the finished stage, then "pending" or "done"
	local flush = nil
	local files = { stage = stage }

	function files.read(offset, count)
		local handle = io.open(path, "rb")
		if not handle then return nil end
		local bytes = nil
		if handle:seek("set", offset) == offset then bytes = handle:read(count) or "" end
		handle:close()
		return bytes
	end

	--- A resumed copy may find a longer stage: the bytes it writes again are as
	--- long as those a stop left there, so the stage ends at its exact size.
	function files.write(offset, text)
		-- One open: a refused "r+b" must not fall back to the mode that empties the stage.
		local handle = io.open(stage, offset > 0 and "r+b" or "w+b")
		if not handle then return false end
		local ok = handle:seek("end") >= offset and handle:seek("set", offset) == offset
			and handle:write(text) == handle and handle:flush() ~= nil
			and handle:seek("set", offset) == offset and handle:read(#text) == text
		return handle:close() == true and ok == true
	end

	--- Asks for the finished stage to reach the disk before it replaces anything.
	local function start_flush()
		flush = "pending"
		local task = ShellRunner.spawn("/bin/sync", {}, function(exit_code)
			if exit_code ~= 0 then Logger.warn(LOG, "The rewritten ledger was not flushed to disk before its publication.") end
			flush = "done"
		end)
		if type(task) ~= "table" or task.start() ~= true then
			Logger.warn(LOG, "The rewritten ledger could not be flushed to disk before its publication.")
			flush = "done"
		end
	end

	function files.publish(source_size, stage_size)
		if not is_idle() then return "wait" end
		if flush == nil then start_flush() end
		if flush ~= "done" then return "wait" end
		return LedgerAppend.replace(path, stage, source_size, stage_size)
	end

	function files.discard() os.remove(stage) end

	return files
end

return M
