--- tests/unit/metrics/engine/privacy/test_text_migration_owner.lua

--- ==============================================================================
--- MODULE: Who May Seal data.sql, And When It Counts As Sealed
--- DESCRIPTION:
--- The vault pass rewrites the user's whole history. It must wait for a purge,
--- resume only its own copy, let another owner of the file stop it, and never
--- claim that a history is sealed when nothing recorded it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local PREFIX = "metrics.engine."
local MIGRATION = PREFIX .. "privacy.text_migration"
local STUBBED = {
	"core.logger.engine.logger", "core.events.timer_scheduler", PREFIX .. "journal.sqlite_writer",
	PREFIX .. "privacy.text_cipher", PREFIX .. "privacy.text_migration_driver", PREFIX .. "journal.ledger_rewrite",
	"core.fs.adapters.ledger_rewrite_files", PREFIX .. "journal.log_manager", PREFIX .. "journal.purge_ledger",
	PREFIX .. "privacy.vault", PREFIX .. "privacy.ledger_seal", "core.fs.adapters.ledger_scrub",
}
local VaultData = require(PREFIX .. "privacy.vault_data").migration
local CACHE, LEDGER = "/cache/db.sqlite", "/metrics/by_device/mine/data.sql"

--- The rewrite of data.sql the module under test drives.
local function fake_rewrite(world)
	return { new = function(options)
		world.copies[#world.copies + 1] = options
		return {
			step = function() return world.status, world.reason end,
			state = function() return { source = world.source, changed = 7, kept = 2 } end,
			cancel = function() world.canceled = world.canceled + 1 end,
		}
	end }
end

--- The writer of the cache: `world.open` says whether the metrics are on.
local function fake_writer(world)
	return {
		get_db = function() return world.open and {} or nil end,
		get_device_id = function() return "mine" end,
		get_meta = function(key) return world.meta[key] end,
		set_meta = function(key, value) world.meta[key] = value return true end,
	}
end

--- Runs a case over a cache, a vault and a copy held in memory.
--- @param body function fn(migration, world, step)
local function with_migration(body)
	local slots = { MIGRATION }
	for _, name in ipairs(STUBBED) do slots[#slots + 1] = name end
	helpers.with_fresh_modules(slots, function()
		local world = { open = true, vault_id = "vault-a", meta = {}, copies = {}, canceled = 0, status = "more",
			source = 10, logs = {}, rows = {}, cache_reads = 0 }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "error" }) do
			logger[level] = function(_, message, ...) world.logs[#world.logs + 1] = level .. ": " .. message:format(...) end
		end
		local options
		local stubs = {
			logger, { now_ns = function() return 0 end }, fake_writer(world), {},
			{ new = function(given) options = given return {} end }, fake_rewrite(world),
			{ identity = function() return "file-1" end, new = function() return {} end },
			{ ledger_for_rewrite = function() return { path = LEDGER } end },
			{ is_running = function() return world.purging == true end },
			{ keyring = function()
				return not world.no_keyring and { active = function() return "key", world.vault_id end } or nil
			end },
			{ is_sealed = function(path, idle) world.read = { path, idle() } return world.sealed end },
			{ with_database = function(path, use)
				world.cache_read, world.cache_reads = path, world.cache_reads + 1
				use({ nrows = function()
					local index = 0
					return function() index = index + 1 return world.rows[index] end
				end })
			end },
		}
		for index, name in ipairs(STUBBED) do package.loaded[name] = stubs[index] end
		local migration = require(MIGRATION)
		body(migration, world, options.follow_up, options)
	end)
end

helpers.describe("the vault pass over data.sql", function()
	helpers.it("waits for a purge, touching nothing, then starts", function()
		with_migration(function(migration, world, step)
			world.purging = true
			helpers.assert_eq({ step(), #world.copies, migration.is_rewriting() }, { true, 0, false })
			world.purging = false
			helpers.assert_eq({ step(), #world.copies, migration.is_rewriting() }, { true, 1, true })
		end)
	end)

	helpers.it("does nothing without a vault or without the cache", function()
		with_migration(function(_, world, step)
			world.vault_id = nil
			helpers.assert_eq({ step(), #world.copies }, { false, 0 })
			world.vault_id, world.open = "vault-a", false
			helpers.assert_eq({ step(), #world.copies }, { false, 0 })
		end)
	end)

	helpers.it("starts at the first byte, and says so, when no copy was saved", function()
		for _, saved in ipairs({ false, "" }) do
			with_migration(function(_, world, step)
				world.meta[VaultData.rewrite_meta] = saved or nil
				step()
				helpers.assert_nil(world.copies[1].state)
				helpers.assert_eq(world.logs, { "start: Sealing the metrics ledger with the vault, from byte 0…" })
			end)
		end
	end)

	helpers.it("resumes its own copy from the byte it saved", function()
		with_migration(function(_, world, step)
			world.meta[VaultData.rewrite_meta] = Json.encode({ vault_id = "vault-a", file = "file-1", state = { source = 42 } })
			step()
			helpers.assert_eq(world.copies[1].state.source, 42)
			helpers.assert_eq(world.logs, { "start: Sealing the metrics ledger with the vault, from byte 42…" })
		end)
	end)

	helpers.it("records the vault, reports the counts and ends once the file is replaced", function()
		with_migration(function(migration, world, step)
			world.status = "done"
			helpers.assert_eq({ step(), migration.is_rewriting() }, { false, false })
			helpers.assert_eq({ world.meta[VaultData.ledger_meta], world.meta[VaultData.rewrite_meta] }, { "vault-a", "" })
			helpers.assert_eq(world.logs[2],
				"success: Metrics ledger sealed by the vault: 7 value(s), 2 kept as they were.")
		end)
	end)

	helpers.it("ends the pass and records no vault when the copy failed", function()
		with_migration(function(_, world, step)
			world.status, world.reason = "failed", "disk full"
			helpers.assert_eq({ step(), world.canceled, world.meta[VaultData.ledger_meta] == nil }, { false, 1, true })
		end)
	end)

	helpers.it("is canceled, with its resume point, when the file is replaced by another owner", function()
		with_migration(function(migration, world, step)
			step()
			world.meta[VaultData.rewrite_meta] = "offsets of the former file"
			migration.forget_rewrite()
			helpers.assert_eq({ world.canceled, migration.is_rewriting(), world.meta[VaultData.rewrite_meta] },
				{ 1, false, "" })
			migration.forget_rewrite()
			helpers.assert_eq(world.canceled, 1, "no copy was left to cancel")
		end)
	end)

	helpers.it("reads its cursor back from the cache", function()
		with_migration(function(_, world, _, options)
			options.backend.set_cursor("row 12")
			helpers.assert_eq(options.backend.get_cursor(), "row 12")
		end)
	end)
end)

helpers.describe("whether the history is sealed", function()
	helpers.it("is what the open cache recorded, and data.sql is not read", function()
		with_migration(function(migration, world)
			migration.set_closed_cache(CACHE, LEDGER)
			world.sealed = true
			helpers.assert_eq(migration.is_ledger_sealed(), false, "nothing was recorded")
			world.meta[VaultData.ledger_meta] = "vault-a"
			helpers.assert_eq(migration.is_ledger_sealed(), true)
			world.meta[VaultData.ledger_meta] = "vault-b"
			helpers.assert_eq({ migration.is_ledger_sealed(), world.read == nil }, { false, true })
		end)
	end)

	helpers.it("is what the closed cache recorded while the metrics are off", function()
		with_migration(function(migration, world)
			world.open = false
			migration.set_closed_cache(CACHE, LEDGER)
			world.rows = { { value = "vault-a" } }
			helpers.assert_eq({ migration.is_ledger_sealed(), world.cache_read, world.read == nil }, { true, CACHE, true })
			world.rows, world.sealed = { { value = "vault-b" } }, true
			helpers.assert_eq({ migration.is_ledger_sealed(), world.read == nil }, { false, true })
		end)
	end)

	helpers.it("is what data.sql itself shows when the closed cache recorded nothing", function()
		with_migration(function(migration, world)
			world.open = false
			migration.set_closed_cache(CACHE, LEDGER)
			for _, sealed in ipairs({ true, false }) do
				world.sealed = sealed
				helpers.assert_eq(migration.is_ledger_sealed(), sealed)
			end
			helpers.assert_eq(world.read, { LEDGER, true }, "no writer has the file open")
		end)
	end)

	helpers.it("is never claimed without a named file, a keyring or a vault", function()
		with_migration(function(migration, world)
			world.open = false
			helpers.assert_eq({ migration.is_ledger_sealed(), world.cache_reads }, { false, 0 })
			world.no_keyring = true
			helpers.assert_eq(migration.is_ledger_sealed(), false)
			world.no_keyring, world.vault_id = false, nil
			helpers.assert_eq(migration.is_ledger_sealed(), false)
		end)
	end)
end)
