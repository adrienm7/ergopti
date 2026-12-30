--- tests/unit/settings/factory_reset_journal/test_factory_reset_reconciliation_mutation.lua

--- ==============================================================================
--- MODULE: Factory-Reset Journal, Boot Reconciliation
--- DESCRIPTION:
--- Pins the exact file operations of each boot reconciliation and each refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.factory_reset_journal.fixture")
local SOURCE = Fixture.SOURCE
local BACKUP = Fixture.BACKUP
local OTHER = Fixture.OTHER
local OTHER_BACKUP = Fixture.OTHER_BACKUP
local CAPTURED = Fixture.CAPTURED
local OTHER_INO = Fixture.OTHER_INO
local OTHER_DEV = Fixture.OTHER_DEV
local copy = Fixture.copy
local with_journal = Fixture.with_journal
local PERSISTED = Fixture.PERSISTED
local document = Fixture.document
local boot = Fixture.boot
local LOCK = Fixture.LOCK
local UNLOCK = Fixture.UNLOCK
local LINK = Fixture.LINK
local REMOVE_SOURCE = Fixture.REMOVE_SOURCE
local REMOVE_BACKUP = Fixture.REMOVE_BACKUP

local function register_decision_cases()
	helpers.it("settles each reachable state of a decision with the exact file operations", function()
		with_journal(function(f)
			for _, case in ipairs({
				{ "prepared", CAPTURED, nil, { LOCK, UNLOCK, "write" }, CAPTURED },
				{ "prepared", CAPTURED, CAPTURED, { LOCK, REMOVE_BACKUP, UNLOCK, "write" }, CAPTURED },
				{ "prepared", nil, CAPTURED, { LOCK, LINK, REMOVE_BACKUP, UNLOCK, "write" }, CAPTURED },
				{ "commit", nil, nil, { LOCK, UNLOCK, "write" } },
				{ "commit", nil, CAPTURED, { LOCK, REMOVE_BACKUP, UNLOCK, "write" } },
				{ "commit", CAPTURED, CAPTURED, { LOCK, REMOVE_SOURCE, REMOVE_BACKUP, UNLOCK, "write" } },
			}) do
				helpers.assert_eq(boot(f, case[1], case[2], case[3]), true)
				helpers.assert_eq(f.files.log, case[4])
				helpers.assert_eq(f.files.nodes, { [SOURCE] = case[5] }, "the shadow is consumed")
				helpers.assert_eq(f.files.document(), document("cleared"))
				f.logged("info factory_reset_journal Factory-reset " .. case[1]
					.. " journal reconciled before configuration load.")
			end
		end)
	end)

	helpers.it("leaves both paths untouched when they do not match the decision", function()
		local prepared, commit = "prepared reset paths conflict", "committed reset paths conflict"
		local cases = {
			{ "prepared", nil, nil, prepared }, { "commit", CAPTURED, nil, commit },
		}
		for _, stranger in ipairs({ OTHER_INO, OTHER_DEV }) do
			for _, case in ipairs({
				{ "prepared", stranger, nil, "prepared source no longer has the captured identity" },
				{ "prepared", stranger, stranger, prepared },
				{ "prepared", CAPTURED, stranger, prepared },
				{ "prepared", stranger, CAPTURED, prepared },
				{ "prepared", nil, stranger, "recovery shadow no longer has the captured identity" },
				{ "commit", nil, stranger, "commit shadow no longer has the captured identity" },
				{ "commit", stranger, stranger, commit },
				{ "commit", CAPTURED, stranger, commit },
				{ "commit", stranger, CAPTURED, commit },
				{ "commit", stranger, nil, commit },
			}) do cases[#cases + 1] = case end
		end
		with_journal(function(f)
			for _, case in ipairs(cases) do
				local settled = boot(f, case[1], case[2], case[3])
				helpers.assert_eq(settled, false, case[4])
				f.logged("Factory-reset boot reconciliation failed for '" .. SOURCE .. "': " .. case[4] .. ".")
				helpers.assert_eq(f.files.log, { LOCK, UNLOCK }, "no operation on a conflict")
				helpers.assert_eq(f.files.nodes, { [SOURCE] = case[2], [BACKUP] = case[3] })
				helpers.assert_eq(f.files.document(), document(case[1], { PERSISTED }), "the decision stays owned")
			end
		end)
	end)

	helpers.it("accepts an originally absent path only while both paths stay absent", function()
		local absent = { path = SOURCE, backup = BACKUP, existed = false }
		with_journal(function(f)
			for _, phase in ipairs({ "prepared", "commit" }) do
				helpers.assert_eq(boot(f, phase, nil, nil, absent), true)
				f.logged("journal reconciled")
				for _, nodes in ipairs({ { CAPTURED, nil }, { nil, CAPTURED }, { CAPTURED, CAPTURED } }) do
					helpers.assert_eq(boot(f, phase, nodes[1], nodes[2], absent), false)
					f.logged("': an originally absent path gained reset bytes.")
					helpers.assert_eq(f.files.log, { LOCK, UNLOCK })
				end
			end
		end)
	end)
end

local function register_refusal_cases()
	helpers.it("refuses a path it cannot classify as a regular file", function()
		with_journal(function(f)
			local unreadable = { unreadable = "permission denied" }
			local directory = { mode = "directory", dev = 1, ino = 11 }
			for _, case in ipairs({
				{ unreadable, nil, "': permission denied." }, { nil, unreadable, "': permission denied." },
				{ CAPTURED, unreadable, "': permission denied." },
				{ directory, CAPTURED, "': ok." }, { nil, directory, "': ok." },
			}) do
				for _, phase in ipairs({ "prepared", "commit" }) do
					helpers.assert_eq(boot(f, phase, case[1], case[2]), false)
					f.logged(case[3])
					helpers.assert_eq(f.files.log, { LOCK, UNLOCK })
				end
			end
			for _, case in ipairs({
				{ function() error("lstat raised") end, "lstat raised" },
				{ function() return nil, nil end, "': pathname is not a regular file." },
				{ function() return { mode = "file" }, "absent" end, "': absent." },
				{ function() return "attributes", "ok" end, "': ok." },
			}) do
				f.files.faults.classify_no_follow = case[1]
				helpers.assert_eq(boot(f, "commit", nil, nil), false)
				f.logged(case[2])
			end
		end)
	end)

	helpers.it("stops at the first refused operation and keeps the decision", function()
		with_journal(function(f)
			local function refuse(operation, phase, source, backup, target, log)
				for _, answer in ipairs({
					{ function() return false, "refused operation" end, "': refused operation." },
					{ function() return 1, "loose success" end, "': loose success." },
					{ function() error("operation raised") end, "operation raised" },
				}) do
					f.files.faults[operation] = function(path, ...)
						if path == target then return answer[1]() end
					end
					helpers.assert_eq(boot(f, phase, source, backup), false)
					f.logged(answer[2])
					helpers.assert_eq(f.files.log, log)
					helpers.assert_eq(f.files.document(), document(phase, { PERSISTED }))
				end
				f.files.faults[operation] = nil
			end
			refuse("remove_exact", "prepared", CAPTURED, CAPTURED, BACKUP, { LOCK, UNLOCK })
			refuse("hard_link_create_only", "prepared", nil, CAPTURED, BACKUP, { LOCK, UNLOCK })
			refuse("remove_exact", "prepared", nil, CAPTURED, BACKUP, { LOCK, LINK, UNLOCK })
			refuse("remove_exact", "commit", nil, CAPTURED, BACKUP, { LOCK, UNLOCK })
			refuse("remove_exact", "commit", CAPTURED, CAPTURED, SOURCE, { LOCK, UNLOCK })
			refuse("remove_exact", "commit", CAPTURED, CAPTURED, BACKUP, { LOCK, REMOVE_SOURCE, UNLOCK })
		end)
	end)

	helpers.it("reports a settlement that was not published", function()
		with_journal(function(f)
			f.files.faults.write_if_unchanged = function() return false, "bytes changed" end
			helpers.assert_eq(boot(f, "commit", nil, nil), false)
			f.logged("error factory_reset_journal Factory-reset boot journal settlement refused: bytes changed.")
		end)
	end)
end

local function register_path_and_entry_cases()
	helpers.it("proves the outcome of each operation against a racing writer", function()
		with_journal(function(f)
			-- After `operation`, `path` holds `node` (nil: vanished).
			local function race(phase, source, backup, operation, target, path, node, reason)
				f.files.after[operation] = function(first)
					if first == target then f.files.nodes[path] = copy(node) end
				end
				helpers.assert_eq(boot(f, phase, source, backup), false, reason)
				f.logged("': " .. reason .. ".")
				helpers.assert_eq(f.files.document(), document(phase, { PERSISTED }))
				f.files.after[operation] = nil
			end
			local linked = "linked restore postcondition failed"
			race("prepared", CAPTURED, CAPTURED, "remove_exact", BACKUP, SOURCE, nil, linked)
			race("prepared", CAPTURED, CAPTURED, "remove_exact", BACKUP, SOURCE, OTHER_INO, linked)
			race("prepared", CAPTURED, CAPTURED, "remove_exact", BACKUP, BACKUP, CAPTURED, linked)
			local link = "restore hard-link postcondition failed"
			race("prepared", nil, CAPTURED, "hard_link_create_only", BACKUP, SOURCE, nil, link)
			race("prepared", nil, CAPTURED, "hard_link_create_only", BACKUP, SOURCE, OTHER_DEV, link)
			local restored = "restored file postcondition failed"
			race("prepared", nil, CAPTURED, "remove_exact", BACKUP, SOURCE, nil, restored)
			race("prepared", nil, CAPTURED, "remove_exact", BACKUP, SOURCE, OTHER_INO, restored)
			race("prepared", nil, CAPTURED, "remove_exact", BACKUP, BACKUP, CAPTURED, restored)
			local committed = "committed reset cleanup postcondition failed"
			race("commit", nil, CAPTURED, "remove_exact", BACKUP, SOURCE, OTHER_INO, committed)
			race("commit", nil, CAPTURED, "remove_exact", BACKUP, BACKUP, CAPTURED, committed)
			local cleanup = "linked commit cleanup postcondition failed"
			race("commit", CAPTURED, CAPTURED, "remove_exact", BACKUP, SOURCE, OTHER_INO, cleanup)
			race("commit", CAPTURED, CAPTURED, "remove_exact", BACKUP, BACKUP, CAPTURED, cleanup)
		end)
	end)

	helpers.it("works on the resolved spelling of each locked path", function()
		with_journal(function(f)
			f.files.resolved = { [SOURCE] = "/real/config.toml", [BACKUP] = "/real/shadow" }
			f.files.store(document("prepared", { PERSISTED }))
			f.files.nodes = { ["/real/shadow"] = copy(CAPTURED) }
			helpers.assert_eq(f.owner():reconcile(), true)
			helpers.assert_eq(f.files.nodes, { ["/real/config.toml"] = CAPTURED })
			helpers.assert_eq(f.files.log, {
				LOCK, "link /real/shadow /real/config.toml", "remove /real/shadow", UNLOCK, "write",
			})
			-- A lock port that resolves nothing leaves the journal's own spelling.
			f.files.faults.acquire_write_locks = function() return { name = "group" }, true end
			f.lines[1] = nil
			helpers.assert_eq(boot(f, "commit", nil, CAPTURED), true)
			helpers.assert_eq(f.files.log, { REMOVE_BACKUP, UNLOCK, "write" })
		end)
	end)

	helpers.it("reconciles every entry before it clears, and stops at the first failure", function()
		with_journal(function(f)
			local second = { path = OTHER, backup = OTHER_BACKUP, existed = true, identity = { dev = "1", ino = "21" } }
			local other_lock = "lock " .. OTHER .. " " .. OTHER_BACKUP
			f.files.store(document("commit", { PERSISTED, second }))
			f.files.nodes = { [BACKUP] = copy(CAPTURED), [OTHER_BACKUP] = { dev = 1, ino = 21 } }
			helpers.assert_eq(f.owner():reconcile(), true)
			helpers.assert_eq(f.files.nodes, {})
			helpers.assert_eq(f.files.log, {
				other_lock, "remove " .. OTHER_BACKUP, UNLOCK, LOCK, REMOVE_BACKUP, UNLOCK, "write",
			})
			f.lines[1] = nil
			f.files.log = {}
			f.files.store(document("commit", { PERSISTED, second }))
			f.files.nodes = { [BACKUP] = copy(CAPTURED), [OTHER_BACKUP] = copy(OTHER_INO) }
			helpers.assert_eq(f.owner():reconcile(), false)
			f.logged("failed for '" .. OTHER .. "': commit shadow")
			helpers.assert_eq(f.files.nodes[BACKUP], CAPTURED, "the later entry is not touched")
		end)
	end)
end

helpers.describe("factory-reset boot reconciliation", function()
	register_decision_cases()
	register_refusal_cases()
	register_path_and_entry_cases()
end)
