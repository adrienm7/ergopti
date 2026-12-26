--- metrics/engine/journal/set_aside.lua

--- ==============================================================================
--- MODULE: Journal Rows Set Aside
--- DESCRIPTION:
--- Keeps the rows of today.log that a closed vault cannot open, in a file next to
--- it, so the rows after them reach the statistics. Without it, a Mac whose
--- Keychain was reset would never read its journal past the first such row.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is lost: a row leaves today.log's reading only once its exact line
---    is in this file, and leaves this file only once the journal took it back.
--- 2. No row is kept twice: a tail that is read again finds its lines here.
--- 3. A stop between the journal's receipt and the update of this file gives rows
---    back a second time. That is preferred to the opposite order, which loses
---    them.
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local Logger = require("core.logger.engine.logger")

local LOG = "keystats.set_aside"

--- Appended to the journal's path.
local SUFFIX = ".sealed"

--- Reads the lines kept so far.
--- @param path string
--- @return table|nil lines In order; nil when the file is there but cannot be read.
local function read_lines(path)
	local text, status = FileSystem.read_with_status(path)
	if status == "absent" then return {} end
	if status ~= "ok" then return nil end
	local lines = {}
	for line in text:gmatch("[^\n]+") do lines[#lines + 1] = line end
	return lines
end

--- Builds the store of one journal.
--- @param journal_path string Path of today.log.
--- @return table store { keep(lines), take_back(open, append) }
function M.new(journal_path)
	local path = journal_path .. SUFFIX
	local store = {}
	local settled = false

	--- Keeps the lines that are not kept yet.
	--- @param lines table Raw journal lines.
	--- @return boolean kept False leaves the journal's cursor where it was.
	function store.keep(lines)
		local kept = read_lines(path)
		if not kept then
			Logger.error(LOG, "The sealed rows set aside cannot be read; the journal waits.")
			return false
		end
		local known, added = {}, 0
		for _, line in ipairs(kept) do known[line] = true end
		for _, line in ipairs(lines) do
			if not known[line] then
				known[line], added = true, added + 1
				kept[#kept + 1] = line
			end
		end
		if added == 0 then return true end
		local written, reason = FileSystem.write(path, table.concat(kept, "\n") .. "\n")
		if written ~= true then
			Logger.error(LOG, "%d sealed row(s) could not be set aside (%s); the journal waits.", added, tostring(reason))
			return false
		end
		settled = false
		Logger.warn(LOG, "%d sealed row(s) set aside until the metrics vault opens.", added)
		return true
	end

	--- Gives back the rows that can be opened now. After a pass, nothing is tried
	--- again until other rows are set aside or the app starts again.
	--- @param open function Receives a raw line; returns its opened entry, or nil.
	--- @param append function Receives the entries and the step to run should the
	---        journal only hold them later; true once it holds them.
	function store.take_back(open, append)
		if settled then return end
		local lines = read_lines(path)
		if not lines then return end
		local entries, left = {}, {}
		for _, line in ipairs(lines) do
			local entry = open(line)
			if entry then entries[#entries + 1] = entry else left[#left + 1] = line end
		end
		if #entries == 0 then
			settled = true
			return
		end
		local removed = false
		local function remove_given_back()
			if removed then return end
			removed = true
			local written, reason = FileSystem.write(path, #left > 0 and table.concat(left, "\n") .. "\n" or "")
			if written ~= true then
				Logger.error(LOG, "The rows given back could not be removed from the set-aside file (%s).", tostring(reason))
			end
			Logger.info(LOG, "%d row(s) set aside went back to the journal, %d kept.", #entries, #left)
			settled = true
		end
		if append(entries, remove_given_back) == true then remove_given_back() end
	end

	return store
end

return M
