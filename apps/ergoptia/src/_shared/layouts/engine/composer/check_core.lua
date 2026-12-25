--- _shared/layouts/engine/composer/check_core.lua

--- ==============================================================================
--- MODULE: Layout Composer Check (Shared)
--- DESCRIPTION:
--- The steps of the Debug menu's one-click « Test the composed layout » on
--- macOS and Linux (the Windows host does the same in
--- windows/layouts/ui/layout_manager/composer_check.ahk, with the same step identities):
--- builds the shipped small composition, installs it through the composer's
--- real save path, verifies the installed copy against its record, asks the
--- driver whether the host is ready to type the layout, removes the
--- composition again, and reports each step to the report of
--- diagnostics/engine/field_check/report.lua.
---
--- FEATURES & RATIONALE:
--- 1. Never overwrites the user's work: when a composition is already stored,
---    installed or in use, the check only verifies that one (no save, no
---    removal) and says so in its mode step. Otherwise what it installs is
---    removed at the end, whatever happened in between.
--- 2. Nothing is selected: the save runs with use = false, so the typing
---    layout and the input source in use stay as they were.
--- 3. PURE Lua: every operation is injected through env, so the same steps run
---    against fixtures in the portable suite and against the real driver
---    through the adapters (macos/layouts/engine/composer/check.lua,
---    linux/layouts/engine/composer/check.lua).
--- 4. Settle once: finish runs exactly once, even if a port calls back twice.
--- 5. A finding is a WARNING, never an ERROR: what the check observes about the
---    layout under test (a composition saved but not installed, a copy that
---    fails its record, an install the composer refused) is recorded as a
---    failed step in the evidence record, which is the verdict. An ERROR line
---    opens the error window, and the field run reloads the daemon seconds
---    later, killing it. ERROR is kept for the check's own faults: shipped
---    files missing, a probe that raised, its own composition left behind.
--- ==============================================================================

local Report = require("diagnostics.engine.field_check.report")

local M = {}

--- Identity of the check in its evidence record; the Windows record carries the same.
M.CHECK_ID = "composer"

--- The not-run code when the host's install prerequisite is missing.
M.PREREQUISITE_MISSING = "python_not_installed"

local PASS, FAIL, INFO, SKIP = Report.STATE_PASS, Report.STATE_FAIL, Report.STATE_INFO, Report.STATE_SKIP

