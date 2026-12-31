--- common/settings/engine/migration/legacy_folder_migration_core.lua

--- ==============================================================================
--- MODULE: Legacy Folder Migration Core
--- DESCRIPTION:
--- The move of the folders of every former application name (products.json
--- app.former, newest first) into the folders of the current one, shared by the
--- macOS and Linux drivers. A driver builds the plan from the
--- generated app_dirs table and owns every native effect through the ports; this
--- module owns what is moved, what is refused and what the report says.
---
--- FEATURES & RATIONALE:
--- 1. Never Overwrite: an entry moves when nothing but an empty folder exists
---    at its destination. Otherwise the destination stays as it is and the old
---    entry is renamed into the backup folder of the new root, so a folder
---    written by a newer build is never replaced by an older one, every old
---    folder empties and is removed, and the migration has nothing left to do
---    at the next boot. Only a taken backup slot or a failed rename keeps an old
---    entry where it is, with a warning naming both paths.
--- 2. Rename, Not Copy: a move is one rename inside the same home folder. It
---    loses nothing on failure and costs nothing for the multi-gigabyte managed
---    runtimes, so the folders themselves need no copy. The rename port never
---    replaces what exists at its destination, so a newer file published there
---    after the check is kept and the old entry goes to the backup instead.
--- 3. Backup Before Rewrite: paths.toml is the one file whose TEXT changes (a
---    ConfigDirPath or LogsDirPath that named an old default folder). Its
---    previous text is written beside it under the backup suffix first, and an
---    existing backup is never replaced (one holding the same text, left by an
---    interrupted boot, is reused). The new text is staged and renamed over the
---    file, so a refused write never truncates it.
--- 4. Locator Follows Receipts: a key is rewritten only when its old folder
---    actually left (a refused move keeps the old folder, which the file still
---    names). When the new text cannot be published, the configuration folder
---    moves back to the folder the file still names, so boot never selects an
---    empty folder while the user's one sits elsewhere. The former parent the
---    merge removed is created again first, and the report drops the move.
--- 5. Permanent by Decision (maintainer decision, 2026-12-17): the migration
---    is rename infrastructure, kept for good and driven only by the products
---    manifest, so a later rename moves the folders of the name it replaces.
--- 6. Deferred Logging: the drivers run it before their logger opens its folder
---    (the logs folder is one of the moved entries), so the result is a report
---    the driver logs once its logger is ready.
---
--- WINDOWS: settings/engine/migration/legacy_folder_migration.ahk applies the same rules, replayed
--- from the same vectors (common/tests/corpus/paths/legacy_folder_migration_vectors.json).
--- ==============================================================================

local M = {}

local NativePath = require("core.fs.engine.native_path")
local Rows = require("settings.engine.migration.legacy_folder_rows")
local same_folder, below = Rows.same_folder, Rows.below



-- ================================
-- ================================
-- ======= 1/ Entry moves =========
-- ================================
-- ================================

--- Joins a directory and one entry name.
--- @param dir string Absolute directory, with or without a trailing slash.
--- @param name string Entry name.
--- @return string path
local function join(dir, name)
	return (dir:gsub("/+$", "")) .. "/" .. name
end

--- Checks that every port the plan needs is a function.
--- @param ports table Native effects.
local function require_ports(ports)
	assert(type(ports) == "table", "legacy folder migration needs its ports")
	for _, name in ipairs({ "exists", "list", "rename", "make_dir", "remove_empty_dir", "same_object" }) do
		assert(type(ports[name]) == "function", "legacy folder migration port missing: " .. name)
	end
end

--- Renames one entry after creating the parent of its destination.
--- @param from string Old path.
--- @param to string New path, known to be free.
--- @param ports table Native effects.
--- @return boolean moved
--- @return string|nil reason Why it was not moved.
--- @return string|nil detail The rename error.
local function rename_into(from, to, ports)
	local parent = NativePath.dirname(to)
	if parent and parent ~= "" and not ports.make_dir(parent) then return false, "parent_unavailable" end
	local moved, why = ports.rename(from, to)
	if not moved then return false, "rename_failed", why end
	return true
