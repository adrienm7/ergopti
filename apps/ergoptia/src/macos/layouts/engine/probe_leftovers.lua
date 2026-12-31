--- layouts/engine/probe_leftovers.lua

--- ==============================================================================
--- MODULE: Probe Leftovers Cleanup (macOS)
--- DESCRIPTION:
--- Removes, at the driver's start, the keyboard layouts the input-source field
--- probe (the macOS TIS register diagnostic) left behind: its
--- EPProbe* layouts in ~/Library/Keyboard Layouts, their entries in the enabled
--- input-source list, and its after-logout marker. A probe run that stopped
--- early, or one that kept a layout for its after-logout questions, otherwise
--- leaves sources such as « EPProbeKeep6125 » in the input menu for good.
---
--- FEATURES & RATIONALE:
--- 1. Only the probe's own names: every removed entry starts with PREFIX, a
---    name no Ergopti layout and no macOS layout uses.
--- 2. Symlinks are removed as links, never followed, so a link cannot make the
---    cleanup delete anything outside the layouts folder.
--- 3. The enabled list is edited only when a leftover was found: an ordinary
---    start spawns no child.
--- 4. Explicit ownership: init() takes every collaborator once and refuses a
---    second call; run() refuses to start before it.
--- 5. Every run opens with a start line naming the folder and closes with a
---    success or an error saying what it found and did: a field report (2026-12-20) found
---    the layouts still there and a log that could not tell whether the
---    cleanup had run, which folder it read or what it saw.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")

local M = {}

local LOG = "keymap.probe_leftovers"

--- Start of every layout name and file the probe writes.
M.PREFIX = "EPProbe"

-- The collaborators init() received; nil until then.
local _deps = nil

