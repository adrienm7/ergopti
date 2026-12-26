--- tests/unit/metrics/engine/journal/test_journal_set_aside.lua

--- ==============================================================================
--- MODULE: Journal Rows Set Aside Tests
--- DESCRIPTION:
--- The file that keeps the journal rows a closed vault cannot open: what it
--- holds after each call, and what it answers when the disk refuses.
---
--- FEATURES & RATIONALE:
--- 1. The file system is an in-memory double, so every refusal is exact.
--- 2. The log is recorded, because it is where a waiting journal is reported.
--- ==============================================================================

local helpers = require("tests.helpers")

local JOURNAL = "/virtual/today.log"
local ASIDE = JOURNAL .. ".sealed"

--- A logger that keeps every report with its level and its module tag.
local function recording_logger(reports)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			reports[#reports + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	return logger
end

--- Runs body with a fresh store over an in-memory file.
local function with_store(body)
	helpers.with_stub_scope({ "metrics.engine.journal.set_aside", "core.fs.adapters.file_system",
		"core.logger.engine.logger" }, function()
		local disk = { writes = 0, reports = {} }
		package.loaded["core.logger.engine.logger"] = recording_logger(disk.reports)
		package.loaded["core.fs.adapters.file_system"] = {
			read_with_status = function(path)
				helpers.assert_eq(path, ASIDE)
				if disk.unreadable then return nil, "error" end
				if disk.text == nil then return nil, "absent" end
				return disk.text, "ok"
			end,
			write = function(path, text)
				helpers.assert_eq(path, ASIDE)
				if disk.refuse then return false, "disk full" end
				disk.writes, disk.text = disk.writes + 1, text
				return true
			end,
		}
		package.loaded["metrics.engine.journal.set_aside"] = nil
		body(require("metrics.engine.journal.set_aside").new(JOURNAL), disk)
	end)
end

--- Opens every line that does not start with "shut".
local function opener(line)
	if line:sub(1, 4) == "shut" then return nil end
	return { line = line }
end

--- An append sink recording the lines it took.
local function sink(answer)
	local taken = { calls = 0, lines = {} }
	return taken, function(entries)
		taken.calls = taken.calls + 1
		for _, entry in ipairs(entries) do taken.lines[#taken.lines + 1] = entry.line end
		if answer == nil then return true end
		return answer
	end
end





-- =============================
-- =============================
-- ======= 1/ Keeping ==========
-- =============================
-- =============================

helpers.describe("rows set aside: keeping", function()
	helpers.it("writes each new line once, after the ones already there, one per line", function()
		with_store(function(store, disk)
			helpers.assert_eq(store.keep({ "a", "a", "b" }), true)
			helpers.assert_eq(disk.text, "a\nb\n")
			helpers.assert_eq(store.keep({ "b", "c" }), true)
			helpers.assert_eq(disk.text, "a\nb\nc\n")
			helpers.assert_eq(disk.writes, 2)
		end)
	end)

	helpers.it("does not rewrite the file when every line is already kept", function()
		with_store(function(store, disk)
			disk.text = "a\n"
			disk.refuse = true
			helpers.assert_eq(store.keep({ "a" }), true)
			helpers.assert_eq(disk.writes, 0)
		end)
	end)

	helpers.it("answers false and leaves an unreadable file alone", function()
		with_store(function(store, disk)
			disk.text, disk.unreadable = "old\n", true
			helpers.assert_eq(store.keep({ "a" }), false)
			helpers.assert_eq(disk.text, "old\n")
			helpers.assert_eq(disk.writes, 0)
		end)
	end)

	helpers.it("answers false when the write is refused", function()
		with_store(function(store, disk)
			disk.refuse = true
			helpers.assert_eq(store.keep({ "a" }), false)
			helpers.assert_nil(disk.text)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Giving Back =========
-- ================================
-- ================================

helpers.describe("rows set aside: giving back", function()
	helpers.it("hands over the lines that open, in order, and keeps the others", function()
		with_store(function(store, disk)
			disk.text = "a\nshut1\nb\nshut2\n"
			local taken, append = sink()
			store.take_back(opener, append)
			helpers.assert_eq(taken.lines, { "a", "b" })
			helpers.assert_eq(disk.text, "shut1\nshut2\n")
		end)
	end)

	helpers.it("empties the file once every line went back", function()
		with_store(function(store, disk)
			disk.text = "a\n"
			local _, append = sink()
			store.take_back(opener, append)
			helpers.assert_eq(disk.text, "")
		end)
	end)

	helpers.it("keeps the file whole and tries again when the journal refuses", function()
		with_store(function(store, disk)
			disk.text = "a\n"
			local _, refuse = sink("yes")
			store.take_back(opener, refuse)
			helpers.assert_eq(disk.text, "a\n", "only a literal true acknowledges the rows")
			local taken, append = sink()
			store.take_back(opener, append)
			helpers.assert_eq(taken.lines, { "a" })
		end)
	end)

	helpers.it("tries nothing again after a pass until other rows are set aside", function()
		with_store(function(store, disk)
			disk.text = "shut1\n"
			local taken, append = sink()
			store.take_back(opener, append)
			helpers.assert_eq(taken.calls, 0, "nothing opened, so the journal is not asked")
			helpers.assert_eq(disk.writes, 0)
			disk.text = "shut1\nlate\n"
			store.take_back(opener, append)
			helpers.assert_eq(taken.calls, 0, "the pass is settled")
			helpers.assert_eq(store.keep({ "a" }), true)
			store.take_back(opener, append)
			helpers.assert_eq(taken.lines, { "late", "a" })
		end)
	end)

	helpers.it("does not settle on a file it cannot read", function()
		with_store(function(store, disk)
			disk.text, disk.unreadable = "a\n", true
			local taken, append = sink()
			store.take_back(opener, append)
			helpers.assert_eq(taken.calls, 0)
			disk.unreadable = false
			store.take_back(opener, append)
			helpers.assert_eq(taken.lines, { "a" })
		end)
	end)

	helpers.it("gives the rows once when the file cannot be updated afterwards", function()
		with_store(function(store, disk)
			disk.text, disk.refuse = "a\n", true
			local taken, append = sink()
			store.take_back(opener, append)
			store.take_back(opener, append)
			helpers.assert_eq(taken.calls, 1)
			helpers.assert_eq(disk.text, "a\n", "a refused write loses nothing")
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Log Reports ========
-- ===============================
-- ===============================

--- Asserts the only report made since the last call, then forgets it.
local function assert_report(disk, level, fragment)
	helpers.assert_eq(#disk.reports, 1, "exactly one report")
	local report = table.remove(disk.reports)
	helpers.assert_eq(report.level, level)
	helpers.assert_eq(report.tag, "keystats.set_aside")
	helpers.assert_true(report.text:find(fragment, 1, true) ~= nil, report.text)
	return report.text
end

helpers.describe("rows set aside: what the log says", function()
	helpers.it("warns with the number of rows newly set aside", function()
		with_store(function(store, disk)
			disk.text = "a\n"
			store.keep({ "a", "b", "c" })
			local text = assert_report(disk, "warn", "sealed row(s) set aside")
			helpers.assert_eq(text:match("^%S+"), "2")
		end)
	end)

	helpers.it("reports an unreadable file as an error", function()
		with_store(function(store, disk)
			disk.text, disk.unreadable = "a\n", true
			store.keep({ "b" })
			assert_report(disk, "error", "cannot be read")
		end)
	end)

	helpers.it("reports a refused keep with the row count and the disk's reason", function()
		with_store(function(store, disk)
			disk.refuse = true
			store.keep({ "a", "b" })
			assert_report(disk, "error", "2 sealed row(s) could not be set aside (disk full)")
		end)
	end)

	helpers.it("reports how many rows went back and how many are kept", function()
		with_store(function(store, disk)
			disk.text = "a\nb\nshut1\n"
			local _, append = sink()
			store.take_back(opener, append)
			assert_report(disk, "info", "2 row(s) set aside went back to the journal, 1 kept")
			helpers.assert_eq(disk.text, "shut1\n", "a single row that stays shut is not lost")
		end)
	end)

	helpers.it("reports the disk's reason when the given-back rows cannot be removed", function()
		with_store(function(store, disk)
			disk.text, disk.refuse = "a\n", true
			local _, append = sink()
			store.take_back(opener, append)
			helpers.assert_eq(disk.reports[1].level, "error")
			helpers.assert_true(disk.reports[1].text:find("(disk full)", 1, true) ~= nil, disk.reports[1].text)
			helpers.assert_eq(#disk.reports, 2)
		end)
	end)

	helpers.it("removes the rows once when the journal both runs the step and confirms", function()
		with_store(function(store, disk)
			disk.text = "a\n"
			store.take_back(opener, function(_, held)
				held()
				return true
			end)
			helpers.assert_eq(disk.writes, 1)
			assert_report(disk, "info", "1 row(s) set aside went back to the journal, 0 kept")
		end)
	end)
end)