end

--- Moves one old entry into its backup slot, the destination being taken.
--- @param from string Old path.
--- @param to string The taken destination.
--- @param backup string Path the old entry takes.
--- @param ports table Native effects.
--- @param report table Report being filled.
local function back_up_entry(from, to, backup, ports, report)
	if ports.exists(backup) then
		report.kept[#report.kept + 1] = { from = from, to = backup, reason = "backup_exists" }
		return
	end
	local saved, reason, detail = rename_into(from, backup, ports)
	if saved then
		report.backed_up[#report.backed_up + 1] = { from = from, to = backup, taken = to }
	elseif reason == "rename_failed" and ports.exists(backup) then
		-- The backup slot was taken between the check and the rename: the
		-- no-replace rename kept what arrived there.
		report.kept[#report.kept + 1] = { from = from, to = backup, reason = "backup_exists" }
	else
		report.kept[#report.kept + 1] = { from = from, to = backup, reason = reason, detail = detail }
	end
end

--- Moves one entry to its destination, or into the backup folder when the
--- destination holds something.
---
--- The rename port never replaces an existing destination (renameat2
--- RENAME_NOREPLACE, a hard link, an exclusive mkdir reservation or a Win32
--- move without MOVEFILE_REPLACE_EXISTING). The existence checks only choose
--- the slot: a destination that appears between the check and the rename makes
--- the rename fail, and the entry then goes to its backup like any taken name.
--- @param from string Old path.
--- @param to string New path.
--- @param backup string Path the old entry takes when `to` is taken.
--- @param ports table Native effects.
--- @param report table Report being filled.
local function move_entry(from, to, backup, ports, report)
	if not ports.exists(from) then return end
	if ports.exists(to) and ports.same_object(from, to) then
		-- One physical entry reached by two names (a link): nothing to move, and
		-- archiving it as its own clash would take the live entry away.
		report.aliased[#report.aliased + 1] = { from = from, to = to }
		return
	end
	if ports.exists(to) then
		-- An empty folder a newer build created ahead of the migration holds no
		-- data: it gives way to the old entry.
		local left = ports.list(to)
		if not (left and #left == 0 and ports.remove_empty_dir(to)) then
			back_up_entry(from, to, backup, ports, report)
			return
		end
	end
	local moved, reason, detail = rename_into(from, to, ports)
	if moved then
		report.moved[#report.moved + 1] = { from = from, to = to }
	elseif reason == "rename_failed" and ports.exists(to) then
		back_up_entry(from, to, backup, ports, report)
	else
		report.kept[#report.kept + 1] = { from = from, to = to, reason = reason, detail = detail }
	end
end

--- Moves the entries of one merge step, then removes its emptied old folder.
---
--- A folder that cannot be listed is a refusal, not an empty folder: its
--- entries stay where they are and the report names it, so the boot log says
--- why the old settings were not found in the new folder.
--- @param step table Merge step (from_dir, to_dir, backup_dir, entries, left).
--- @param ports table Native effects.
--- @param report table Report being filled.
local function merge_entries(step, ports, report)
	local listed, list_error
	if step.entries then
		listed = step.entries
	else
		listed, list_error = ports.list(step.from_dir)
	end
	if type(listed) ~= "table" then
		report.kept[#report.kept + 1] = { from = step.from_dir, to = step.to_dir, reason = "list_failed",
			detail = list_error }
		return
	end
	-- A copy: the named entries come from the generated app_dirs table. The
	-- `left` names are another owner's and stay where they are.
	local left_in_place = {}
	for _, name in ipairs(step.left or {}) do left_in_place[name] = true end
	local names = {}
	for _, name in ipairs(listed) do
		if not left_in_place[name] then names[#names + 1] = name end
	end
	table.sort(names)
	for _, name in ipairs(names) do
		move_entry(join(step.from_dir, name), join(step.to_dir, name), join(step.backup_dir, name), ports, report)
	end
	-- A folder already gone once its entries left has nothing to remove.
	if not ports.exists(step.from_dir) then return end
	local left, left_error = ports.list(step.from_dir)
	if type(left) ~= "table" then
		report.kept[#report.kept + 1] = { from = step.from_dir, to = step.to_dir, reason = "list_failed",
			detail = left_error }
	elseif #left == 0 then
		if ports.remove_empty_dir(step.from_dir) then
			report.removed[#report.removed + 1] = step.from_dir
		else
			report.kept[#report.kept + 1] = { from = step.from_dir, to = step.from_dir, reason = "remove_failed" }
		end
	end
end

--- Applies a plan of folder moves.
---
--- Each step is either a single move (`from`, `to`, `backup`) or a merge
--- (`from_dir`, `to_dir`, `backup_dir`, optional `entries`, optional `left`):
--- every entry of `from_dir` (or only the named ones), except the names in
--- `left`, moves to the same name in `to_dir`, or to the same name in
--- `backup_dir` when that name is taken, and `from_dir` is removed once it is
--- empty. A merge keeps entries it is not asked to move.
--- @param plan table Array of steps.
--- @param ports table exists, list (names, or nil and an error when the folder
---   cannot be listed), rename (never replacing), make_dir, remove_empty_dir,
---   same_object(a, b) (true when both names reach one physical entry).
--- @return table report { moved = {{from,to}}, backed_up = {{from,to,taken}},
---   kept = {{from,to,reason}}, removed = {dir}, aliased = {{from,to}} }.
function M.apply(plan, ports)
	assert(type(plan) == "table", "legacy folder migration needs a plan")
	require_ports(ports)
	local report = { moved = {}, backed_up = {}, kept = {}, removed = {}, aliased = {} }
	for index, step in ipairs(plan) do
		if step.from then
			assert(type(step.to) == "string" and type(step.backup) == "string",
				"legacy folder migration step " .. index .. " needs to and backup")
			move_entry(step.from, step.to, step.backup, ports, report)
		else
			assert(type(step.from_dir) == "string" and type(step.to_dir) == "string"
				and type(step.backup_dir) == "string",
				"legacy folder migration step " .. index .. " needs from_dir, to_dir and backup_dir")
		end
		if step.from_dir and ports.exists(step.from_dir) then
			if ports.exists(step.to_dir) and ports.same_object(step.from_dir, step.to_dir) then
				-- The old folder is a link to the new one: its entries are the live
				-- ones, and its backup folder lies inside it.
				report.aliased[#report.aliased + 1] = { from = step.from_dir, to = step.to_dir }
			else
				merge_entries(step, ports, report)
			end
		end
	end
	return report
end





-- =====================================
-- =====================================
-- ======= 2/ paths.toml rewrite =======
-- =====================================
-- =====================================

--- The folder a custom locator names in place of `renamed.from`: the same
--- parent, with the folder named `renamed.to`. Only a folder whose last name is
--- exactly the old one is renamed, or its `renamed.to` subfolder (the logs
--- owner appends one to a folder not named after the application); any other
--- custom folder is kept.
--- @param value string Current value, without its trailing separator.
--- @param renamed table { from, to } folder names.
--- @return string|nil new
local function renamed_folder(value, renamed)
	local folder = value
	if NativePath.basename(folder) == renamed.to then folder = NativePath.dirname(folder) or "" end
	if NativePath.basename(folder) ~= renamed.from then return nil end
	local parent = NativePath.dirname(folder)
	if not parent then return nil end
	return folder:sub(1, #parent + 1) .. renamed.to
end

--- The new value of one locator, or nil when the rule does not name it.
--- @param value string Current value.
--- @param rule table { old, new, under, renamed }.
--- @return string|nil new
local function rebased(value, rule)
	if value == "" then return nil end
	local trailing = value:sub(#NativePath.without_trailing_separators(value) + 1)
	for _, old in ipairs(rule.old) do
		if same_folder(value, old) then return NativePath.without_trailing_separators(rule.new) .. trailing end
		local rest = below(value, old)
		if rest then return NativePath.without_trailing_separators(rule.under or rule.new) .. rest .. trailing end
	end
	if rule.renamed then
		local new = renamed_folder(NativePath.without_trailing_separators(value), rule.renamed)
		if new then return new .. trailing end
	end
	return nil
end

--- The characters of a TOML basic-string escape, by the letter after `\`.
local ESCAPES = { b = "\b", t = "\t", n = "\n", f = "\f", r = "\r", ['"'] = '"', ["\\"] = "\\" }

--- Encodes one code point as UTF-8 (LuaJIT has no utf8 library).
--- @param code integer
--- @return string|nil bytes Nil for a value TOML does not admit.
local function utf8_char(code)
	if code < 0 or code > 0x10FFFF or (code >= 0xD800 and code <= 0xDFFF) then return nil end
	if code < 0x80 then return string.char(code) end
	if code < 0x800 then return string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40) end
	if code < 0x10000 then
		return string.char(0xE0 + math.floor(code / 0x1000), 0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
	end
	return string.char(0xF0 + math.floor(code / 0x40000), 0x80 + math.floor(code / 0x1000) % 0x40,
		0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
end

--- Reads one single-line TOML string starting at `at`.
--- @param line string
--- @param at integer Index of the opening quote.
--- @return string|nil value Decoded value; nil when the line holds no valid string there.
--- @return integer|nil after Index after the closing quote.
--- @return string|nil kind "basic" or "literal".
local function read_string(line, at)
	local quote = line:sub(at, at)
	if quote == "'" then
		local close = line:find("'", at + 1, true)
		if not close then return nil end
		return line:sub(at + 1, close - 1), close + 1, "literal"
	end
	if quote ~= '"' then return nil end
	local parts, index = {}, at + 1
	while index <= #line do
		local char = line:sub(index, index)
		if char == '"' then return table.concat(parts), index + 1, "basic" end
		if char == "\\" then
			local letter = line:sub(index + 1, index + 1)
			if ESCAPES[letter] then
				parts[#parts + 1] = ESCAPES[letter]
				index = index + 2
			elseif letter == "u" or letter == "U" then
				local width = letter == "u" and 4 or 8
				local hex = line:sub(index + 2, index + 1 + width)
				local char_bytes = #hex == width and hex:match("^%x+$") and utf8_char(tonumber(hex, 16))
				if not char_bytes then return nil end
				parts[#parts + 1] = char_bytes
				index = index + 2 + width
			else
				return nil
			end
		else
			parts[#parts + 1] = char
			index = index + 1
		end
	end
	return nil
end

--- Spells a value as a TOML string of the same kind as the one it replaces.
--- A literal string cannot hold a quote or a control character; such a value
--- becomes a basic string.
--- @param value string
--- @param kind string "basic" or "literal".
--- @return string
local function spell_string(value, kind)
	if kind == "literal" and not value:find("[%c']") then return "'" .. value .. "'" end
	return '"' .. value:gsub('[%c"\\]', function(char)
		for letter, escaped in pairs(ESCAPES) do
			if escaped == char then return "\\" .. letter end
		end
		return string.format("\\u%04X", char:byte())
	end) .. '"'
end

--- Splits one `key = "value"` line of paths.toml, as the boot TOML reader
--- reads it: a bare or quoted key, and a basic or literal single-line string.
--- @param line string
--- @return table|nil parts { indent, key, key_text, spacing, value, kind, rest }.
local function parse_assignment(line)
	local indent = line:match("^%s*")
	local at = #indent + 1
	local key, key_text, after
	local bare = line:match("^[%w_%-]+", at)
	if bare then
		key, key_text, after = bare, bare, at + #bare
	else
		local kind
		key, after, kind = read_string(line, at)
		if not key then return nil end
		key_text = line:sub(at, after - 1)
		if kind == nil then return nil end
	end
	local spacing = line:match("^%s*=%s*", after)
	if not spacing then return nil end
	local value, value_after, kind = read_string(line, after + #spacing)
	if not value then return nil end
	return { indent = indent, key = key, key_text = key_text, spacing = spacing, value = value, kind = kind,
		rest = line:sub(value_after) }
end

--- The value of the first `key = "value"` line of paths.toml, as the boot
--- TOML reader reads it.
--- @param text string paths.toml content.
--- @param key string Key to read.
--- @return string|nil value Nil when no line assigns it.
function M.paths_value(text, key)
	assert(type(text) == "string", "paths.toml text must be a string")
	for line in text:gmatch("[^\n]+") do
		local parts = parse_assignment(line)
		if parts and parts.key == key then return parts.value end
	end
	return nil
end

--- Rewrites the paths.toml keys that name an old default folder.
---
--- Only a `Key = "value"` line whose value is one of the key's old spellings,
--- or a folder below one, is changed: the old folder itself becomes `new`, a
--- folder below it the same folder below `under` (where the old folder went;
--- `new` by default), with the same trailing separator. A rule with `renamed`
--- = { from, to } also changes a custom folder whose last name is exactly
--- `from` into the same parent's `to`; every other custom folder is kept. A quoted key and a
--- literal string are read as the boot TOML reader reads them, and the new
--- value keeps the string kind of the old one. Every other line is kept byte
--- for byte, comments included.
--- @param text string paths.toml content.
--- @param rewrites table Array of { key, old = {spellings}, new, under, renamed }.
--- @return string|nil rewritten New text, or nil when nothing changed.
function M.rewrite_paths_text(text, rewrites)
	assert(type(text) == "string", "paths.toml text must be a string")
	local changed = false
	local out = text:gsub("([^\n]*)", function(line)
		local parts = parse_assignment(line)
		if not parts then return line end
		for _, rule in ipairs(rewrites) do
			if rule.key == parts.key then
				local new = rebased(parts.value, rule)
				if new and new ~= parts.value then
					changed = true
					return parts.indent .. parts.key_text .. parts.spacing .. spell_string(new, parts.kind) .. parts.rest
				end
				if new then return line end
			end
		end
		return line
	end)
	return changed and out or nil
end

--- Whether the folder, or an entry below it, could not leave it: a setting
--- naming the folder keeps naming it until a later start moves the rest. An
--- emptied folder that could not be removed holds nothing any more.
--- @param report table Report from apply.
--- @param folder string Former folder.
--- @return boolean
local function holds_refused(report, folder)
	for _, entry in ipairs(report.kept) do
		if entry.reason ~= "remove_failed" and (same_folder(entry.from, folder) or below(entry.from, folder)) then
			return true
		end
	end
	return false
end

--- Where a path went, from the moves of a report.
---
--- A path that is a moved or backed-up entry, or lies below one, is the same
--- path below where that entry went. With the plan, the former folder of a
--- merge is the folder its entries joined, as soon as one of them left or the
--- folder was found empty, removed or not.
--- @param report table Report from apply.
--- @param path string Absolute path.
--- @param plan table|nil The plan given to apply.
--- @return string|nil relocated Nil when nothing holding it moved.
--- @return table|nil holder What moved, for legacy_folder_rows move_back: the report row of the
---   entry, or the merge step whose former folder the path names.
function M.relocated(report, path, plan)
	for _, kind in ipairs({ "moved", "backed_up" }) do
		for _, entry in ipairs(report[kind]) do
			if same_folder(path, entry.from) then return NativePath.without_trailing_separators(entry.to), entry end
			local rest = below(path, entry.from)
			if rest then return NativePath.without_trailing_separators(entry.to) .. rest, entry end
		end
	end
	for _, step in ipairs(plan or {}) do
		if step.from_dir and same_folder(path, step.from_dir) and not holds_refused(report, step.from_dir) then
			local left = #Rows.held(report, step) > 0
			for _, dir in ipairs(report.removed) do left = left or same_folder(dir, step.from_dir) end
			-- What was refused elsewhere in it returned above: this row says it is empty.
			for _, entry in ipairs(report.kept) do left = left or same_folder(entry.from, step.from_dir) end
			if left then return NativePath.without_trailing_separators(step.to_dir), step end
		end
	end
	return nil
end

--- The suffix of the private stage files the publication writes and renames.
local STAGE_SUFFIX = ".migration-stage"

--- Rewrites paths.toml, keeping its previous text as a backup first.
---
--- Both files are written to a stage beside them and renamed into place: the
--- backup with the no-replace rename, the file itself with an atomic replace,
--- so a refused or partial write leaves paths.toml exactly as it was. An
--- existing backup holding the current text (an earlier boot stopped after
--- writing it) is reused; one holding other text is never replaced.
--- @param path string paths.toml.
--- @param rewrites table See rewrite_paths_text.
--- @param backup_suffix string Suffix of the backup file.
--- @param ports table exists, read(path) -> text|nil, write(path, text) -> bool,
---   rename (never replacing), replace(from, to) -> bool (atomic), remove(path).
--- @return string outcome "absent", "unchanged", "rewritten", or the refusal
---   "read_failed", "backup_taken", "backup_refused" or "write_refused".
function M.rewrite_paths_file(path, rewrites, backup_suffix, ports)
	if not ports.exists(path) then return "absent" end
	local text = ports.read(path)
	if type(text) ~= "string" then return "read_failed" end
	local rewritten = M.rewrite_paths_text(text, rewrites)
	if not rewritten then return "unchanged" end
	local backup = path .. backup_suffix
	if ports.exists(backup) then
		if ports.read(backup) ~= text then return "backup_taken" end
	else
		-- The stage names are written by this migration alone.
		local stage = backup .. STAGE_SUFFIX
		ports.remove(stage)
		if not (ports.write(stage, text) and ports.rename(stage, backup)) then
			ports.remove(stage)
			return "backup_refused"
		end
	end
	local stage = path .. STAGE_SUFFIX
	ports.remove(stage)
	if not (ports.write(stage, rewritten) and ports.replace(stage, path)) then
		ports.remove(stage)
		return "write_refused"
	end
	return "rewritten"
end

--- The outcome a report records for one old folder. An emptied folder that could
--- not be removed has none: like an absent one, it holds nothing a setting needs.
--- @param report table Report from apply.
--- @param source string Absolute old folder.
--- @return string|nil kind "moved", "backed_up" or "kept".
--- @return table|nil entry The report row.
local function outcome_of(report, source)
	for _, kind in ipairs({ "moved", "backed_up", "kept" }) do
		for _, entry in ipairs(report[kind]) do
			if entry.reason ~= "remove_failed" and same_folder(entry.from, source) then return kind, entry end
		end
	end
	return nil
end

--- Keeps the rewrites whose old folder did not stay where it was.
---
--- A rule without a `source` is kept as it is. A rule whose source was kept
--- (its move was refused, or a backup slot was taken), or still holds an entry
--- that was, is dropped: the old folder still holds the data the file names. A rule whose source moved
--- rebases a folder chosen below it to where the source went.
--- @param rules table Array of { key, old, new, source }.
--- @param report table Report from apply.
--- @return table rewrites For rewrite_paths_text.
function M.settle_rewrites(rules, report)
	local settled = {}
	for _, rule in ipairs(rules) do
		local kind, entry = nil, nil
		if rule.source then kind, entry = outcome_of(report, rule.source) end
		-- An emptied folder that would not go holds nothing: it is named no more.
		if kind == "kept" and entry.reason == "remove_failed" then kind = nil end
		if kind == "moved" or kind == "backed_up" then
			-- A folder chosen below the old one is where its ancestor went, the
			-- backup included; the old folder itself becomes the new default.
			settled[#settled + 1] = { key = rule.key, old = rule.old, new = rule.new, under = entry.to,
				renamed = rule.renamed }
		elseif kind ~= "kept" and not (rule.source and holds_refused(report, rule.source)) then
			settled[#settled + 1] = rule
		end
	end
	return settled
end

--- Outcomes of rewrite_paths_file after which paths.toml still names old folders.
local REFUSED = { read_failed = true, backup_taken = true, backup_refused = true, write_refused = true }

--- Rewrites paths.toml from what moved, and when it cannot, moves each
--- `restorable` folder back to the old path the file still names.
--- @param path string paths.toml.
--- @param rules table Array of { key, old, new, source, restorable }.
--- @param backup_suffix string Suffix of the backup file.
--- @param report table Report from apply; receives paths_file and restored rows.
--- @param ports table The ports of apply and rewrite_paths_file.
function M.publish_paths_file(path, rules, backup_suffix, report, ports)
	report.restored = report.restored or {}
	report.paths_file = M.rewrite_paths_file(path, M.settle_rewrites(rules, report), backup_suffix, ports)
	if not REFUSED[report.paths_file] then return end
	for _, rule in ipairs(rules) do
		local kind, entry = nil, nil
		if rule.restorable and rule.source then kind, entry = outcome_of(report, rule.source) end
		if kind == "moved" or kind == "backed_up" then Rows.move_back(report, entry, ports) end
	end
end




-- ================================
-- ================================
-- ======= 3/ Report ==============
-- ================================
-- ================================

--- What a kept row's reason means, for its warning.
local KEPT_REASONS = {
	backup_exists = "a backup already exists",
	list_failed = "its folder could not be listed",
	remove_failed = "its emptied folder could not be removed",
	restore_failed = "it could not be moved back to the folder its locator names",
	refused = "the setting naming it could not be stored",
}

--- Why paths.toml still names an old folder, for its warning.
local PATHS_FILE_REFUSALS = {
	read_failed = "it could not be read",
	backup_taken = "its backup name already holds other text",
	backup_refused = "its backup could not be written",
	write_refused = "its new text could not be written (the backup beside it holds the previous text)",
}

--- The kept reasons that are a refused move rather than a clash: the old entry
--- is still where it was because the system refused to move it (or to store
--- the setting naming it), so the application would start on the new, empty
--- folder while the user's data sits in the old one. A taken backup slot
--- (backup_exists) and an emptied folder left behind (remove_failed) keep no
--- data away from the new folder and stay warnings.
local FAILED_MOVES = {
	rename_failed = true,
	parent_unavailable = true,
	list_failed = true,
	restore_failed = true,
	refused = true,
}

--- The rows of a report whose move failed, for the driver's blocking message
--- (maintainer decision, 2026-12-16: fail fast, never start on an empty folder).
--- @param report table Report from apply (and publish_paths_file).
--- @return table failures Array of the kept rows { from, to, reason, detail }.
function M.failures(report)
	assert(type(report) == "table" and type(report.kept) == "table", "legacy folder migration needs a report")
	local out = {}
	for _, entry in ipairs(report.kept) do
		if FAILED_MOVES[entry.reason] then out[#out + 1] = entry end
	end
	return out
end

--- Logs a migration report through the driver's logger.
--- @param logger table Logger with info and warn.
--- @param log string Logger module name.
--- @param report table Report from apply, with an optional paths_file outcome.
function M.log_report(logger, log, report)
	for _, entry in ipairs(report.moved) do
		logger.info(log, "Moved legacy folder entry %s to %s.", entry.from, entry.to)
	end
	for _, entry in ipairs(report.backed_up) do
		logger.warn(log, "Moved legacy folder entry %s to the backup %s: %s is already taken.", entry.from,
			entry.to, entry.taken)
	end
	for _, entry in ipairs(report.kept) do
		logger.warn(log, "Kept legacy folder entry %s: %s at %s (%s).", entry.from,
			KEPT_REASONS[entry.reason] or "it could not be moved", entry.to, tostring(entry.detail or entry.reason))
	end
	for _, dir in ipairs(report.removed) do
		logger.info(log, "Removed the emptied legacy folder %s.", dir)
	end
	for _, entry in ipairs(report.aliased or {}) do
		logger.info(log, "Left legacy folder entry %s: it is %s under another name.", entry.from, entry.to)
	end
	if report.paths_file == "rewritten" then
		logger.info(log, "paths.toml now names the new default folders; its previous text is kept beside it.")
	elseif PATHS_FILE_REFUSALS[report.paths_file] then
		logger.warn(log, "paths.toml still names an old default folder: %s.", PATHS_FILE_REFUSALS[report.paths_file])
	end
	for _, entry in ipairs(report.restored or {}) do
		logger.warn(log, "Moved %s back to %s, the folder its locator still names.", entry.from, entry.to)
	end
end

return M
