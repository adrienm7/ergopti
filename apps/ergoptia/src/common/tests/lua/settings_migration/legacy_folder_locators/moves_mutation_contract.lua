--- common/tests/lua/settings_migration/legacy_folder_locators/moves_mutation_contract.lua

--- ==============================================================================
--- MODULE: Legacy Folder Locators Moves Contract
--- DESCRIPTION:
--- After the folders moved, the locators follow or the folder comes back.
--- Compares what moves back and every line of the boot report.
--- ==============================================================================

local helpers

local Migration = require("settings.engine.migration.legacy_folder_migration_core")
local fixture = require("tests.lua.settings_migration.legacy_folder_locators.fixture")
local KEY, FILE, BACKUP, FILE_STAGE = fixture.KEY, fixture.FILE, fixture.BACKUP, fixture.FILE_STAGE
local BACKUP_STAGE, OLD_TEXT, NEW_TEXT, files_fixture = fixture.BACKUP_STAGE, fixture.OLD_TEXT, fixture.NEW_TEXT, fixture.files_fixture
local error_of = fixture.error_of





-- ======================================
-- ======================================
-- ======= 4/ Following the moves =======
-- ======================================
-- ======================================

local report = {
	moved = { { from = "/h/a", to = "/n/a/" }, { from = "/h/b/", to = "/n/b" } },
	backed_up = { { from = "/h/c", to = "/bak/c", taken = "/n/c" } },
	kept = { { from = "/h/d", to = "/n/d", reason = "rename_failed" } },
}

