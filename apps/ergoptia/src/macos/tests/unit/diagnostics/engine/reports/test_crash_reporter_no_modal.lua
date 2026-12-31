--- tests/unit/diagnostics/engine/reports/test_crash_reporter_no_modal.lua

--- ==============================================================================
--- MODULE: Regression — the crash reporter never opens a blocking modal
--- DESCRIPTION:
--- crash_reporter.prompt_user ended in dialog_util.block_alert, i.e.
--- hs.dialog.blockAlert. A modal alert runs a NESTED RUN LOOP: the main thread
--- stops dead — every event tap, timer and hotkey in the driver with it — until a
--- human clicks the button. core/ui/engine/dialog_util.lua:57-58 documents exactly this
--- ("Modal dialogs block the main thread and its default runloop, meaning
--- hs.timer.doAfter will NOT fire until AFTER the dialog is dismissed").
---
--- ROOT CAUSE ENCODED: a reporter that freezes the driver is worse than the
--- failure it reports, and it freezes it precisely when something has already
--- gone wrong. The outcome is now announced with a non-blocking notification that
--- names the saved report path — the same single piece of information, delivered
--- without stopping the run loop.
---
--- FEATURES & RATIONALE:
--- 1. Two independent tripwires: hs.dialog.blockAlert AND lib.dialog_util.
---    block_alert both set a flag and RAISE. Either one being reached fails the
---    test even if a future refactor swaps which layer is called.
--- 2. Notification capture: lib.notifications is stubbed so the dispatched title
---    and body are inspectable, proving the user is still told what happened.
--- 3. Both outcomes covered: a save that succeeds (path must be named) and a save
---    that fails (must still notify, still no modal).
--- ==============================================================================

local helpers = require("tests.helpers")

-- Several runs of this file can go on at once: the system hands out a name of its own to each.
local SCRATCH_NAME = os.tmpname()
local SCRATCH = SCRATCH_NAME:gsub("\\", "/") .. "_crash/"

--- Creates a directory and every missing ancestor, on both POSIX and Windows.
--- hs.fs.mkdir is stubbed under the headless harness and creates nothing, so a
--- test that wants M.save() to actually succeed must build the tree itself.
--- @param path string Absolute directory path.
local function mkdir_p(path)
	if package.config:sub(1, 1) == "\\" then
		os.execute('mkdir "' .. path:gsub("/", "\\") .. '" 2>nul')
	else
		os.execute('mkdir -p "' .. path .. '"')
	end
end

--- Loads crash_reporter under stubs that make any modal call explode and record
--- every notification dispatched.
--- @param config_dir string|nil Logs folder the report should be written under.
--- @return table, table, table The module, the modal tripwire state, the notifications.
local function load_with_tripwires(config_dir)
	local modal = { opened = false }
	local notifications = {}

	local hs_overrides = {
		dialog = {
			blockAlert = function()
				modal.opened = true
				error("hs.dialog.blockAlert must never be reached from the crash reporter")
			end,
			alert          = function() return "OK" end,
			textPrompt     = function() return "OK", "" end,
			chooseFromList = function() return nil end,
		},
	}

	package.loaded["diagnostics.engine.reports.crash_reporter"] = nil
	local CrashReporter = helpers.load_with_stubs("diagnostics.engine.reports.crash_reporter", hs_overrides)

	-- dialog_util is the only route the module ever used to reach blockAlert; a
	-- raising stub makes a lingering modal call impossible to miss.
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function()
			modal.opened = true
			error("lib.dialog_util.block_alert must never be reached from the crash reporter")
		end,
	}

	package.loaded["core.ui.engine.notifications"] = {
		notify = function(title, body, kind)
			notifications[#notifications + 1] = { title = title, body = body, kind = kind }
		end,
	}

	-- This module verifies notification/modal behavior, not the FileSystem
	-- adapter's separately tested hard-link publication. Preserve real file I/O
	-- while providing the exact create-if-absent result contract needed by save().
	package.loaded["core.fs.adapters.file_system"] = {
		create_if_absent = function(path, content)
			local existing = io.open(path, "r")
			if existing then
				existing:close()
				return false, "exists"
			end
			local file, open_err = io.open(path, "w")
			if not file then return false, "error", open_err end
			local wrote, write_err = file:write(content)
			local closed, close_err = file:close()
			if not wrote or closed ~= true then
				return false, "error", write_err or close_err or "write failed"
			end
			return true, "created"
		end,
	}

	if config_dir then
		-- The logger is the one resolver of the crash-reports folder.
		local Logger = require("core.logger.engine.logger")
		Logger.crash_reports_dir = function() return config_dir .. "crash_reports/" end
		-- save() refuses a report its privacy redactor cannot answer for (52525d33);
		-- this test is about the notification, so the real logger gets its policy.
		helpers.admit_logger_privacy(Logger)
	end

	return CrashReporter, modal, notifications
end

helpers.describe("crash_reporter — the outcome is announced without a blocking modal", function()
	helpers.it("notifies with the saved report path instead of opening an alert", function()
		local config_dir = SCRATCH .. "saved/"
		pcall(function() mkdir_p(config_dir .. "crash_reports/") end)

		local CrashReporter, modal, notifications = load_with_tripwires(config_dir)

		local ok, err = pcall(CrashReporter.prompt_user, { timestamp = "2026-07-20T10:00:00Z" })

		helpers.assert_true(ok, "prompt_user must not throw")
		helpers.assert_nil(err, "and must report no error — a crash reporter that itself "
			.. "fails has nowhere left to report it")
		helpers.assert_true(not modal.opened,
			"prompt_user must NOT open a blocking modal — it stalls the main thread and its runloop "
			.. "until a human clicks, freezing the whole driver right after something already failed")
		helpers.assert_true(#notifications >= 1,
			"the user must still be told the outcome — via a non-blocking notification")

		local names_path = false
		for _, n in ipairs(notifications) do
			if type(n.body) == "string" and n.body:find("crash_reports", 1, true) then
				names_path = true
				break
			end
		end
		helpers.assert_true(names_path,
			"the notification must name the saved report path — it is the only actionable detail")

		package.loaded["settings.engine.paths"] = nil
		package.loaded["core.fs.adapters.file_system"] = nil
	end)

	helpers.it("still notifies without a modal when the report cannot be saved", function()
		-- An unwritable directory: hs.fs.mkdir is a no-op stub, so io.open fails and
		-- M.save() returns nil, driving prompt_user's failure branch.
		local CrashReporter, modal, notifications =
			load_with_tripwires(SCRATCH .. "absent/")

		local ok, err = pcall(CrashReporter.prompt_user, {})

		helpers.assert_true(ok, "prompt_user must not throw on a failed save")
		helpers.assert_nil(err, "and must report no error")
		helpers.assert_true(not modal.opened,
			"the failure path must not open a blocking modal either — that was the second blockAlert call site")
		helpers.assert_true(#notifications >= 1,
			"a failed save must still be surfaced to the user")

		package.loaded["settings.engine.paths"] = nil
		package.loaded["core.fs.adapters.file_system"] = nil
	end)
end)

os.execute('rm -rf "' .. SCRATCH .. '"')
os.remove(SCRATCH_NAME)
