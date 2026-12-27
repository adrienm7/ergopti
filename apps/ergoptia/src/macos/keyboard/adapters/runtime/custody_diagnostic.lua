--- keyboard/adapters/runtime/custody_diagnostic.lua

--- ==============================================================================
--- MODULE: Owned Runtime Custody Diagnostic
--- DESCRIPTION:
--- Names the folder or file that made the native capture refuse the installed
--- remap runtime with the `runtime` proof, in the log, so nobody has to type
--- ls or find in a Terminal (field report 2026-12-19).
---
--- FEATURES & RATIONALE:
--- 1. Same Rules As The Proof: the native publisher
---    (InstalledRuntimePublisher.hpp) admits the tree only when every
---    folder from / to the runtime folder, and every node below it, is owned by
---    root, is writable by neither its group nor others, carries no ACL, is a
---    folder or a regular file and, for a file, has a single link. This module
---    checks those very rules on the `ls -lde` lines it reads.
--- 2. Read-Only And Asynchronous: two listings through the field check runner,
---    never a change to the tree, never a wait on the main thread.
--- 3. Once Per Launch: a refused capture is retried; the diagnostic runs at the
---    first refusal only, so the log is not flooded.
--- 4. Bounded Output: at most MAX_LINES offending nodes are logged, with their
---    total, so a broken tree of thousands of files stays readable.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Timings = require("core.timing.engine.timings")

local LOG = "runtime_custody"

--- The most offending nodes one diagnostic logs.
M.MAX_LINES = Timings.count("adapters", "runtime_custody_max_logged_nodes")

--- Seconds each listing may take before it is retired.
M.TIMEOUT_S = Timings.sec("adapters", "runtime_custody_listing_timeout_ms")

local LS = "/bin/ls"

local _ran = false

local function exec(...) return require("diagnostics.adapters.field_check_ports").exec(...) end

