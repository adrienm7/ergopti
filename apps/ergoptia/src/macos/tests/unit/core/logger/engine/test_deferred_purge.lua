--- tests/unit/core/logger/engine/test_deferred_purge.lua

--- ==============================================================================
--- MODULE: Logger — Old-Log Purge Spawns Nothing (perf + correctness regression)
--- DESCRIPTION:
--- Locks down two properties of M._purge_old_logs():
---   1. It spawns ZERO subprocesses. It is reached from a deferred hs.timer, and
---      ShellRunner.exec is `pcall(hs.execute, cmd)` — fully synchronous. The old
---      implementation ran a `find | while read … date … rm` pipeline forking
---      basename + sed + two `date` calls PER log file, plus a `stat` per
---      sub-file, all on the MAIN THREAD. Deferring it by 5 s moved that off the
---      boot path and straight into the window where the keystroke event tap is
---      armed and the user is typing — strictly worse than at boot, where it was
---      at least invisible. Only "no subprocess at all" actually fixes it.
---   2. It purges the errors-only sink. Ergoptia_errors_YYYY-MM-DD.log was
---      NEVER deleted: `basename … | sed 's/Ergoptia_//'` yields
---      "errors_2026-06-01", `date -j -f %Y-%m-%d` cannot parse that, the `&&`
---      short-circuited and no `rm` ever ran. The file grew without bound,
---      contradicting the module header's documented retention policy.
---
--- ROOT CAUSE ENCODED: `#exec_log == 0` is the load-bearing assertion. The
--- previous version of this file only asserted that firing the deferred callback
--- ran `find` — which is precisely why the blocking shell work was invisible to
--- CI: the test demanded the very thing that made the driver stutter.
---
--- FEATURES & RATIONALE:
--- 1. ShellRunner stub: records every exec() command, so "no subprocess" is an
---    assertion about observed behaviour, not about source text. Installed BEFORE
---    requiring the logger so its lazy require resolves to the stub.
--- 2. Filesystem stub: a hand-rolled hs.fs.dir iterator (faithful to the real
---    two-return-value contract) plus a captured os.remove, so the exact set of
---    deleted paths is observable without touching the real filesystem.
--- 3. Full restore: package.loaded entries, hs.timer.doAfter, hs.fs.* and
---    os.remove are all restored so no stub leaks into later test files.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Stub the shell adapter and reload the logger fresh so init_log_path picks it up.
local _real_logger_loaded = package.loaded["core.logger.engine.logger"]
local _real_shell_loaded  = package.loaded["core.process.adapters.shell_runner"]

