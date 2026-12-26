--- _shared/tests/lua/settings_migration/legacy_folder_rollback_contract.lua

--- ==============================================================================
--- MODULE: Legacy Folder Rollback Contract
--- DESCRIPTION:
--- A merge removes the former folder it emptied, so a folder that must go back
--- to its former name has no parent left there. Replays the refusals over a tree
--- whose rename needs an existing parent, as every file system does, and checks
--- what moved back, what the report still says moved, and where a setting that
--- names the former folder itself is sent.
--- ==============================================================================

local helpers

local Migration = require("settings.engine.migration.legacy_folder_migration_core")
local MemoryTree = require("tests.lua.settings.legacy_folder_migration_contract")
local MERGE = { from_dir = "/h/old", to_dir = "/h/new", backup_dir = "/h/new/bak" }

--- Memory ports whose rename refuses a missing parent. A paths.toml that
--- names a folder is there and cannot be read.
local function strict_ports(tree)
	local ports, snapshot = MemoryTree.memory_ports(tree)
	local rename = ports.rename
	ports.rename = function(from, to)
		if not ports.exists((to:match("^(.*)/"))) then return false, "ENOENT" end
		return rename(from, to)
	end
	ports.read = function() return nil end
	return ports, snapshot
end

--- The rule that brings `source` back when paths.toml cannot follow.
local function rule(key, source)
	return { key = key, old = { source }, new = "/unused", source = source, restorable = true }
end





-- ==============================
-- ==============================
-- ======= 1/ Moving back =======
-- ==============================
-- ==============================


--- Folders that go back.
local function moving_back_cases()
	helpers.describe("legacy folder rollback: moving back", function()
		helpers.it("recreates the former folder the merge removed (legacy-folder-rollback-parent)", function()
			local ports, snapshot = strict_ports({ "/h/", "/h/paths.toml", "/h/old/", "/h/old/mine/", "/h/old/mine/a" })
			local report = Migration.apply({ MERGE }, ports)
			helpers.assert_eq(report.removed, { "/h/old" })
			Migration.publish_paths_file("/h/paths.toml", { rule("Config", "/h/old/mine") }, ".bak", report, ports)
			helpers.assert_eq({ report.paths_file, report.restored, report.kept },
				{ "read_failed", { { from = "/h/new/mine", to = "/h/old/mine" } }, {} })
			helpers.assert_eq(snapshot(), { "/h/", "/h/new/", "/h/old/", "/h/old/mine/", "/h/old/mine/a", "/h/paths.toml" })
			helpers.assert_eq({ report.moved, report.removed }, { {}, {} }, "the report no longer says it left")
		end)

		helpers.it("moves a folder two settings name back once (legacy-folder-rollback-shared)", function()
			-- Another entry stays behind, so the former folder is never removed.
			local ports = strict_ports({ "/h/", "/h/paths.toml", "/h/old/", "/h/old/mine/", "/h/old/mine/a", "/h/old/other" })
			local report = Migration.apply({ { from_dir = "/h/old", to_dir = "/h/new", backup_dir = "/h/new/bak",
				left = { "other" } } }, ports)
			Migration.publish_paths_file("/h/paths.toml", { rule("Config", "/h/old/mine"), rule("Logs", "/h/old/mine") },
				".bak", report, ports)
			helpers.assert_eq(report.restored, { { from = "/h/new/mine", to = "/h/old/mine" } })
			helpers.assert_eq(Migration.failures(report), {})
		end)

		helpers.it("brings a backed-up folder back too", function()
			local ports = strict_ports({ "/h/", "/h/paths.toml", "/h/old/", "/h/old/mine/", "/h/old/mine/a", "/h/new/",
				"/h/new/mine/", "/h/new/mine/b" })
			local report = Migration.apply({ MERGE }, ports)
			helpers.assert_eq(#report.backed_up, 1)
			Migration.publish_paths_file("/h/paths.toml", { rule("Config", "/h/old/mine") }, ".bak", report, ports)
			helpers.assert_eq({ report.restored, report.backed_up, report.kept },
				{ { { from = "/h/new/bak/mine", to = "/h/old/mine" } }, {}, {} })
			helpers.assert_eq({ ports.exists("/h/old/mine/a"), ports.exists("/h/new/mine/b") }, { true, true })
		end)

		helpers.it("fails when the former folder cannot be recreated", function()
			local ports = strict_ports({ "/h/", "/h/paths.toml", "/h/old/", "/h/old/mine/", "/h/old/mine/a" })
			local report = Migration.apply({ MERGE }, ports)
			ports.make_dir = function() return false end
			Migration.publish_paths_file("/h/paths.toml", { rule("Config", "/h/old/mine") }, ".bak", report, ports)
			local stuck = { from = "/h/new/mine", to = "/h/old/mine", reason = "restore_failed", detail = "parent_unavailable" }
			helpers.assert_eq({ Migration.failures(report), report.restored }, { { stuck }, {} })
			helpers.assert_eq({ report.moved, report.removed }, { { { from = "/h/old/mine", to = "/h/new/mine" } }, { "/h/old" } },
				"it is still where it went")
		end)
	end)
end





-- ===========================================
-- ===========================================
-- ======= 2/ The former folder itself =======
-- ===========================================
-- ===========================================


--- The former folder itself.
local function former_folder_cases()
	helpers.describe("legacy folder rollback: the former folder itself", function()
		--- Where a path went after a merge of the given tree.
		local function sent(tree, path)
			return (Migration.relocated(Migration.apply({ MERGE }, (strict_ports(tree))), path, { MERGE }))
		end

		helpers.it("follows a former folder whose entries left (legacy-folder-rollback-whole)", function()
			helpers.assert_eq(sent({ "/h/", "/h/old/", "/h/old/a" }, "/h/old"), "/h/new")
			helpers.assert_eq(sent({ "/h/", "/h/old/", "/h/old/a" }, "/h/old/"), "/h/new")
			helpers.assert_eq(sent({ "/h/", "/h/old/" }, "/h/old"), "/h/new", "an empty one was removed")
			helpers.assert_eq(sent({ "/h/", "/h/old/", "/h/old/a", "/h/new/a" }, "/h/old"), "/h/new",
				"its only entry went to the backup")
			helpers.assert_eq(sent({ "/h/", "/h/old/", "/h/old/a" }, "/h/old/a"), "/h/new/a", "an entry follows its own move")
		end)

		helpers.it("stays with a former folder that kept everything", function()
			helpers.assert_eq(sent({ "/h/", "/h/old/", "/h/old/a", "/h/new/a", "/h/new/bak/a" }, "/h/old"), nil)
			for _, path in ipairs({ "/h", "/h/ol", "/h/older", "/h/new", "/h/old/absent" }) do
				helpers.assert_eq(sent({ "/h/", "/h/old/", "/h/old/a" }, path), nil, path)
			end
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param driver table Driver test API.
return function(driver)
	helpers = driver
	moving_back_cases()
	former_folder_cases()
end