--- Runs the check.
--- env: composer_id, declaration_path, registry (composer_save, composer_remove),
---   deps (what the registry takes as its last argument, or nil), snapshot() ->
---   { installed, active, record_error }, read_fixture() -> { declaration,
---   keylayout } | nil, err, exists(path), read_copy() -> text | nil, sha256(text,
---   callback), host_ready(installed_info, entry) -> state, value (or
---   host_ready_async(installed_info, entry, ready(state, value))), log(level,
---   message, ...), and optionally prerequisite_code / prerequisite_name: the
---   registry failure code of a missing install prerequisite, which skips the
---   check instead of failing it.
--- @param env table
--- @param report table From field_check_report.new_report.
--- @param finish function Called once when the report is complete.
function M.run(env, report, finish)
	local settled = false
	local function done()
		if settled then return end
		settled = true
		finish()
	end
	--- Records a step unless it is already there: a late callback of a run that
	--- already failed must not raise.
	local function step(id, state, value)
		if not report.has(id) then report.step(id, state, value) end
	end

	local fresh = false
	local cleanup, verify

	--- Removes what a fresh run installed, then reports.
	cleanup = function()
		if not fresh then
			step("composer_cleanup", SKIP, "kept")
			done()
			return
		end
		local answered = false
		local dispatched, dispatch_err = pcall(env.registry.composer_remove, function(ok, code)
			answered = true
			if not ok then
				env.log("error", "The check composition was not removed (%s).", tostring(code))
				step("composer_cleanup", FAIL, code or "failed")
				done()
				return
			end
			local snapshot = env.snapshot()
			local left = (snapshot.installed or {})[env.composer_id] ~= nil or env.exists(env.declaration_path)
			step("composer_cleanup", left and FAIL or PASS, left and "left_behind" or nil)
			done()
		end, env.deps)
		if not dispatched and answered then error(dispatch_err, 0) end
		if not dispatched then
			env.log("error", "The check composition could not be removed: %s", tostring(dispatch_err))
			step("composer_cleanup", FAIL, "refused")
			done()
		end
	end

	--- The installed copy against its record, then the driver's readiness.
	verify = function(info)
		local snapshot = env.snapshot()
		local entry = (snapshot.installed or {})[env.composer_id]
		-- A composition saved while its installation failed has no record: that is
		-- the failed install to look at, not an unreadable file.
		if entry == nil then
			env.log("warn", "The composition is saved but was never installed: no installed layout records it.")
			step("composer_copy", FAIL, "not_installed")
			step("composer_ready", SKIP, "no_copy")
			cleanup()
			return
		end
		local text = env.read_copy()
		if type(text) ~= "string" then
			env.log("warn", "The installed composition is recorded but its file is missing or unreadable.")
			step("composer_copy", FAIL, "unreadable")
			step("composer_ready", SKIP, "no_copy")
			cleanup()
			return
		end
		env.sha256(text, function(digest)
			if digest ~= entry.sha256 then
				env.log("warn", "The installed composition no longer matches its record.")
				step("composer_copy", FAIL, "digest_mismatch")
				step("composer_ready", SKIP, "no_copy")
				cleanup()
				return
			end
			step("composer_copy", PASS)
			-- A host whose readiness is read by another process answers later
			-- (macOS reads it from a fresh process): host_ready_async.
			if env.host_ready_async ~= nil then
				local answered = false
				local function ready(state, value)
					if answered then return end
					answered = true
					step("composer_ready", state, value)
					cleanup()
				end
				local ok, err = pcall(env.host_ready_async, info, entry, ready)
				if not ok then
					env.log("error", "The readiness probe raised: %s", tostring(err))
					ready(FAIL, "probe_raised")
				end
				return
			end
			local ok, state, value = pcall(env.host_ready, info, entry)
			if ok then
				step("composer_ready", state, value)
			else
				env.log("error", "The readiness probe raised: %s", tostring(state))
				step("composer_ready", FAIL, "probe_raised")
			end
			cleanup()
		end)
	end

	local fixture, fixture_err = env.read_fixture()
	if type(fixture) ~= "table" or type(fixture.declaration) ~= "string" or type(fixture.keylayout) ~= "string" then
		env.log("error", "The shipped check composition cannot be read: %s", tostring(fixture_err))
		step("composer_fixture", FAIL, "unreadable")
		done()
		return
	end
	step("composer_fixture", PASS)

	local snapshot = env.snapshot()
	if snapshot.record_error ~= nil then
		env.log("warn", "The installed layouts cannot be read: %s", tostring(snapshot.record_error))
		step("composer_mode", FAIL, "record_unreadable")
		done()
		return
	end
	local existing = (snapshot.installed or {})[env.composer_id] ~= nil or snapshot.active == env.composer_id
		or env.exists(env.declaration_path)
	if existing then
		step("composer_mode", INFO, "existing")
		step("composer_install", SKIP, "kept")
		verify(nil)
		return
	end
	step("composer_mode", INFO, "fresh")
	fresh = true
	local answered = false
	local dispatched, dispatch_err = pcall(env.registry.composer_save,
		{ declaration = fixture.declaration, keylayout = fixture.keylayout, use = false },
		function(ok, code, detail, _used, info)
			answered = true
			-- A missing interpreter the host installs on consent (Linux: Ergopti's
			-- own Python) is not the composer's failure: the check did not run.
			if not ok and env.prerequisite_code ~= nil and code == env.prerequisite_code then
				env.log("warn", "The check composition needs %s, which is not installed (%s).",
					env.prerequisite_name, tostring(detail))
				-- The reason travels as the host's own closed code (Linux: the
				-- managed Python failure, such as python_download_failed).
				local reason = type(detail) == "string" and detail:match("^([%l_]+):") or nil
				step("composer_install", SKIP, reason or M.PREREQUISITE_MISSING)
				report.not_run(M.PREREQUISITE_MISSING)
				cleanup()
				return
			end
			if not ok then
				env.log("warn", "The check composition was not installed (%s).", tostring(code))
				step("composer_install", FAIL, code or "failed")
				cleanup()
				return
			end
			step("composer_install", PASS)
			verify(info)
		end, env.deps)
	if not dispatched and answered then error(dispatch_err, 0) end
	if not dispatched then
		env.log("error", "The check composition could not be installed: %s", tostring(dispatch_err))
		step("composer_install", FAIL, "refused")
		cleanup()
	end
end

-- Where the shipped check composition lives, under the shared tree.
local FIXTURE_DIR = "layouts/data/composer_check/"

--- Reads the shipped check composition through the driver's file reader.
--- @param read function read(path) -> string|nil
--- @param shared function shared(rel) -> path of a shared file, nil when the tree is unreachable
--- @return table|nil fixture { declaration, keylayout }
--- @return string|nil error
function M.read_fixture(read, shared)
	local declaration_path = shared(FIXTURE_DIR .. "composition.json")
	local keylayout_path = shared(FIXTURE_DIR .. "composed.keylayout")
	if type(declaration_path) ~= "string" or type(keylayout_path) ~= "string" then
		return nil, "the shared tree is unreachable"
	end
	local declaration, keylayout = read(declaration_path), read(keylayout_path)
	if type(declaration) ~= "string" or type(keylayout) ~= "string" then
		return nil, "the shipped check composition is unreadable"
	end
	return { declaration = declaration, keylayout = keylayout }
end

--- Adds the registry reads every driver's env shares: the snapshot, the shipped
--- check composition (a test may replace it), the installed copy and its digest.
--- @param env table The driver's env, completed in place.
--- @param registry table The driver's layout registry module.
--- @param deps table|nil Its collaborators.
--- @param composer_id string The composed layout's id.
--- @param read function read(path) -> string|nil
--- @param shared function shared(rel) -> path of a shared file
--- @param read_fixture function|nil A test's replacement of the shipped composition.
function M.registry_reads(env, registry, deps, composer_id, read, shared, read_fixture)
	function env.snapshot() return registry.snapshot(deps) end
	function env.read_fixture()
		if read_fixture then return read_fixture() end
		return M.read_fixture(read, shared)
	end
	function env.read_copy() return (registry.read_local_copy(composer_id, deps)) end
	function env.sha256(text, callback) registry.sha256_text(text, callback, deps) end
end

return M