local exec_log = {}
package.loaded["core.process.adapters.shell_runner"] = {
	exec = function(cmd) exec_log[#exec_log + 1] = tostring(cmd); return "" end,
}
package.loaded["core.logger.engine.logger"] = nil
local Logger = require("core.logger.engine.logger")

helpers.admit_logger_privacy(Logger)

-- Retention window passed to every purge call in this file.
local RETENTION_DAYS = 14

-- Several runs of this file can go on at once: the system hands out a name of its own to each.
local SCRATCH_NAME = os.tmpname()
local SCRATCH = SCRATCH_NAME:gsub("\\", "/") .. "_logs/"
local TEST_LOG_DIR = SCRATCH .. "purge/"

--- True when any recorded exec command matches a Lua pattern.
local function any_exec_matches(pat)
	for _, c in ipairs(exec_log) do
		if c:find(pat) then return true end
	end
	return false
end

--- True when `list` contains a path ending in `name`.
local function contains_name(list, name)
	for _, p in ipairs(list) do
		if p:find(name, 1, true) then return true end
	end
	return false
end

--- Runs `body` with hs.fs.dir / hs.fs.attributes / os.remove replaced by capturing
--- stubs, then restores every one of them.
---
--- The directory iterator mirrors real Hammerspoon: hs.fs.dir returns BOTH an
--- iterator and a directory object, and the iterator rejects any other state — so
--- production code that drops the second return value fails here exactly as it
--- would against the real API.
--- @param entries table Array of entry names the fake directory should yield.
--- @param body function Callback receiving the list of removed paths.
local function with_fake_log_dir(entries, body)
	local hs            = _G.hs
	local saved_dir     = hs.fs.dir
	local saved_attrs   = hs.fs.symlinkAttributes
	local saved_remove  = os.remove

	hs.fs.dir = function(_path)
		local index      = 0
		local dir_object = setmetatable({}, { __name = "hs.fs.dir directory object" })
		return function(state)
			if state ~= dir_object then
				error("directory metatable expected", 2)
			end
			index = index + 1
			return entries[index]
		end, dir_object
	end
	-- Every entry is a regular file modified today: a retired topical sub-file
	-- is removed whatever its age.
	hs.fs.symlinkAttributes = function(_path)
		return { mode = "file", modification = os.time() }
	end

	local removed = {}
	os.remove = function(path) removed[#removed + 1] = tostring(path) ; return true end

	local ok, err = pcall(body, removed)

	os.remove        = saved_remove
	hs.fs.dir        = saved_dir
	hs.fs.symlinkAttributes = saved_attrs

	if not ok then error(err, 0) end
end

helpers.describe("logger — old-log purge is deferred AND spawns no subprocess", function()
	helpers.it("init_log_path defers the purge, and the deferred callback purges without forking", function()
		local hs = _G.hs
		local saved_doAfter = hs.timer.doAfter
		local deferred = {}
		-- Record the scheduled callback WITHOUT firing it.
		hs.timer.doAfter = function(_delay, fn) deferred[#deferred + 1] = fn end

		exec_log = {}
		Logger.init_log_path(SCRATCH .. "deferred/", RETENTION_DAYS)

		helpers.assert_true(not any_exec_matches("find "),
			"the purge must NOT run synchronously during init_log_path")
		helpers.assert_true(#deferred >= 1,
			"the purge must be scheduled via hs.timer.doAfter")

		hs.timer.doAfter = saved_doAfter

		-- Driving the deferred callback must actually perform the purge — and must
		-- do so without issuing a single shell command.
		with_fake_log_dir({ ".", "..", "Ergoptia_2000-01-01.log" }, function(removed)
			exec_log = {}
			for _, fn in ipairs(deferred) do pcall(fn) end

			helpers.assert_true(contains_name(removed, "Ergoptia_2000-01-01.log"),
				"the deferred callback must actually delete a stale daily log")
			helpers.assert_true(#exec_log == 0,
				"the deferred purge must spawn ZERO subprocesses — ShellRunner.exec is synchronous "
				.. "and it runs while the event tap is armed and the user is typing")
		end)
	end)

	helpers.it("exposes _purge_old_logs for direct invocation", function()
		helpers.assert_eq(type(Logger._purge_old_logs), "function")
	end)

	helpers.it("_purge_old_logs is a no-op on an empty path (fail-safe)", function()
		exec_log = {}
		Logger._purge_old_logs("", RETENTION_DAYS)
		helpers.assert_true(#exec_log == 0, "an empty log dir must not spawn any shell work")
	end)

	helpers.it("purges stale daily logs and the errors sink without spawning a subprocess", function()
		local today = os.date("%Y-%m-%d")
		local entries = {
			".", "..",
			"Ergoptia_2000-01-01.log",
			"Ergoptia_errors_2000-01-01.log",
			"ErgoptiPlus_llm.log",
			"Ergoptia_" .. today .. ".log",
			"Ergoptia_errors_" .. today .. ".log",
		}

		with_fake_log_dir(entries, function(removed)
			exec_log = {}
			Logger._purge_old_logs(TEST_LOG_DIR, RETENTION_DAYS)

			-- THE load-bearing assertion: the purge runs on the main thread, so any
			-- subprocess it forks is a stall the user feels mid-keystroke.
			helpers.assert_true(#exec_log == 0,
				"_purge_old_logs must spawn ZERO subprocesses — ShellRunner.exec blocks the main thread")

			helpers.assert_true(contains_name(removed, "Ergoptia_errors_2000-01-01.log"),
				"the errors-only sink MUST be purged — the old shell pipeline could never match it, "
				.. "so Ergoptia_errors_*.log grew without bound")
			helpers.assert_true(contains_name(removed, "Ergoptia_2000-01-01.log"),
				"a stale main daily log must still be purged")
			helpers.assert_true(contains_name(removed, "ErgoptiPlus_llm.log"),
				"a retired topical sub-file must be purged even when modified today")

			helpers.assert_true(not contains_name(removed, "Ergoptia_" .. today .. ".log"),
				"today's main log must NEVER be purged — it is the file being written to")
			helpers.assert_true(not contains_name(removed, "Ergoptia_errors_" .. today .. ".log"),
				"today's errors sink must NEVER be purged")
		end)
	end)

	helpers.it("deletes every retired topical sub-file and nothing else in the folder", function()
		-- The retired names go by exact name and only as regular files, whatever
		-- their age; a link named like one, a file that only shares the prefix and
		-- today's daily log stay (one daily log only, 2026-11-25).
		local retired = require("core.fs.engine.app_dirs").files.retired_topical_logs
		helpers.assert_eq(#retired, 13, "the thirteen retired topical names")
		local today_log = "Ergoptia_" .. os.date("%Y-%m-%d") .. ".log"
		local entries = { ".", "..", today_log, "Ergoptia_notes.txt" }
		for _, name in ipairs(retired) do entries[#entries + 1] = name end
		local link = TEST_LOG_DIR .. retired[1]

		with_fake_log_dir(entries, function(removed)
			local hs = _G.hs
			local regular = hs.fs.symlinkAttributes
			hs.fs.symlinkAttributes = function(path)
				if path == link then return { mode = "link", modification = os.time() } end
				return regular(path)
			end
			Logger._purge_old_logs(TEST_LOG_DIR, RETENTION_DAYS)
			hs.fs.symlinkAttributes = regular

			for index = 2, #retired do
				helpers.assert_true(contains_name(removed, retired[index]),
					retired[index] .. " must be deleted by the purge")
			end
			helpers.assert_true(not contains_name(removed, retired[1]),
				"a link named like a retired file is never removed")
			helpers.assert_true(not contains_name(removed, today_log), "today's daily log stays")
			helpers.assert_true(not contains_name(removed, "Ergoptia_notes.txt"),
				"a file that only shares the prefix stays")
			helpers.assert_eq(#removed, #retired - 1, "nothing else is removed")
		end)
	end)

	helpers.it("macos-retired-prefix-cleanup: deletes the daily logs of the former app name whatever their date", function()
		-- The app was ErgoptiPlus until 1.2.0 (decision D9): its daily logs match
		-- neither current prefix, so without files.retired_prefixes no purge would
		-- ever reach them. A link or an undated file under the old prefix stays.
		local listed = "|" .. table.concat(require("core.fs.engine.app_dirs").files.retired_prefixes, "|") .. "|"
		helpers.assert_true(listed:find("|ErgoptiPlus_|", 1, true) ~= nil, "the 1.1.x prefix stays retired")
		helpers.assert_true(listed:find("|ErgoptiPlus_errors_|", 1, true) ~= nil, "the 1.1.x errors prefix stays retired")
		local today = os.date("%Y-%m-%d")
		local old = { "ErgoptiPlus_" .. today .. ".log", "ErgoptiPlus_errors_" .. today .. ".log", "ErgoptiPlus_2026-01-02.log" }
		local today_log = "Ergoptia_" .. today .. ".log"
		local entries = { ".", "..", today_log, "ErgoptiPlus_notes.log", "ErgoptiPlus_2026-01-03.log" }
		for _, name in ipairs(old) do entries[#entries + 1] = name end
		local link = TEST_LOG_DIR .. "ErgoptiPlus_2026-01-03.log"

		with_fake_log_dir(entries, function(removed)
			local hs = _G.hs
			local regular = hs.fs.symlinkAttributes
			hs.fs.symlinkAttributes = function(path)
				if path == link then return { mode = "link", modification = os.time() } end
				return regular(path)
			end
			Logger._purge_old_logs(TEST_LOG_DIR, RETENTION_DAYS)
			hs.fs.symlinkAttributes = regular

			for _, name in ipairs(old) do
				helpers.assert_true(contains_name(removed, name), name .. " must be deleted by the first purge")
			end
			helpers.assert_true(not contains_name(removed, "ErgoptiPlus_2026-01-03.log"), "a link is never removed")
			helpers.assert_true(not contains_name(removed, "ErgoptiPlus_notes.log"), "an undated file stays")
			helpers.assert_true(not contains_name(removed, today_log), "today's daily log stays")
			helpers.assert_eq(#removed, #old, "nothing else is removed")
		end)
	end)

	helpers.it("degrades with a warning instead of throwing when the filesystem port is missing", function()
		local hs = _G.hs
		local saved_fs = hs.fs
		hs.fs = nil

		local captured = {}
		Logger.set_sink(function(line) captured[#captured + 1] = line end)

		exec_log = {}
		local ok, purge_err = pcall(Logger._purge_old_logs, TEST_LOG_DIR, RETENTION_DAYS)

		Logger.set_sink(nil)
		hs.fs = saved_fs

		helpers.assert_nil(purge_err, "and must report none: " .. tostring(purge_err))
		helpers.assert_true(ok, "a missing filesystem port must degrade, not throw")
		helpers.assert_true(#exec_log == 0, "the degraded path must not fall back to shelling out")

		local warned = false
		for _, line in ipairs(captured) do
			if line:find("[WARNING]", 1, true) and line:find("purge skipped", 1, true) then
				warned = true
				break
			end
		end
		helpers.assert_true(warned, "the skipped purge must be logged, never swallowed silently")
	end)
end)

-- Restore the real modules so subsequent test files are unaffected.
package.loaded["core.process.adapters.shell_runner"] = _real_shell_loaded
package.loaded["core.logger.engine.logger"]            = _real_logger_loaded
os.execute('rm -rf "' .. SCRATCH .. '"')
os.remove(SCRATCH_NAME)
