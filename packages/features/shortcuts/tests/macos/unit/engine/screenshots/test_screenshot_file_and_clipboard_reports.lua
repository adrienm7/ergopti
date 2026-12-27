--- tests/unit/shortcuts/engine/screenshots/test_screenshot_file_and_clipboard_reports.lua

--- ==============================================================================
--- MODULE: Saved and copied screenshot reports
--- DESCRIPTION:
--- The files a saved screenshot names, the notice and log line of each result,
--- and every request the owner refuses before or after starting a process.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screenshot_save_world")

local FAILED = "shortcuts.screenshot_failed"
local CLIPBOARD_FAILED = "shortcuts.screenshot_clipboard_failed"

--- Asserts exactly one notice with this text and kind.
local function assert_one_notice(f, message, kind, label)
	helpers.assert_eq(#f.notices, 1, label or message)
	helpers.assert_eq(f.notices[1].message, message, label)
	helpers.assert_eq(f.notices[1].kind, kind, label)
end

--- Starts a save and completes its directory phase.
local function start_save(subject, f, flags)
	helpers.assert_eq(subject.save(flags, "region"), true)
	f.tasks[#f.tasks].finish(0, "", "")
	return f.tasks[#f.tasks]
end

helpers.describe("saved screenshot reports", function()
	helpers.it("creates the folder, names a unique file and announces it", function()
		World.run({}, function(subject, f)
			local stamp = os.date("%Y%m%d")
			local capture = start_save(subject, f, { "-i" })
			helpers.assert_eq(f.tasks[1].executable, "/bin/mkdir")
			helpers.assert_eq(table.concat(f.tasks[1].args, " "), "-p /Users/test/Pictures/screenshots")
			helpers.assert_eq(capture.executable, "/usr/sbin/screencapture")
			helpers.assert_eq(capture.args[1], "-i")
			local target = capture.args[2]
			helpers.assert_true(target:match("^/Users/test/Pictures/screenshots/region_" .. stamp
				.. "%d%d%d%d%d%d_4242_1000_1%.png$") ~= nil, target)
			f.write(capture)
			capture.finish(0, "", "")
			assert_one_notice(f, "Saved " .. target, "success")
			helpers.assert_eq(subject.has_pending_screenshot_action(), false)
			local second = start_save(subject, f, { "-i" })
			helpers.assert_true(second.args[2]:match("_4242_1000_2%.png$") ~= nil, second.args[2])
		end)
	end)

	helpers.it("names one file per display only for a whole-screen capture", function()
		World.run({ displays = 3 }, function(subject, f)
			local capture = start_save(subject, f, {})
			helpers.assert_eq(#capture.args, 3)
			local first = capture.args[1]
			helpers.assert_eq(capture.args[2], (first:gsub("%.png$", "_2.png")))
			helpers.assert_eq(capture.args[3], (first:gsub("%.png$", "_3.png")))
		end)
		World.run({ displays = 3 }, function(subject, f)
			helpers.assert_eq(#start_save(subject, f, { "-i" }).args, 2)
		end)
	end)

	helpers.it("fails when any display's file is missing", function()
		for missing = 1, 2 do
			World.run({ displays = 2 }, function(subject, f)
				local capture = start_save(subject, f, {})
				f.files[capture.args[3 - missing]] = World.png(1, 1)
				capture.finish(0, "", "")
				assert_one_notice(f, FAILED, "error", "display " .. missing)
				helpers.assert_contains(f.log("error"), "Screenshot capture failed: ")
				helpers.assert_contains(f.log("error"), "produced no image")
			end)
		end
	end)

	helpers.it("stays silent on a cancel and names the canceled action in the log", function()
		World.run({}, function(subject, f)
			start_save(subject, f, { "-i" }).finish(1, "", "")
			helpers.assert_eq(#f.notices, 0)
			helpers.assert_contains(f.log("info"), "Screenshot saved screenshot cancel")
		end)
	end)

	helpers.it("reports a folder that could not be created and never captures", function()
		World.run({}, function(subject, f)
			subject.save({ "-i" }, "region")
			f.tasks[1].finish(73, "", "")
			helpers.assert_eq(#f.tasks, 1)
			assert_one_notice(f, FAILED, "error")
			helpers.assert_contains(f.log("error"), "Screenshot directory creation failed: exit code 73.")
			helpers.assert_eq(subject.has_pending_screenshot_action(), false)
		end)
	end)
end)

helpers.describe("saved screenshot reports, part 2", function()
	helpers.it("reports a capture process that does not start", function()
		World.run({}, function(subject, f)
			subject.save({ "-i" }, "region")
			f.scripts = { { start = function(record) record.settle() return false end } }
			f.tasks[1].finish(0, "", "")
			assert_one_notice(f, FAILED, "error")
			helpers.assert_contains(f.log("error"), "Screenshot capture start failed: false.")
		end)
	end)

	helpers.it("reports a completion callback that raises", function()
		World.run({ change_count = function() error("pasteboard gone") end }, function(subject, f)
			subject.save({ "-i" }, "region")
			f.tasks[1].finish(0, "", "")
			assert_one_notice(f, FAILED, "error")
			helpers.assert_contains(f.log("error"), "Screenshot directory callback failed: ")
			helpers.assert_contains(f.log("error"), "pasteboard gone")
			helpers.assert_eq(subject.has_pending_screenshot_action(), false)
		end)
	end)

	helpers.it("refuses a malformed request with a reason", function()
		local cases = {
			{ flags = "-i", prefix = "region", reason = "flags table and non-empty prefix" },
			{ flags = {}, prefix = "", reason = "flags table and non-empty prefix" },
			{ flags = {}, prefix = 4, reason = "flags table and non-empty prefix" },
			{ flags = { "-c" }, prefix = "region", reason = "cannot target the clipboard" },
		}
		for _, case in ipairs(cases) do
			World.run({}, function(subject, f)
				helpers.assert_eq(subject.save(case.flags, case.prefix), false, case.reason)
				helpers.assert_eq(#f.tasks, 0, case.reason)
				assert_one_notice(f, FAILED, "error", case.reason)
				helpers.assert_contains(f.log("error"), "Screenshot request validation failed: ")
				helpers.assert_contains(f.log("error"), case.reason)
			end)
		end
	end)

	helpers.it("names the refused entry point and the failing module in the log", function()
		World.run({ permission = function() return false end }, function(subject, f)
			helpers.assert_eq(subject.save({ "-i" }, "region"), false)
			helpers.assert_eq(subject.capture({ "-i" }), false)
			helpers.assert_contains(f.log("warn"), "Saved screenshot refused: ")
			helpers.assert_contains(f.log("warn"), "Clipboard screenshot refused: ")
		end)
		World.run({}, function(subject, f)
			subject.save("-i", "region")
			helpers.assert_eq(f.logs[1].tag, "shortcuts.actions.screenshot_save")
		end)
	end)

	helpers.it("reports a target whose folder cannot be named", function()
		World.run({ dirname = function() return nil end }, function(subject, f)
			helpers.assert_eq(subject.save({ "-i" }, "region"), false)
			helpers.assert_eq(#f.tasks, 0)
			assert_one_notice(f, FAILED, "error")
			helpers.assert_contains(f.log("error"),
				"Screenshot target allocation failed: target directory is invalid.")
		end)
	end)
end)

helpers.describe("saved screenshot reports, part 3", function()
	helpers.it("refuses to name a file it cannot make unique, with the reason", function()
		local cases = {
			{ home = function() error("expand broke") end, reason = "expand broke" },
			{ home = function() return "relative/home" end, reason = "relative/home" },
			{ home = function() return 12 end, reason = "12" },
			{ home = function() return nil end, reason = "home directory is unavailable" },
			{ ticks = function() error("clock broke") end, reason = "clock broke" },
			{ ticks = function() return "soon" end, reason = "soon" },
			{ ticks = function() return nil end, reason = "hs.timer.absoluteTime is unavailable" },
			{ pid = "none", reason = "none" },
			{ pid = false, reason = "Hammerspoon process id is unavailable" },
			{ date = function() error("date broke") end, reason = "date broke" },
			{ date = function() return 7 end, reason = "7" },
			{ date = function() return nil end, reason = "wall-clock timestamp is unavailable" },
		}
		for _, case in ipairs(cases) do
			World.run({ home = case.home, ticks = case.ticks }, function(subject, f)
				if case.pid ~= nil then _G.hs.processInfo.processID = case.pid or nil end
				local real_date = os.date
				if case.date then os.date = case.date end
				local ok, accepted = pcall(subject.save, { "-i" }, "region")
				os.date = real_date
				helpers.assert_true(ok, tostring(accepted))
				helpers.assert_eq(accepted, false, case.reason)
				helpers.assert_eq(#f.tasks, 0, case.reason)
				assert_one_notice(f, FAILED, "error", case.reason)
				helpers.assert_contains(f.log("error"), "Screenshot target allocation failed: ")
				helpers.assert_contains(f.log("error"), case.reason)
			end)
		end
	end)

	helpers.it("logs a notifier that raises without losing the result", function()
		World.run({ notify_raises = true }, function(subject, f)
			local capture = start_save(subject, f, { "-i" })
			f.write(capture)
			capture.finish(0, "", "")
			helpers.assert_contains(f.log("error"), "Screenshot success notification failed: ")
			helpers.assert_contains(f.log("error"), "notifier down")
			helpers.assert_eq(subject.save("-i", "region"), false)
			helpers.assert_contains(f.log("error"), "Screenshot failure notification failed: ")
		end)
		World.run({}, function(subject, f)
			subject.save("-i", "region")
			helpers.assert_true(not f.log("error"):find("notification failed", 1, true))
		end)
	end)
end)

helpers.describe("copied screenshot reports", function()
	helpers.it("captures to a private PNG, announces the copy and removes the file", function()
		World.run({}, function(subject, f)
			helpers.assert_eq(subject.capture({ "-i" }), true)
			local capture = f.tasks[1]
			helpers.assert_eq(table.concat(capture.args, " "), "-i -t png " .. f.temps[1])
			f.write(capture)
			capture.finish(0, "", "")
			assert_one_notice(f, "shortcuts.screenshot_copied", "success")
			helpers.assert_eq(f.removals[1], f.temps[1])
		end)
	end)

	helpers.it("names the copy in the cancel and failure lines", function()
		World.run({}, function(subject, f)
			subject.capture({ "-i" })
			f.tasks[1].finish(1, "", "")
			helpers.assert_contains(f.log("info"), "Screenshot clipboard screenshot cancel")
		end)
		World.run({ copy = function() error("pasteboard broke") end }, function(subject, f)
			subject.capture({ "-i" })
			f.write(f.tasks[1])
			f.tasks[1].finish(0, "", "")
			helpers.assert_contains(f.log("error"), "Screenshot capture callback failed: ")
		end)
		World.run({}, function(subject, f)
			local capture = start_save(subject, f, { "-i" })
			f.opts.classify = function() error("stat broke") end
			capture.finish(0, "", "")
			helpers.assert_contains(f.log("error"), "stat broke")
		end)
	end)

	helpers.it("reports an unverified clipboard write", function()
		World.run({ copy = function() return false, "no image back" end }, function(subject, f)
			subject.capture({ "-i" })
			f.write(f.tasks[1])
			f.tasks[1].finish(0, "", "")
			assert_one_notice(f, CLIPBOARD_FAILED, "error")
			helpers.assert_contains(f.log("error"), "no image back")
		end)
	end)

	helpers.it("refuses flags that are no list or target the clipboard", function()
		for _, flags in ipairs({ "-i", { "-c" } }) do
			World.run({}, function(subject, f)
				helpers.assert_eq(subject.capture(flags), false)
				helpers.assert_eq(#f.tasks, 0)
				assert_one_notice(f, CLIPBOARD_FAILED, "error")
				helpers.assert_contains(f.log("error"), "Screenshot request validation failed: "
					.. "clipboard capture flags must be a table without -c.")
			end)
		end
	end)
end)

helpers.describe("copied screenshot reports, part 2", function()
	helpers.it("reports why no temporary file could be allocated", function()
		local cases = {
			{ create = function() return nil, "disk full" end, reason = "disk full" },
			{ create = function() return "", "empty name" end, reason = "empty name" },
			{ create = function() return 3, "not a path" end, reason = "not a path" },
			{ create = function() error("mkstemp broke") end, reason = "mkstemp broke" },
		}
		for _, case in ipairs(cases) do
			World.run({ create = case.create }, function(subject, f)
				helpers.assert_eq(subject.capture({ "-i" }), false, case.reason)
				helpers.assert_eq(#f.tasks, 0, case.reason)
				helpers.assert_eq(#f.removals, 0, "nothing was allocated to remove")
				assert_one_notice(f, CLIPBOARD_FAILED, "error", case.reason)
				helpers.assert_contains(f.log("error"), "Screenshot temporary file allocation failed: ")
				helpers.assert_contains(f.log("error"), case.reason)
				helpers.assert_eq(subject.has_pending_screenshot_action(), false, case.reason)
			end)
		end
	end)
end)
