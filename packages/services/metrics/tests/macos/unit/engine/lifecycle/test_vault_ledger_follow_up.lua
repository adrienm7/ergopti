--- tests/unit/metrics/engine/lifecycle/test_vault_ledger_follow_up.lua

--- ==============================================================================
--- MODULE: Vault Pass And Ledger Copy Sequence (macOS)
--- DESCRIPTION:
--- Drives the macOS migration module over a scripted scheduler and in-memory
--- metadata: once the cached rows are sealed, the same slices copy data.sql,
--- the vault is recorded only at the end, a stopped copy resumes in the next
--- process unless the ledger was replaced, and nothing runs again afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")

local DEVICE, VAULT = "local-device", "0123456789abcdef"
local OWNED = {
	"core.events.timer_scheduler", "metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.text_cipher",
	"metrics.engine.privacy.vault", "metrics.engine.journal.log_manager", "core.fs.adapters.ledger_rewrite_files",
	"metrics.engine.privacy.text_migration", "core.logger.engine.logger", "metrics.engine.journal.purge_ledger",
}

--- Runs a scenario over one Mac's durable state.
local function with_mac(scenario)
	helpers.with_stub_scope(OWNED, function()
		local Vault = require("metrics.engine.privacy.vault_codec")
		local mac = { meta = {}, file = "1:1", ledger = "", stage = "", queue = {}, errors = {} }
		local function statement(id, text)
			return "INSERT OR IGNORE INTO events_typing (device_id, id, text, rich_text, events_json) VALUES ('"
				.. DEVICE .. "', " .. id .. ", '" .. text .. "', NULL, '[]');\n"
		end
		mac.statement = statement
		--- A new process: every module is loaded again over the same disk.
		function mac.start()
			for _, name in ipairs(OWNED) do package.loaded[name] = nil end
			mac.queue = {}
			local logger = helpers.make_logger_stub()
			logger.error = function(_, format, ...) mac.errors[#mac.errors + 1] = string.format(format, ...) end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["core.events.timer_scheduler"] = {
				after = function(_, fn) mac.queue[#mac.queue + 1] = fn return { fn = fn }, true end,
				cancel = function() mac.queue = {} return true end,
				now_ns = function() return hs.timer.absoluteTime() end,
			}
			package.loaded["metrics.engine.journal.sqlite_writer"] = {
				get_db = function() return {} end, get_device_id = function() return DEVICE end,
				count_sealed_rows = function() return 0 end, fetch_sealed_batch = function() return {} end,
				apply_sealed_updates = function() return true end, clear_rich_text = function() return true end,
				get_meta = function(key) return mac.meta[key] end,
				set_meta = function(key, value) mac.meta[key] = value return true end,
			}
			package.loaded["metrics.engine.privacy.text_cipher"] = {
				vault_state = function() return "unlocked" end, legacy_available = function() return true end,
				encrypt = function(_, _, value) return Vault.MARKER .. ":" .. value:reverse() end,
				decrypt = function(value) return value:sub(#Vault.MARKER + 2):reverse() end,
			}
			package.loaded["metrics.engine.privacy.vault"] = { keyring = function()
				return { active = function() return "key", VAULT, "mac" end }
			end }
			package.loaded["metrics.engine.journal.log_manager"] = { ledger_for_rewrite = function()
				return { path = "/ledger", is_idle = function() return true end }
			end }
			-- Its own modules need the bridge, which this scenario does not play
			package.loaded["metrics.engine.journal.purge_ledger"] = { is_running = function() return false end }
			package.loaded["core.fs.adapters.ledger_rewrite_files"] = {
				identity = function() return mac.file end,
				new = function() return {
					read = function(offset, count)
						mac.reads = (mac.reads or 0) + 1
						mac.first_read = mac.first_read or offset
						return mac.ledger:sub(offset + 1, offset + count)
					end,
					write = function(offset, text)
						mac.stage = mac.stage:sub(1, offset) .. text .. mac.stage:sub(offset + #text + 1)
						return true
					end,
					read_stage = function(offset, count) return mac.stage:sub(offset + 1, offset + count) end,
					publish = function()
						mac.recorded_before_publication = mac.meta.ledger_vault_id ~= nil
						mac.ledger, mac.published = mac.stage, (mac.published or 0) + 1
						return "done"
					end,
					discard = function() end,
				} end,
			}
			mac.first_read, mac.reads = nil, 0
			return require("metrics.engine.privacy.text_migration")
		end
		--- Runs at most `limit` armed slices.
		function mac.run(limit)
			for _ = 1, limit or 500 do
				local slice = table.remove(mac.queue, 1)
				if not slice then return end
				slice()
			end
		end
		scenario(mac)
	end)
end

helpers.describe("vault pass and ledger copy (vault-migration)", function()
	helpers.it("(vault-migration) copies the ledger after the rows and records the vault last", function()
		with_mac(function(mac)
			mac.ledger = mac.statement(1, "clear")
			helpers.assert_true(mac.start().start())
			mac.run()
			helpers.assert_eq(mac.recorded_before_publication, false)
			helpers.assert_nil(mac.ledger:find("clear", 1, true))
			helpers.assert_eq(mac.meta.ledger_vault_id, VAULT)
			mac.start().start()
			mac.run()
			helpers.assert_eq(mac.reads, 0, "a sealed ledger is not read again")
			helpers.assert_eq(mac.published, 1)
		end)
	end)

	helpers.it("(vault-migration) resumes a stopped copy, and restarts it when the ledger was replaced", function()
		for _, replaced in ipairs({ false, true }) do
			with_mac(function(mac)
				local big = {}
				for id = 1, 90 do big[id] = mac.statement(id, ("clear" .. id .. " "):rep(12000)) end
				mac.ledger = table.concat(big)
				-- The clock moves so far at each look that a slice copies one block
				local real, now = hs.timer.absoluteTime, 0
				hs.timer.absoluteTime = function() now = now + 1e9 return now end
				local ok, failure = pcall(function()
					mac.start().start()
					while (mac.meta.ledger_vault_rewrite or "") == "" do mac.run(1) end
					helpers.assert_nil(mac.meta.ledger_vault_id, "the copy is not finished")
					if replaced then mac.file = "1:2" end
					local migration = mac.start()
					migration.start()
					mac.run(3000)
					helpers.assert_eq(mac.first_read == 0, replaced, "where the second process starts")
				end)
				hs.timer.absoluteTime = real
				if not ok then error(failure, 0) end
				helpers.assert_eq(mac.meta.ledger_vault_id, VAULT)
				helpers.assert_eq(mac.meta.ledger_vault_rewrite, "")
				helpers.assert_nil(mac.ledger:find("clear", 1, true))
				local _, rows = mac.ledger:gsub("INSERT OR IGNORE", "")
				helpers.assert_eq(rows, 90, "no row is lost or repeated")
			end)
		end
	end)

	helpers.it("(vault-migration) reports a ledger it cannot read and leaves it as it is", function()
		with_mac(function(mac)
			mac.ledger = "UPDATE events_typing SET text = 'clear';\n"
			mac.start().start()
			mac.run()
			helpers.assert_nil(mac.meta.ledger_vault_id, "nothing claims a sealed ledger")
			helpers.assert_true(mac.ledger:find("clear", 1, true) ~= nil)
			helpers.assert_true(#mac.errors > 0)
		end)
	end)
end)
