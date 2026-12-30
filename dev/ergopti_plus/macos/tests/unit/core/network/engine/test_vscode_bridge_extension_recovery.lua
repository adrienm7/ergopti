--- tests/unit/core/network/engine/test_vscode_bridge_extension_recovery.lua

--- ==============================================================================
--- MODULE: VS Code Extension Install Recovery
--- DESCRIPTION:
--- Replays an interrupted install from the journal it left on disk: each recorded
--- initial state, each refused step of the replay, and the journals that must not
--- be trusted.
---
--- WHY:
--- The journal is the only memory of what the user's extension folder held. A
--- journal deleted before the backups were used, or a replay that stops at the
--- first refused file, leaves a mixed pair nobody can restore.
--- ==============================================================================

local helpers = require("tests.helpers")
local Disk = require("tests.support.core.network.vscode_extension_disk_fixture")

local MKDIR = Disk.MKDIR
local OLD_PACKAGE = Disk.OLD_PACKAGE
local OLD_EXTENSION = Disk.OLD_EXTENSION
local PUBLICATION = Disk.PUBLICATION
local UPDATE = Disk.UPDATE
local case = Disk.case
local journal = Disk.journal
local load_rig = Disk.load_rig
local joined = Disk.joined
local reads = Disk.reads
local writes = Disk.writes
local removes = Disk.removes
local restores = Disk.restores
local installed_files = Disk.installed_files
local through = Disk.through
local assert_logged = Disk.assert_logged





-- =====================================
-- =====================================
-- ======= 1/ Journal Replay ===========
-- =====================================
-- =====================================

--- Returns the disk an install interrupted between its two renames leaves.
--- @param package_existed boolean Whether package.json existed before.
--- @param script_existed boolean Whether extension.js existed before.
--- @return table files Content by short name.
local function interrupted_files(package_existed, script_existed)
	return {
		journal = journal(package_existed, script_existed),
		script = "half-published script",
		package = package_existed and OLD_PACKAGE or nil,
		["package.stage"] = "new package",
		["package.backup"] = package_existed and OLD_PACKAGE or nil,
		["script.backup"] = script_existed and OLD_EXTENSION or nil,
	}
end

--- Lists the steps of a replay followed by its install.
--- @param package_existed boolean Whether package.json existed before.
--- @param script_existed boolean Whether extension.js existed before.
--- @return table steps Steps.
local function replayed_install(package_existed, script_existed)
	local existed = { package = package_existed, script = script_existed }
	--- Picks the steps of one file by its initial state.
	local function pick(name, present, absent)
		return existed[name] and present or absent
	end
	return joined(MKDIR, reads("journal"),
		pick("script", restores("script"), "remove script"),
		pick("package", restores("package"), "remove package"),
		"remove journal",
		-- A restore sidecar already renamed over its file is no longer owned
		removes("package.stage", "package.backup"), pick("package", {}, "remove package.restore"),
		removes("script.stage", "script.backup"), pick("script", {}, "remove script.restore"),
		"remove journal.stage",
		pick("package", reads("package"), "open rb package"),
		pick("script", reads("script"), "open rb script"),
		writes("package.stage"), writes("script.stage"),
		pick("package", writes("package.backup"), {}), pick("script", writes("script.backup"), {}),
		PUBLICATION,
		pick("package", "remove package.backup", {}), pick("script", "remove script.backup", {}))
end

helpers.describe("vscode_bridge extension journal replay", function()
	case("each journal restores exactly the files that existed, then installs", function()
		local current = installed_files()
		for _, sample in ipairs({ { true, true }, { true, false }, { false, true }, { false, false } }) do
			local package_existed, script_existed = sample[1], sample[2]
			local label = journal(package_existed, script_existed)
			local rig = load_rig(interrupted_files(package_existed, script_existed))
			local result, steps = rig.install()
			helpers.assert_eq(result, true, label)
			helpers.assert_eq(steps, replayed_install(package_existed, script_existed), label)
			helpers.assert_eq(rig.files, current, label)
			helpers.assert_eq(rig.levels, {}, label)
		end
	end)

	case("a journal that is not exact is neither replayed nor deleted", function()
		for _, payload in ipairs({ "", journal(true, true):sub(1, -2), journal(true, true) .. "\n",
			(journal(true, true):gsub("%-v1", "-v2")), journal("yes", true), journal(true, "yes") }) do
			local files = interrupted_files(true, true)
			files.journal = payload
			local rig = load_rig(files)
			local result, steps = rig.install()
			helpers.assert_eq(result, false, payload)
			helpers.assert_eq(steps, joined(MKDIR, reads("journal")), payload)
			helpers.assert_eq(rig.levels, { "error" }, payload)
			local untouched = interrupted_files(true, true)
			untouched.journal = payload
			helpers.assert_eq(rig.files, untouched, payload)
		end
	end)
end)

