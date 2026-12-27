--- tests/unit/metrics/engine/privacy/test_text_migration_ledger.lua

--- ==============================================================================
--- MODULE: Vault Pass Over The Writer And The Ledger (macOS)
--- DESCRIPTION:
--- Drives the macOS migration over scripted writer, ledger copy and timer: rows
--- are read and written through the writer under this Mac's identifier, the
--- resume point is saved and reused only for the same vault and file, and the
--- vault is recorded only for a ledger that was wholly copied.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "metrics.engine.privacy.text_migration", "metrics.engine.journal.purge_ledger",
	"core.logger.engine.logger", "core.events.timer_scheduler",
	"metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.text_cipher", "metrics.engine.privacy.vault",
	"metrics.engine.journal.log_manager", "core.fs.adapters.ledger_rewrite_files",
	"metrics.engine.journal.ledger_rewrite" }

local CHECKPOINT = require("core.timing.engine.timings").count("limits", "ledger_rewrite_checkpoint_bytes")
local Json = require("core.text.engine.json")
local MARKER = require("metrics.engine.privacy.vault_codec").MARKER

--- The cache's writer over the scenario's rows, which notes each call.
local function stub_writer(mac)
	local function seen(name, ...) mac.calls[#mac.calls + 1] = { name, ... } end
	package.loaded["metrics.engine.journal.sqlite_writer"] = {
		get_db = function() return mac.db end, get_device_id = function() return "this-mac" end,
		count_sealed_rows = function(device, name)
			seen("count", device, name)
			return name == "events_typing" and #mac.rows or 0
		end,
		fetch_sealed_batch = function(device, after, limit, name)
			seen("fetch", device, name)
			local batch = {}
			for _, row in ipairs(name == "events_typing" and mac.rows or {}) do
				if row.id > after and #batch < limit then batch[#batch + 1] = row end
			end
			return batch
		end,
		apply_sealed_updates = function(device, updates, name)
			seen("apply", device, name)
			for _, update in ipairs(updates) do mac.applied[#mac.applied + 1] = update end
			return true
		end,
		clear_rich_text = function(device) seen("clear", device) return true end,
		get_meta = function(key) return mac.meta[key] end,
		set_meta = function(key, value)
			if mac.refuse_meta == key then return false end
			mac.meta[key] = value
			mac.writes = (mac.writes or 0) + (key == "ledger_vault_rewrite" and value ~= "" and 1 or 0)
			return true
		end,
	}
end

local function with_mac(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local mac = { db = {}, meta = {}, queue = {}, errors = {}, rows = {}, calls = {}, applied = {}, vault = "vault-a",
			file = "1:1", ledger = true, steps = {}, copies = {}, cancelled = 0, source = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, template, ...) mac.errors[#mac.errors + 1] = string.format(template, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			now_ns = function() return 0 end, cancel = function() mac.queue = {} return true end,
			after = function(_, fn) mac.queue[#mac.queue + 1] = fn return {}, true end,
		}
		stub_writer(mac)
		package.loaded["metrics.engine.privacy.text_cipher"] = {
			vault_state = function() return "unlocked" end, legacy_available = function() return true end,
			encrypt = function(_, _, value) return MARKER .. ":" .. value end,
			decrypt = function(value) return value:sub(#MARKER + 2) end,
		}
		package.loaded["metrics.engine.privacy.vault"] = { keyring = function()
			if mac.no_keyring then return nil end
			return { active = function() return "key", mac.vault end }
		end }
		package.loaded["metrics.engine.journal.log_manager"] = { ledger_for_rewrite = function()
			if not mac.ledger then return nil end
			return { path = "/ledger", is_idle = function() return true end }
		end }
		-- Its own modules need the bridge, which this scenario does not play
		package.loaded["metrics.engine.journal.purge_ledger"] = { is_running = function() return false end }
		package.loaded["core.fs.adapters.ledger_rewrite_files"] = {
			identity = function() return mac.file end, new = function() return {} end,
		}
		package.loaded["metrics.engine.journal.ledger_rewrite"] = { new = function(options)
			mac.copies[#mac.copies + 1] = options
			return {
				step = function()
					local next_step = table.remove(mac.steps, 1) or { "done" }
					if next_step[1] == "raise" then error("disk gone", 0) end
					mac.source = next_step[2] or mac.source
					return next_step[1], next_step[3]
				end,
				state = function() return { source = mac.source, changed = 1, kept = 0 } end,
				cancel = function() mac.cancelled = mac.cancelled + 1 end,
			}
		end }
		local migration = require("metrics.engine.privacy.text_migration")
		function mac.run(limit)
			for _ = 1, limit or 50 do
				local slice = table.remove(mac.queue, 1)
				if not slice then return end
				slice()
			end
		end
		scenario(mac, migration)
	end)
end

helpers.describe("the vault pass over the writer", function()
	helpers.it("seals this Mac's rows and records the ledger last", function()
		with_mac(function(mac, migration)
			mac.rows = { { id = 1, values = { text = "typed", events_json = "[]" } } }
			helpers.assert_eq(migration.start(), true)
			mac.run()
			helpers.assert_eq(#mac.applied, 1)
			local sealed = {}
			for _, assignment in ipairs(mac.applied[1].assignments) do sealed[assignment.name] = assignment.value end
			helpers.assert_eq(sealed.text, MARKER .. ":typed")
			local names = {}
			for _, call in ipairs(mac.calls) do
				helpers.assert_eq(call[2], "this-mac", call[1])
				names[call[1]] = true
			end
			helpers.assert_true(names.count and names.fetch and names.apply and names.clear)
			helpers.assert_eq(mac.copies[1].device_id, "this-mac")
			helpers.assert_eq(mac.copies[1].budget_ms, 15)
			helpers.assert_eq(mac.meta.ledger_vault_id, "vault-a")
			helpers.assert_eq(migration.is_ledger_sealed(), true)
			helpers.assert_eq(migration.is_rewriting(), false)
		end)
	end)

	helpers.it("starts nothing without an open cache", function()
		with_mac(function(mac, migration)
			mac.db = nil
			helpers.assert_eq(migration.start(), false)
			helpers.assert_eq(#mac.queue, 0)
		end)
	end)

	helpers.it("calls the ledger sealed only for the open vault with a cache", function()
		with_mac(function(mac, migration)
			helpers.assert_eq(migration.is_ledger_sealed(), false)
			mac.meta.ledger_vault_id = "vault-b"
			helpers.assert_eq(migration.is_ledger_sealed(), false)
			mac.meta.ledger_vault_id = "vault-a"
			helpers.assert_eq(migration.is_ledger_sealed(), true)
			mac.db = nil
			helpers.assert_eq(migration.is_ledger_sealed(), false)
			mac.db, mac.no_keyring = {}, true
			helpers.assert_eq(migration.is_ledger_sealed(), false)
			mac.no_keyring, mac.vault, mac.meta.ledger_vault_id = false, nil, nil
			helpers.assert_eq(migration.is_ledger_sealed(), false, "no open vault")
		end)
	end)
end)

helpers.describe("the ledger copy", function()
	for _, case in ipairs({
		{ "there is no ledger", function(mac) mac.ledger = false end },
		{ "the ledger has no identity", function(mac) mac.file = nil end },
		{ "no vault is open", function(mac) mac.vault = nil end },
		{ "this vault already sealed it", function(mac) mac.meta.ledger_vault_id = "vault-a" end },
	}) do
		helpers.it("is not opened when " .. case[1], function()
			with_mac(function(mac, migration)
				case[2](mac)
				migration.start()
				mac.run()
				helpers.assert_eq(#mac.copies, 0)
				helpers.assert_eq(#mac.queue, 0)
				helpers.assert_eq(migration.is_rewriting(), false)
			end)
		end)
	end
end)

helpers.describe("the resume point of the ledger copy", function()
	helpers.it("saves a resume point each time enough bytes were copied", function()
		with_mac(function(mac, migration)
			mac.steps = { { "more", CHECKPOINT - 1 }, { "more", CHECKPOINT }, { "more", 2 * CHECKPOINT - 1 },
				{ "more", 2 * CHECKPOINT } }
			migration.start()
			local function until_step(count)
				while #mac.steps > 4 - count do mac.run(1) end
			end
			until_step(1)
			helpers.assert_eq(mac.writes or 0, 0)
			helpers.assert_eq(migration.is_rewriting(), true)
			until_step(2)
			helpers.assert_eq(mac.writes, 1)
			local saved = Json.decode(mac.meta.ledger_vault_rewrite)
			helpers.assert_eq(saved.vault_id, "vault-a")
			helpers.assert_eq(saved.file, "1:1")
			helpers.assert_eq(saved.state.source, CHECKPOINT)
			until_step(3)
			helpers.assert_eq(mac.writes, 1)
			until_step(4)
			helpers.assert_eq(mac.writes, 2)
			mac.run()
			helpers.assert_eq(mac.meta.ledger_vault_rewrite, "")
		end)
	end)

	helpers.it("saves again when the writer refused the resume point", function()
		with_mac(function(mac, migration)
			mac.refuse_meta = "ledger_vault_rewrite"
			mac.steps = { { "more", CHECKPOINT }, { "more", CHECKPOINT + 1 } }
			migration.start()
			while #mac.steps > 1 do mac.run(1) end
			mac.refuse_meta = nil
			mac.run(1)
			helpers.assert_eq(mac.writes, 1)
		end)
	end)

	for _, case in ipairs({
		{ "the same vault and file", { vault_id = "vault-a", file = "1:1", state = { source = 9 } }, true },
		{ "another vault", { vault_id = "vault-b", file = "1:1", state = { source = 9 } }, false },
		{ "another file", { vault_id = "vault-a", file = "2:2", state = { source = 9 } }, false },
		{ "an unreadable value", "{broken", false },
	}) do
		helpers.it((case[3] and "resumes from " or "starts over after ") .. case[1], function()
			with_mac(function(mac, migration)
				mac.meta.ledger_vault_rewrite = type(case[2]) == "string" and case[2] or Json.encode(case[2])
				migration.start()
				mac.run()
				helpers.assert_eq(mac.copies[1].state and mac.copies[1].state.source, case[3] and 9 or nil)
			end)
		end)
	end

	helpers.it("saves no resume point for bytes it had already saved", function()
		with_mac(function(mac, migration)
			mac.meta.ledger_vault_rewrite = Json.encode({ vault_id = "vault-a", file = "1:1",
				state = { source = CHECKPOINT } })
			mac.steps = { { "more", 2 * CHECKPOINT - 1 } }
			migration.start()
			while #mac.steps > 0 do mac.run(1) end
			helpers.assert_eq(mac.writes or 0, 0)
		end)
	end)
end)

helpers.describe("a ledger copy that stops", function()
	for _, case in ipairs({ { "fails", { "failed", 0, "no space" }, "no space" },
		{ "raises", { "raise" }, "disk gone" } }) do
		helpers.it("records nothing when a step " .. case[1], function()
			with_mac(function(mac, migration)
				mac.meta.ledger_vault_rewrite = "{}"
				mac.steps = { case[2] }
				migration.start()
				mac.run()
				helpers.assert_eq(mac.cancelled, 1)
				helpers.assert_nil(mac.meta.ledger_vault_id)
				helpers.assert_eq(mac.meta.ledger_vault_rewrite, "")
				helpers.assert_eq(migration.is_rewriting(), false)
				helpers.assert_eq(#mac.queue, 0)
				helpers.assert_true(mac.errors[1]:find(case[3], 1, true) ~= nil)
			end)
		end)
	end

	helpers.it("opens a new copy when another vault takes over", function()
		with_mac(function(mac, migration)
			mac.steps = { { "more", 1 } }
			migration.start()
			while #mac.steps > 0 do mac.run(1) end
			mac.vault = "vault-b"
			mac.run()
			helpers.assert_eq(#mac.copies, 2)
			helpers.assert_eq(mac.meta.ledger_vault_id, "vault-b")
		end)
	end)
end)

helpers.describe("the ledger copy's time budget", function()
	helpers.it("is measured on a millisecond clock", function()
		with_mac(function(mac, migration)
			package.loaded["core.events.timer_scheduler"].now_ns = function() return 2000000000 end
			helpers.assert_eq(migration.start(), true)
			mac.run()
			helpers.assert_eq(mac.copies[1].now_ms(), 2000)
		end)
	end)
end)