--- Whether a layouts-folder entry is one the probe wrote.
--- @param name string Entry name.
--- @return boolean
function M.is_leftover(name)
	if type(name) ~= "string" or name:sub(1, #M.PREFIX) ~= M.PREFIX then return false end
	return name:match("%.keylayout$") ~= nil or name:match("%.bundle$") ~= nil
end

--- Takes the collaborators once.
--- @param deps table { layouts_dir, marker_path, list_dir(dir) -> names, listed, err,
---   kind(path) -> "file"|"directory"|"link"|nil, err (nil, nil when absent), remove(path) -> ok, err,
---   disable_prefix(prefix, label, on_done) -> accepted }.
function M.init(deps)
	if _deps ~= nil then error("probe_leftovers.init called twice", 2) end
	for _, field in ipairs({ "layouts_dir", "marker_path" }) do
		if type(deps[field]) ~= "string" or deps[field] == "" then
			error("probe_leftovers.init: " .. field .. " must be a non-empty string", 2)
		end
	end
	for _, field in ipairs({ "list_dir", "kind", "remove", "disable_prefix" }) do
		if type(deps[field]) ~= "function" then error("probe_leftovers.init: " .. field .. " must be a function", 2) end
	end
	_deps = deps
end

--- Removes one path; a directory is emptied first, a link is never followed.
--- @param path string Absolute path.
--- @return boolean ok
--- @return string|nil err
local function remove_tree(path)
	local kind, kind_err = _deps.kind(path)
	if kind == nil then return false, kind_err or "vanished" end
	if kind == "directory" then
		local names, listed, list_err = _deps.list_dir(path)
		if listed ~= true then return false, list_err or "unlistable" end
		for _, name in ipairs(names) do
			if name ~= "." and name ~= ".." then
				local ok, err = remove_tree(path .. "/" .. name)
				if not ok then return false, err end
			end
		end
	end
	return _deps.remove(path)
end

--- Removes every leftover, then calls on_done(ok, removed, err) once.
--- @param on_done function|nil fn(ok, removed, err): removed lists the entry names.
function M.run(on_done)
	if _deps == nil then error("probe_leftovers.run called before init()", 2) end
	local finished = false
	local function finish(ok, removed, err)
		if finished then return end
		finished = true
		if type(on_done) == "function" then Logger.callback(LOG, "run.done", on_done, ok, removed, err) end
	end
	local dir = _deps.layouts_dir
	-- Opens the run's lifecycle: every exit below closes it with a success or
	-- an error, so the log always shows that the cleanup ran and how it ended.
	Logger.start(LOG, "Looking for input-source probe leftovers in '%s'.", dir)
	local names, listed, list_err = _deps.list_dir(dir)
	local folder_absent = false
	if listed ~= true then
		-- No layouts folder yet means nothing was ever written there.
		local kind, kind_err = _deps.kind(dir)
		if kind == nil and kind_err == nil then names, folder_absent = {}, true else
			Logger.error(LOG, "The keyboard layouts folder '%s' could not be listed: %s.", dir, tostring(list_err))
			return finish(false, {}, list_err)
		end
	end
	local found = {}
	for _, name in ipairs(names) do
		if M.is_leftover(name) then found[#found + 1] = name end
	end
	local marker_kind, marker_err = _deps.kind(_deps.marker_path)
	if marker_kind == nil and marker_err ~= nil then
		Logger.error(LOG, "The probe's after-logout marker could not be read: %s.", tostring(marker_err))
		return finish(false, {}, marker_err)
	end
	local marker_found = marker_kind ~= nil
	if #found == 0 and not marker_found then
		if folder_absent then
			Logger.success(LOG, "No input-source probe leftover: there is no keyboard layouts folder at '%s'.", dir)
		else
			Logger.success(LOG, "No input-source probe leftover in '%s' (%d entries listed).", dir, #names)
		end
		return finish(true, {}, nil)
	end
	Logger.info(LOG, "Removing the input-source probe leftovers from '%s': %s%s.", dir,
		#found > 0 and table.concat(found, ", ") or "no layout", marker_found and ", and the after-logout marker" or "")
	local removed = {}
	for _, name in ipairs(found) do
		local ok, err = remove_tree(dir .. "/" .. name)
		if not ok then
			Logger.error(LOG, "The probe layout '%s' could not be removed: %s.", name, tostring(err))
			return finish(false, removed, err)
		end
		removed[#removed + 1] = name
	end
	if marker_found then
		local ok, err = _deps.remove(_deps.marker_path)
		if not ok then
			Logger.error(LOG, "The probe's after-logout marker could not be removed: %s.", tostring(err))
			return finish(false, removed, err)
		end
	end
	local accepted = _deps.disable_prefix(M.PREFIX, M.PREFIX .. "*", function(ok, _, reason)
		if ok then
			Logger.success(LOG, "Removed %d probe layout(s) and their input-source entries.", #removed)
			finish(ok == true, removed)
		else
			Logger.error(LOG, "The probe layouts' input-source entries could not be removed: %s.", tostring(reason))
			finish(false, removed, reason)
		end
	end)
	if accepted ~= true then
		Logger.error(LOG, "The probe layouts' input-source entries could not be removed: the edit did not start.")
		finish(false, removed, "not_started")
	end
end

--- The production collaborators.
--- @return table deps
function M.production_deps()
	local Dir = require("core.fs.engine.dir")
	local FileSystem = require("core.fs.adapters.file_system")
	local home = os.getenv("HOME")
	if type(home) ~= "string" or home == "" then error("probe_leftovers: HOME is not set", 2) end
	return {
		layouts_dir = home .. "/Library/Keyboard Layouts",
		marker_path = home .. "/" .. require("core.fs._generated.app_dirs").macos.cache_relative .. "/tis-probe/keep.plist",
		list_dir = Dir.try_entries_quiet,
		kind = function(path)
			local attributes, status, detail = FileSystem.classify_no_follow(path)
			if status == "absent" then return nil, nil end
			if status ~= "ok" then return nil, detail end
			if attributes.mode == "link" then return "link" end
			return attributes.mode == "directory" and "directory" or "file"
		end,
		remove = FileSystem.remove_exact,
		disable_prefix = function(prefix, label, on_done)
			return require("layouts.engine.input_sources").disable_keylayout_prefix_async(prefix, label, on_done)
		end,
	}
end

--- Test seam: forgets the collaborators.
function M._reset() _deps = nil end

return M