helpers.describe("vscode_bridge extension refused replay", function()
	case("a refused replay keeps the journal, tries both files and starts over", function()
		local replay = joined(restores("script"), restores("package"), "remove journal")
		local swept = removes("package.stage", "package.backup", "script.stage", "script.backup",
			"journal.stage")
		local refused = { nil, "disk refused", 13, n = 3 }
		for _, sample in ipairs({
			{ step = "open rb script.backup", tail = restores("package") },
			{ step = "open wb script.restore", tail = restores("package") },
			{ step = "write script.restore", tail = joined("close script.restore", restores("package")) },
			{ step = "rename script.restore script", tail = restores("package"), logged = "rollback 2 rename" },
			{ step = "open rb package.backup" },
			{ step = "open wb package.restore" },
			{ step = "rename package.restore package", logged = "rollback 1 rename" },
			{ step = "remove journal", logged = "rollback journal commit could" },
		}) do
			local rig = load_rig(interrupted_files(true, true))
			rig.refuse(sample.step, refused)
			local result, steps = rig.install()
			helpers.assert_eq(result, false, sample.step)
			helpers.assert_eq(steps, joined(MKDIR, reads("journal"), through(replay, sample.step),
				sample.tail or {}), sample.step)
			helpers.assert_eq(rig.files.journal, journal(true, true), sample.step)
			helpers.assert_eq(rig.files["script.backup"], OLD_EXTENSION, sample.step)
			helpers.assert_eq(rig.files["package.backup"], OLD_PACKAGE, sample.step)
			assert_logged(rig, { "disk refused", sample.logged }, sample.step)

			result, steps = rig.install()
			helpers.assert_eq(result, true, sample.step .. " retried")
			helpers.assert_eq(steps, joined(MKDIR, replay, swept, UPDATE), sample.step .. " retried")
			helpers.assert_eq(rig.levels, {}, sample.step .. " retried")
			helpers.assert_eq(rig.files, installed_files(), sample.step .. " retried")
		end
	end)

	case("a new file that cannot be withdrawn keeps the journal", function()
		local rig = load_rig(interrupted_files(false, false))
		rig.refuse("remove script", { nil, "disk refused", 13, n = 3 })
		local result, steps = rig.install()
		helpers.assert_eq(result, false)
		helpers.assert_eq(steps, joined(MKDIR, reads("journal"), removes("script", "package")))
		helpers.assert_eq(rig.levels, { "error", "error" })
		helpers.assert_eq(rig.files.journal, journal(false, false))
		assert_logged(rig, { "rollback 2 could", "disk refused" }, "withdrawal")
	end)
end)

helpers.describe("vscode_bridge extension blocked recovery", function()
	case("a lost backup blocks every install rather than losing the file", function()
		local files = interrupted_files(true, true)
		files["script.backup"] = nil
		local rig = load_rig(files)
		for attempt, first in ipairs({ joined(MKDIR, reads("journal")), { MKDIR } }) do
			local result, steps = rig.install()
			helpers.assert_eq(result, false)
			helpers.assert_eq(steps, joined(first, "open rb script.backup", restores("package")),
				"nothing may be staged from a backup that does not exist")
			helpers.assert_eq(rig.levels, { "error", "error" }, "attempt " .. attempt)
			helpers.assert_eq(rig.files.script, "half-published script")
			helpers.assert_eq(rig.files.journal, journal(true, true))
		end
	end)

	case("a sweep refused after the replay blocks the install, then resumes alone", function()
		for _, stuck in ipairs({ "package.stage", "script.backup", "journal.stage" }) do
			local files = interrupted_files(true, true)
			files["journal.stage"] = "stale journal"
			local expected = { package = OLD_PACKAGE, script = OLD_EXTENSION, [stuck] = files[stuck] }
			local rig = load_rig(files)
			rig.refuse("remove " .. stuck, { nil, "busy", 16, n = 3 })
			local result, steps = rig.install()
			helpers.assert_eq(result, false, stuck)
			helpers.assert_eq(steps, joined(MKDIR, reads("journal"), restores("script"), restores("package"),
				removes("journal", "package.stage", "package.backup", "script.stage", "script.backup",
					"journal.stage")), stuck)
			helpers.assert_eq(rig.levels, { "error", "error" }, stuck)
			helpers.assert_eq(rig.files, expected, stuck)
			assert_logged(rig, { "rollback cleanup could" }, stuck)
			result, steps = rig.install()
			helpers.assert_eq(result, true, stuck)
			helpers.assert_eq(steps, joined(MKDIR, "remove " .. stuck, UPDATE), stuck)
		end
	end)

	case("the journal records which of the two files existed", function()
		for _, sample in ipairs({ { true, true }, { true, false }, { false, true }, { false, false } }) do
			local package_existed, script_existed = sample[1], sample[2]
			local label = journal(package_existed, script_existed)
			local rig = load_rig({ package = package_existed and OLD_PACKAGE or nil,
				script = script_existed and OLD_EXTENSION or nil })
			local refused = { nil, "disk refused", 13, n = 3 }
			rig.refuse("rename script.stage script", refused)
			rig.refuse(script_existed and "open rb script.backup" or "remove script", refused)
			helpers.assert_eq(rig.install(), false, label)
			helpers.assert_eq(rig.files.journal, label)
			helpers.assert_eq(rig.install(), true, label)
			helpers.assert_eq(rig.files, installed_files(), label)
		end
	end)

	case("a settled replay is forgotten even when the install behind it is refused", function()
		local rig = load_rig(interrupted_files(true, true))
		rig.refuse("open rb package", { nil, "disk refused", 13, n = 3 })
		helpers.assert_eq(rig.install(), false)
		helpers.assert_eq(rig.files, { package = OLD_PACKAGE, script = OLD_EXTENSION })
		local result, steps = rig.install()
		helpers.assert_eq(result, true)
		helpers.assert_eq(steps, joined(Disk.START, UPDATE), "the next install reads the disk again")
	end)

	case("a rollback refused in the same session is replayed before the next install", function()
		local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
		rig.refuse("rename package.stage package", { nil, "disk refused", 13, n = 3 })
		rig.refuse("rename script.restore script", { nil, "disk refused", 13, n = 3 })
		helpers.assert_eq(rig.install(), false)
		helpers.assert_eq(rig.levels, { "error", "error", "error", "error" },
			"the publication, the abort, the restore and the pending recovery are four facts")
		local result, steps = rig.install()
		helpers.assert_eq(result, true)
		helpers.assert_eq(steps, joined(MKDIR, restores("script"), restores("package"), "remove journal",
			removes("package.stage", "package.backup", "script.backup"), UPDATE))
	end)
end)

return true
