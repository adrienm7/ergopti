-- _shared/settings/engine/migration/cleanup_session.lua

-- ==============================================================================
-- MODULE: Configuration Cleanup Session
-- DESCRIPTION:
-- Owns the preview and deletion targets for the shared cleanup page. A stale
-- page cannot replace the path, delete additional keys, or reuse a closed scan.
-- A driver may name companion files, each with its own collector: the window
-- lists their unused settings after the main file's, and every file keeps its
-- own preview, backup and conditional publication.
-- ==============================================================================

local Engine = require("settings.engine.migration.unused_keys")
local has_logger, Logger = pcall(require, "core.logger.engine.logger")
if not has_logger then Logger = require("core.logger.engine.shim") end
local M = {}
local sequence = 0

-- Why a removal the engine refused left its file as it was.
local FAILURES = { backup_failed = "backup", unreadable = "unreadable", write_failed = "write" }

--- Previews one file. A reader that raises is a file that cannot be judged.
--- @param target table Engine options of the file.
--- @return table scan
local function preview(target)
	local ok, result = pcall(Engine.find, target)
	if ok then return result end
	Logger.error("ConfigCleanup", "The configuration preview failed: %s.", tostring(result))
	return { status = "unreadable", keys = {} }
end

--- Previews every file: the main one, then each companion with something to
--- offer. A companion that cannot be judged is left out: its owner already
--- refuses it loudly, and it must not close the main file's cleanup.
--- @param opts table Session options.
--- @return table main The main file's scan.
--- @return table pending `{ target, scan }` of each file with unused settings.
local function preview_all(opts)
	local main, pending = preview(opts), {}
	if main.status ~= "ok" then return main, pending end
	if #main.keys > 0 then pending[1] = { target = opts, scan = main } end
	for _, companion in ipairs(opts.companions or {}) do
		local scan = preview(companion)
		if scan.status ~= "ok" then
			Logger.warn("ConfigCleanup", "'%s' is left out of the cleanup: it is %s.", companion.path, scan.status)
		elseif #scan.keys > 0 then
			pending[#pending + 1] = { target = companion, scan = scan }
		end
	end
	return main, pending
end

--- Shows files and their unused settings in the page state.
--- @param state table Page state, edited in place.
--- @param pending table See preview_all.
--- @param fallback string The path shown when no file is listed.
local function show(state, pending, fallback)
	local paths, keys = {}, {}
	for index, file in ipairs(pending) do
		paths[index] = file.target.path
		for _, key in ipairs(file.scan.keys) do keys[#keys + 1] = key end
	end
	state.path = #paths > 0 and table.concat(paths, "\n") or fallback
	state.keys = keys
end

--- Removes one file's previewed settings and hands the result to its owner.
--- @param file table `{ target, scan }`.
--- @return table result The engine's result; a raise is a refused write.
local function remove(file)
	local removal = {}
	for key, value in pairs(file.target) do removal[key] = value end
	removal.keys = file.scan.keys
	removal.expected_source = file.scan.source
	local ok, result = pcall(Engine.remove, removal)
	if not ok then
		Logger.error("ConfigCleanup", "The cleanup transaction failed: %s.", tostring(result))
		return { status = "write_failed" }
	end
	if result.status == "removed" and file.target.on_removed then
		local adopted, detail = pcall(file.target.on_removed, result)
		if not adopted then
			Logger.error("ConfigCleanup", "Configuration was cleaned but adoption failed: %s.", tostring(detail))
		end
	end
	return result
end

--- Creates one host-owned session. Opening alone never writes configuration.
--- @param opts table Engine options, with optional on_removed callback and
---   `companions`, a list of the same options for other files.
--- @return table session
function M.new(opts)
	assert(type(opts) == "table" and type(opts.path) == "string", "cleanup session needs a path")
	sequence = sequence + 1
	local token = tostring(sequence)
	local closed, busy, pending = false, false, nil
	local state = { session = token, path = opts.path, keys = {}, status = "empty" }
	local session = {}

	--- Invalidates all callbacks belonging to the closing window.
	function session:close()
		closed = true
		pending = nil
	end

	local function refresh()
		local main
		main, pending = preview_all(opts)
		show(state, pending, opts.path)
		state.reason_key = "dialog.unused_keys.reason.unreadable"
		state.status = main.status == "ok" and (#pending > 0 and "ready" or "empty") or "failed"
		return state
	end

	--- Cleans the files in order and stops at the first that refuses: what is
	--- already removed is reported, and the rest stays listed for a refresh.
	local function clean()
		local files, removed, backups, refusal = pending, 0, {}, nil
		local left = {}
		for _, file in ipairs(files) do
			local result = refusal == nil and remove(file) or nil
			if result and result.status == "removed" then
				removed, backups[#backups + 1] = removed + result.removed, result.backup
			else
				refusal = refusal or result.status
				left[#left + 1] = file
			end
		end
		-- An adoption can close this session: its files are no longer its own.
		if closed then return end
		pending = left
		if #backups > 0 then
			show(state, left, state.path)
			state.status, state.removed, state.backup = "removed", removed, table.concat(backups, "\n")
		elseif refusal == "changed" then
			state.status = "changed"
		else
			state.status = "failed"
			state.reason_key = "dialog.unused_keys.reason." .. assert(FAILURES[refusal], "unknown cleanup outcome")
		end
	end

	--- Handles an action against this session's exact preview.
	--- @param payload string|table Page request; no filesystem input is accepted.
	--- @return table|nil state
	function session:handle(payload)
		if closed or busy then return nil end
		if payload == "ready" then return pending and state or refresh() end
		if type(payload) ~= "table" then return nil end
		if payload.action == "close" and (payload.session == token or payload.session == "") then
			self:close()
			return nil
		end
		if payload.session ~= token then return nil end
		if payload.action == "refresh" then return refresh() end
		if payload.action ~= "clean" or state.status ~= "ready" then return nil end
		busy = true
		local ok, detail = pcall(clean)
		busy = false
		if not ok then error(detail, 0) end
		-- Adoption can close this session: a closed page is owed no answer.
		if closed then return nil end
		return state
	end

	return session
end

return M
