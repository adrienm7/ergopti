--- _shared/settings/engine/migration/legacy_folder_rows.lua

--- ==============================================================================
--- MODULE: Legacy Folder Report Rows
--- DESCRIPTION:
--- What the rows of a legacy folder migration report stand for on disk: which
--- entries left a former folder, and how they go back to it when a setting that
--- names them cannot be stored. The moves themselves, and the report, belong to
--- legacy_folder_migration_core.lua.
---
--- FEATURES & RATIONALE:
--- 1. Former Parent First: a merge removes the folder it emptied, and a rename
---    needs an existing parent, so that folder is created again before an entry
---    goes back into it.
--- 2. The Report Follows: an entry that came back leaves the moved rows, so two
---    settings inside one folder bring it back once.
--- ==============================================================================

local M = {}

local NativePath = require("core.fs.engine.native_path")





-- ===================================
-- ===================================
-- ======= 1/ Folder spellings =======
-- ===================================
-- ===================================

--- Compares two folder spellings, ignoring trailing separators (a backslash is one only on Windows).
--- @param a string
--- @param b string
--- @return boolean
function M.same_folder(a, b)
	return NativePath.without_trailing_separators(a) == NativePath.without_trailing_separators(b)
end

--- The part of `path` below `folder`, separator first, or nil when `path` is
--- not inside it.
--- @param path string
--- @param folder string
--- @return string|nil rest
function M.below(path, folder)
	local base = NativePath.without_trailing_separators(folder)
	if base == "" or #path <= #base + 1 or path:sub(1, #base) ~= base then return nil end
	local separator = path:sub(#base + 1, #base + 1)
	if not NativePath.separators():find(separator, 1, true) then return nil end
	return NativePath.without_trailing_separators(path:sub(#base + 1))
end





-- ======================================
-- ======================================
-- ======= 2/ Entries of a report =======
-- ======================================
-- ======================================

--- The report rows a holder (see relocated in the core) still stands for: the row itself,
--- or the entries that left the former folder of a merge step.
--- @param report table Report from apply.
--- @param holder table Report row, or merge step of the plan.
--- @return table rows Array of { kind, entry }, empty once they moved back.
function M.held(report, holder)
	local rows = {}
	for _, kind in ipairs({ "moved", "backed_up" }) do
		for _, entry in ipairs(report[kind]) do
			local held = entry == holder
			if holder.from_dir then held = M.same_folder(NativePath.dirname(entry.from) or "", holder.from_dir) end
			if held then rows[#rows + 1] = { kind = kind, entry = entry } end
		end
	end
	return rows
end

--- Creates again a former folder the migration removed, so an entry can be
--- renamed back into it: a rename needs an existing parent.
--- @param report table Report whose removed rows no longer hold afterwards.
--- @param dir string Former folder.
--- @param ports table Native effects.
--- @return boolean ready False when a removed folder could not be created.
local function reopen_folder(report, dir, ports)
	local standing, reopened = {}, false
	for _, removed in ipairs(report.removed or {}) do
		if M.same_folder(removed, dir) or M.below(dir, removed) then
			reopened = true
		else
			standing[#standing + 1] = removed
		end
	end
	if not reopened then return true end
	if not ports.make_dir(dir) then return false end
	report.removed = standing
	return true
end

--- Moves what a holder stands for back to its former place, because a setting
--- that could not be stored still names it.
---
--- An entry that came back is no longer a moved row, so a second setting inside
--- the same folder neither follows it nor moves it back twice.
--- @param report table Report from apply; receives restored rows, or kept rows
---   (restore_failed) for the entries that could not come back.
--- @param holder table Second result of relocated in the core, or a report row.
--- @param ports table Native effects (rename, make_dir).
function M.move_back(report, holder, ports)
	report.restored = report.restored or {}
	if holder.from_dir then reopen_folder(report, holder.from_dir, ports) end
	for _, row in ipairs(M.held(report, holder)) do
		local entry = row.entry
		local back, why = false, "parent_unavailable"
		if reopen_folder(report, NativePath.dirname(entry.from) or "", ports) then
			back, why = ports.rename(entry.to, entry.from)
		end
		if back then
			for index, moved in ipairs(report[row.kind]) do
				if moved == entry then table.remove(report[row.kind], index) break end
			end
			report.restored[#report.restored + 1] = { from = entry.to, to = entry.from }
		else
			report.kept[#report.kept + 1] = { from = entry.to, to = entry.from, reason = "restore_failed",
				detail = why }
		end
	end
end

return M