--- The folders from / down to the runtime folder, in order.
--- @param runtime_dir string Absolute runtime folder.
--- @return table paths
function M.anchors(runtime_dir)
	assert(type(runtime_dir) == "string" and runtime_dir:sub(1, 1) == "/", "runtime_dir must be absolute")
	local paths = { "/" }
	local current = ""
	for part in runtime_dir:gmatch("[^/]+") do
		current = current .. "/" .. part
		paths[#paths + 1] = current
	end
	return paths
end

--- The proof rules one `ls -l` mode, link count and owner break.
--- @param mode string The ten-or-eleven-character mode field (e.g. drwxr-xr-x+).
--- @param links number|nil Link count.
--- @param owner string Owner name.
--- @return table problems Short English names, empty when the node passes.
function M.problems(mode, links, owner)
	local problems = {}
	local kind = mode:sub(1, 1)
	if owner ~= "root" then problems[#problems + 1] = "owner " .. owner .. ", not root" end
	if mode:sub(6, 6) == "w" then problems[#problems + 1] = "group-writable" end
	if mode:sub(9, 9) == "w" then problems[#problems + 1] = "writable by others" end
	if mode:sub(11, 11) == "+" then problems[#problems + 1] = "has an ACL" end
	if kind == "l" then
		problems[#problems + 1] = "symbolic link"
	elseif kind ~= "d" and kind ~= "-" then
		problems[#problems + 1] = "neither a folder nor a regular file"
	elseif kind == "-" and links and links > 1 then
		problems[#problems + 1] = links .. " hard links"
	end
	return problems
end

--- Parses one `ls -l` entry line.
--- @param line string
--- @return table|nil entry { mode, links, owner, name }
local function entry_of(line)
	local mode, links, owner, rest = line:match("^([%-bcdlpsw][%-rwxsStT]+[@+]?)%s+(%d+)%s+(%S+)%s+%S+%s+(.*)$")
	if not mode then return nil end
	-- size, then month day time-or-year, then the name.
	local name = rest:match("^%S+%s+%S+%s+%S+%s+%S+%s+(.+)$")
	if mode:sub(-1) == "@" then mode = mode:sub(1, -2) end
	return { mode = mode, links = tonumber(links), owner = owner, name = name or rest }
end

--- Every entry of an `ls -lde` listing with its ACL rules, in order; the
--- launcher identity diagnostic reads the bundle's anchors with it.
--- @param text string|nil The listing.
--- @return table entries { mode, links, owner, name, acl = { rules } }
function M.parse_listing(text)
	local entries = {}
	for line in (text or ""):gmatch("[^\n]+") do
		local rule = line:match("^%s+%d+:%s*(.+)$")
		if rule and #entries > 0 then
			local acl = entries[#entries].acl
			acl[#acl + 1] = rule
		else
			local entry = entry_of(line)
			if entry then entry.acl = {}; entries[#entries + 1] = entry end
		end
	end
	return entries
end

--- Turns the two listings into the lines the log shows.
--- @param anchors_out string `ls -lde` of the anchor folders.
--- @param tree_out string `ls -leRA` of the runtime folder (may be empty).
--- @return table result { lines, offending, culprit }
function M.summarize(anchors_out, tree_out)
	local lines, offending, culprit = {}, 0, nil
	local function report(path, entry, acl)
		local problems = M.problems(entry.mode, entry.links, entry.owner)
		if #problems == 0 then return end
		offending = offending + 1
		culprit = culprit or path
		if offending <= M.MAX_LINES then
			local text = string.format("%s %s %s: %s", entry.mode, entry.owner, path, table.concat(problems, ", "))
			if #acl > 0 then text = text .. " [ACL " .. table.concat(acl, "; ") .. "]" end
			lines[#lines + 1] = text
		end
	end
	-- An entry line, then its ACL entries ("<n>: <rule>"), for both listings.
	local function scan(text, path_of)
		local pending, acl, folder = nil, {}, nil
		local function flush()
			if pending then report(path_of(pending, folder), pending, acl) end
			pending, acl = nil, {}
		end
		for line in (text or ""):gmatch("[^\n]+") do
			local header = line:match("^(/.*):$")
			local rule = line:match("^%s+%d+:%s*(.+)$")
			if header then
				flush(); folder = header
			elseif rule and pending then
				acl[#acl + 1] = rule
			else
				local entry = entry_of(line)
				if entry then flush(); pending = entry end
			end
		end
		flush()
	end
	scan(anchors_out, function(entry) return entry.name end)
	scan(tree_out, function(entry, folder)
		if entry.name == "." or entry.name == ".." then return nil end
		local name = entry.name:gsub(" %-> .*$", "")
		return folder and (folder .. "/" .. name) or name
	end)
	if offending > M.MAX_LINES then
		lines[#lines + 1] = string.format("… and %d more offending node(s)", offending - M.MAX_LINES)
	end
	return { lines = lines, offending = offending, culprit = culprit }
end

--- Reads both listings and summarizes them; the field report's owned runtime
--- step and the refusal log share it.
--- @param exec function fn(executable, args, timeout_s, callback(code, stdout, stderr)).
--- @param runtime_dir string Absolute runtime folder.
--- @param callback function fn(result, errors) with summarize's result and the listings' stderr lines.
function M.collect(exec, runtime_dir, callback)
	local args = { "-lde" }
	for _, path in ipairs(M.anchors(runtime_dir)) do args[#args + 1] = path end
	exec(LS, args, M.TIMEOUT_S, function(_, anchors_out, anchors_err)
		exec(LS, { "-leRA", runtime_dir }, M.TIMEOUT_S, function(_, tree_out, tree_err)
			local errors = {}
			-- A listing without an error text must not hide the other one's.
			for _, text in ipairs({ anchors_err or "", tree_err or "" }) do
				for line in tostring(text):gmatch("[^\n]+") do errors[#errors + 1] = line end
			end
			callback(M.summarize(anchors_out, tree_out), errors)
		end)
	end)
end

--- The field report value of a summarized tree: step values carry no path,
--- the offending nodes go to the log the report attaches.
--- @param result table summarize's result.
--- @return string value `clean` or `broken_<count>`.
function M.verdict(result)
	if result.offending == 0 then return "clean" end
	return "broken_" .. result.offending
end

--- Writes a summarized tree to the log.
--- @param result table summarize's result.
--- @param errors table Listing stderr lines.
--- @param runtime_dir string Absolute runtime folder.
function M.log_result(result, errors, runtime_dir)
	for _, line in ipairs(errors) do Logger.warn(LOG, "Listing refused: %s", line) end
	if result.offending == 0 then
		Logger.success(LOG, "Every folder and file of %s passes the custody rules; a refusal is a signature or a change during the check.", runtime_dir)
		return
	end
	for _, line in ipairs(result.lines) do Logger.warn(LOG, "Custody: %s", line) end
	Logger.success(LOG, "%d node(s) break the custody rules; the first is %s.", result.offending, result.culprit)
end

--- Lists the runtime tree into the log, start and outcome paired.
--- @param exec_fn function The listing runner (collect's exec).
--- @param runtime_dir string Absolute runtime folder.
--- @param on_done function|nil fn(result) once both listings are read.
function M.diagnose(exec_fn, runtime_dir, on_done)
	Logger.start(LOG, "Listing the custody of %s by the capture's proof rules…", runtime_dir)
	M.collect(exec_fn, runtime_dir, function(result, errors)
		M.log_result(result, errors, runtime_dir)
		if on_done then on_done(result) end
	end)
end

--- Logs why the runtime tree fails the native custody proof, once per launch.
--- @param runtime_dir string Absolute runtime folder (ke_paths OWNED.RUNTIME_DIR).
--- @param on_done function|nil fn(result) once both listings are read.
--- @return boolean started False when it already ran this launch.
function M.run_once(runtime_dir, on_done)
	if _ran then return false end
	_ran = true
	M.diagnose(exec, runtime_dir, on_done)
	return true
end

--- Clears the once-per-launch guard (tests only).
function M._reset() _ran = false end

return M