--- Publishes for a folder moved, one backed up, one kept and one the caller
--- does not want back; every rename is recorded.
local function publish(files, refused, restored)
	local f = files_fixture(files, refused)
	local renamed = {}
	local publish_rename = f.ports.rename
	f.ports.rename = function(from, to)
		if from:sub(1, 3) == "/r/" then return publish_rename(from, to) end
		renamed[#renamed + 1] = from .. " " .. to
		if refused["back " .. from] then return nil, "in use" end
		return true
	end
	local row = {
		moved = { { from = "/h/old", to = "/h/new" }, { from = "/h/stay", to = "/h/gone" } },
		backed_up = { { from = "/h/two", to = "/bak/two", taken = "/x" } },
		kept = { { from = "/h/three", to = "/y", reason = "rename_failed" } }, restored = restored,
	}
	Migration.publish_paths_file(FILE, {
		{ key = KEY, old = { "/h/old" }, new = "/h/new", source = "/h/old", restorable = true },
		{ key = "B", old = { "/h/two" }, new = "/x", source = "/h/two", restorable = true },
		{ key = "C", old = { "/h/three" }, new = "/y", source = "/h/three", restorable = true },
		{ key = "D", old = { "/h/stay" }, new = "/h/gone", source = "/h/stay" },
		{ key = "E", old = { "/h/none" }, new = "/z", restorable = true },
	}, ".bak", row, f.ports)
	return row, renamed, f.files
end

--- Registers the cases of "following the moves".
local function cases_following_the_moves()
	helpers.it("finds where a path went and the row that took it there", function()
		helpers.assert_eq({ Migration.relocated(report, "/h/a") }, { "/n/a", report.moved[1] })
		helpers.assert_eq({ Migration.relocated(report, "/h/a/x/y/") }, { "/n/a/x/y", report.moved[1] })
		helpers.assert_eq({ Migration.relocated(report, "/h/b") }, { "/n/b", report.moved[2] })
		helpers.assert_eq({ Migration.relocated(report, "/h/c/") }, { "/bak/c", report.backed_up[1] })
		helpers.assert_eq({ Migration.relocated(report, "/h/c/x") }, { "/bak/c/x", report.backed_up[1] })
		for _, path in ipairs({ "/h/d", "/h/d/x", "/h/ab", "/elsewhere" }) do
			helpers.assert_eq({ Migration.relocated(report, path) }, {}, path)
		end
	end)

	helpers.it("rewrites only the keys whose folder left, towards where it went", function()
		local renamed = { from = "Old", to = "New" }
		local function rule(key, source) return { key = key, old = { key }, new = "/" .. key, source = source, renamed = renamed } end
		local free, absent = rule("free", nil), rule("absent", "/h/none")
		helpers.assert_eq(Migration.settle_rewrites({ free, rule("moved", "/h/a/"), rule("backed", "/h/c"),
			rule("kept", "/h/d"), absent }, report), {
			free,
			{ key = "moved", old = { "moved" }, new = "/moved", under = "/n/a/", renamed = renamed },
			{ key = "backed", old = { "backed" }, new = "/backed", under = "/bak/c", renamed = renamed },
			absent,
		})
	end)

	helpers.it("names an emptied folder that would not go no more, and one that still holds something", function()
		local gone = { key = "gone", old = { "/h/words" }, new = "/n/words", source = "/h/words" }
		local function kept(...)
			return Migration.settle_rewrites({ gone }, { moved = {}, backed_up = {}, kept = { ... } })
		end
		local emptied = { from = "/h/words", to = "/h/words", reason = "remove_failed" }
		helpers.assert_eq(kept(emptied), { gone }, "its words are in the new folder")
		helpers.assert_eq(kept(emptied, { from = "/h/words/x", to = "/n/words/x", reason = "rename_failed" }), {})
	end)

	helpers.it("moves the restorable folders back after every refusal", function()
		local back = { { from = "/h/new", to = "/h/old" }, { from = "/bak/two", to = "/h/two" } }
		local cases = {
			read_failed = { { [FILE] = OLD_TEXT }, "read " .. FILE },
			backup_taken = { { [FILE] = OLD_TEXT, [BACKUP] = "mine" }, "none" },
			backup_refused = { { [FILE] = OLD_TEXT }, "write " .. BACKUP_STAGE },
			write_refused = { { [FILE] = OLD_TEXT }, "write " .. FILE_STAGE },
		}
		for outcome, case in pairs(cases) do
			local report_row, renamed, files = publish(case[1], { [case[2]] = true })
			helpers.assert_eq(report_row.paths_file, outcome)
			helpers.assert_eq(renamed, { "/h/new /h/old", "/bak/two /h/two" }, outcome)
			helpers.assert_eq(report_row.restored, back, outcome)
			helpers.assert_eq(report_row.kept, { { from = "/h/three", to = "/y", reason = "rename_failed" } }, outcome)
			helpers.assert_eq(files[FILE], OLD_TEXT, outcome .. ": the file names the folder that came back")
		end
	end)

	helpers.it("leaves every folder at its new place when nothing was refused", function()
		for outcome, text in pairs({ rewritten = OLD_TEXT, unchanged = NEW_TEXT, absent = false }) do
			local earlier = { { from = "/e", to = "/f" } }
			local report_row, renamed, files = publish({ [FILE] = text or nil }, {}, earlier)
			helpers.assert_eq(report_row.paths_file, outcome)
			helpers.assert_eq(renamed, {}, outcome)
			helpers.assert_eq(report_row.restored, { { from = "/e", to = "/f" } }, "earlier rows stay")
			helpers.assert_eq(files[FILE], text and NEW_TEXT or nil, outcome)
		end
		helpers.assert_eq((publish({}, {})).restored, {})
	end)

	helpers.it("names a folder that could not come back as a failure", function()
		local row = publish({ [FILE] = OLD_TEXT }, { ["read " .. FILE] = true, ["back /h/new"] = true })
		helpers.assert_eq(row.restored, { { from = "/bak/two", to = "/h/two" } }, "the other one still comes back")
		local stuck = { from = "/h/new", to = "/h/old", reason = "restore_failed", detail = "in use" }
		helpers.assert_eq(row.kept, { { from = "/h/three", to = "/y", reason = "rename_failed" }, stuck })
		helpers.assert_eq(Migration.failures(row)[2], stuck)
	end)
end





-- ==================================
-- ==================================
-- ======= 5/ The boot report =======
-- ==================================
-- ==================================

--- Logs a report and returns its lines, level and module first.
local function logged(report)
	local lines = {}
	local function level(name)
		return function(module, format, ...) lines[#lines + 1] = name .. " " .. module .. " " .. format:format(...) end
	end
	Migration.log_report({ info = level("INFO"), warn = level("WARN") }, "mod", report)
	return lines
end

local function with(fields)
	local report = { moved = {}, backed_up = {}, kept = {}, removed = {} }
	for key, value in pairs(fields) do report[key] = value end
	return report
end

--- Registers the cases of "the boot report".
local function cases_the_boot_report()
	helpers.it("writes one line per outcome, in order", function()
		helpers.assert_eq(logged(with({
			moved = { { from = "/a", to = "/b" } },
			backed_up = { { from = "/c", to = "/bak/c", taken = "/d" } },
			kept = { { from = "/e", to = "/f", reason = "rename_failed", detail = "busy" } },
			removed = { "/g" },
			aliased = { { from = "/h", to = "/i" } },
			paths_file = "rewritten",
			restored = { { from = "/j", to = "/k" } },
		})), {
			"INFO mod Moved legacy folder entry /a to /b.",
			"WARN mod Moved legacy folder entry /c to the backup /bak/c: /d is already taken.",
			"WARN mod Kept legacy folder entry /e: it could not be moved at /f (busy).",
			"INFO mod Removed the emptied legacy folder /g.",
			"INFO mod Left legacy folder entry /h: it is /i under another name.",
			"INFO mod paths.toml now names the new default folders; its previous text is kept beside it.",
			"WARN mod Moved /j back to /k, the folder its locator still names.",
		})
		helpers.assert_eq(logged(with({})), {}, "nothing moved, nothing said")
	end)

	helpers.it("says why an entry was kept", function()
		local reasons = {
			backup_exists = "a backup already exists",
			list_failed = "its folder could not be listed",
			remove_failed = "its emptied folder could not be removed",
			restore_failed = "it could not be moved back to the folder its locator names",
			refused = "the setting naming it could not be stored",
			parent_unavailable = "it could not be moved",
		}
		for reason, meaning in pairs(reasons) do
			helpers.assert_eq(logged(with({ kept = { { from = "/e", to = "/f", reason = reason } } })),
				{ "WARN mod Kept legacy folder entry /e: " .. meaning .. " at /f (" .. reason .. ")." })
		end
	end)

	helpers.it("says why paths.toml still names an old folder, and nothing when it does not", function()
		local refusals = {
			read_failed = "it could not be read",
			backup_taken = "its backup name already holds other text",
			backup_refused = "its backup could not be written",
			write_refused = "its new text could not be written (the backup beside it holds the previous text)",
		}
		for outcome, why in pairs(refusals) do
			helpers.assert_eq(logged(with({ paths_file = outcome })),
				{ "WARN mod paths.toml still names an old default folder: " .. why .. "." })
		end
		helpers.assert_eq(logged(with({ paths_file = "unchanged" })), {})
		helpers.assert_eq(logged(with({ paths_file = "absent" })), {})
	end)

	helpers.it("stops the boot for data left behind, not for a clash or an empty folder", function()
		local rows = {}
		for index, reason in ipairs({ "rename_failed", "backup_exists", "parent_unavailable", "remove_failed",
			"list_failed", "restore_failed", "refused" }) do
			rows[index] = { from = "/" .. index, to = "/n", reason = reason }
		end
		helpers.assert_eq(Migration.failures({ kept = rows }), { rows[1], rows[3], rows[5], rows[6], rows[7] })
	end)

	helpers.it("needs a report to name its failures", function()
		local needed = "legacy folder migration needs a report"
		helpers.assert_eq(error_of(Migration.failures, nil), needed)
		helpers.assert_eq(error_of(Migration.failures, {}), needed)
	end)
end




--- Registers the contract on a driver's test helpers.
--- @param test_helpers table The driver's helpers module.
return function(test_helpers)
	helpers = test_helpers
	helpers.describe("legacy folder locators: following the moves", function()
		cases_following_the_moves()
	end)
	helpers.describe("legacy folder locators: the boot report", function()
		cases_the_boot_report()
	end)
end
