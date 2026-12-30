--- _shared/tests/lua/core/text_migration_runner_contract.lua

--- ==============================================================================
--- MODULE: Typed-Text Migration Runner Contract
--- DESCRIPTION:
--- Drives keystats/text_migration_runner over an in-memory backend, the way its
--- header says a test can. The runner decides where the resume cursor may
--- advance, what counts as a converted value and when to stop instead of
--- writing, on behalf of both Lua drivers, so the fail-closed rules are pinned
--- here once rather than only through each driver's database wrapper.
--- ==============================================================================

local M = {}

local VaultCipher = require("tests.lua.core.vault_cipher_double")

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Runner = require("metrics.engine.privacy.text_migration_runner")
	local Plan = require("metrics.engine.privacy.text_migration_core")
	local TextCrypto = require("metrics.engine.privacy.text_crypto")
	local VaultCodec = require("metrics.engine.privacy.vault_codec")

	local IV = string.rep("a", TextCrypto.IV_HEX_LENGTH or 32)
	local DEVICE = "local-device"

	local function envelope(plain)
		return TextCrypto.wrap(IV, "wrapped:" .. plain)
	end

	local function cipher(options) return VaultCipher.new(envelope, options) end

	--- A logger recording the level of every line.
	local function logger()
		local lines = {}
		local function level(name)
			return function(_, fmt, ...) lines[#lines + 1] = { level = name, text = string.format(fmt, ...) } end
		end
		return { lines = lines, error = level("error"), warn = level("warn"), info = level("info"),
			start = level("start"), success = level("success") }
	end

	--- An in-memory events_typing table behind the runner's backend port.
	local function backend(rows, options)
		options = options or {}
		local store = { rows = rows, applied = {}, cursor = options.cursor, order = {}, sets = {} }
		store.port = {
			available = function() return options.available ~= false end,
			-- The rows are the typed ones unless options.others names another table's
			count = function(_, name) return #(name == Plan.TABLE and rows or (options.others or {})[name] or {}) end,
			get_cursor = function() return store.cursor end,
			clear_rich_text = function(device)
				store.clears = (store.clears or 0) + 1
				store.cleared_device = device
				return options.clear_fails ~= true
			end,
			-- Both real backends acknowledge committed cursor writes explicitly.
			set_cursor = function(value)
				store.order[#store.order + 1] = "cursor"
				store.cursor = value
				store.sets[#store.sets + 1] = value
				return true
			end,
			fetch = function(_, after, limit, name)
				if options.fetch_fails then return nil end
				local out = {}
				for _, row in ipairs(name == Plan.TABLE and rows or (options.others or {})[name] or {}) do
					if row.id > after and #out < limit then out[#out + 1] = row end
				end
				return out
			end,
			apply = function(_, updates, name)
				store.order[#store.order + 1] = "apply"
				if options.apply_fails then return false end
				for _, update in ipairs(updates) do
					store.applied[#store.applied + 1] = update
					for _, row in ipairs(name == Plan.TABLE and rows or (options.others or {})[name] or {}) do
						if row.id == update.id then
							for _, assignment in ipairs(update.assignments) do row.values[assignment.name] = assignment.value end
						end
					end
				end
				return true
			end,
		}
		return store
	end

	local function new_runner(store, cipher_double)
		local log = logger()
		local runner = Runner.new({ logger = log, log_tag = "TEST", cipher = cipher_double or cipher(), backend = store.port })
		return runner, log
	end

	--- Pumps until the pass ends, with a bound so a broken runner cannot hang.
	local function drain(runner)
		local pumps = 0
		while runner.pump() do
			pumps = pumps + 1
			assert(pumps < 50, "the pass never finished")
		end
		return pumps
	end

	local function plain_rows(count)
		local rows = {}
		for id = 1, count do rows[id] = { id = id, values = { text = "t" .. id, events_json = "[" .. id .. "]" } } end
		return rows
	end

	helpers.describe("typed-text migration runner (text-migration-runner-contract)", function()
		helpers.it("(text-migration-runner-contract) refuses rounded row identifiers and never updates or advances the batch", function()
			local original = "9007199254740993"
			helpers.assert_nil(Plan.exact_id(original))
			helpers.assert_nil(Plan.parse_hex_row(original .. "|61|5B5D"))
			helpers.assert_nil(Plan.iv_event_id(original, "text"))
			helpers.assert_nil(Plan.update_row_sql(DEVICE, original, {{ name = "text", value = "wrong" }}))
			helpers.assert_nil(Plan.update_statements(DEVICE, {{ id = original, assignments = {{ name = "text", value = "wrong" }} }}))
			local store = backend(plain_rows(1))
			store.port.fetch = function() return { { id = 9007199254740992, values = { text = "wrong", events_json = "[]" } } } end
			local runner = new_runner(store)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(runner.pump(), false)
			helpers.assert_eq(#store.applied, 0)
			helpers.assert_eq(store.cursor, "vault:0")
		end)

		helpers.it("(text-migration-runner-contract) does not report old converted rows when the next start has a corrupt cursor", function()
			local store = backend(plain_rows(1))
			local runner, log = new_runner(store)
			helpers.assert_true(runner.start(DEVICE))
			runner.pump()
			helpers.assert_eq(runner.get_progress().converted, 1)
			store.cursor = "vault:9.007199254741e+15"
			helpers.assert_eq(runner.start(DEVICE), false)
			helpers.assert_eq(runner.get_progress().converted, 0)
			helpers.assert_eq(runner.get_progress().scanned, 0)
			helpers.assert_contains(log.lines[#log.lines].text, "after 0 row(s)")
		end)

		helpers.it("(text-migration-runner-contract) preserves exact maximum cursor text and refuses corrupt durable cursors", function()
			local maximum = "9007199254740991"
			helpers.assert_eq(Plan.exact_id(maximum), 9007199254740991)
			helpers.assert_eq(Plan.iv_event_id(maximum, "text"), maximum)
			helpers.assert_eq(Plan.iv_event_id("100000000000001", "events_json"), "100000000000001j")
			helpers.assert_true(Plan.iv_event_id(100000000000000, "text") ~= Plan.iv_event_id(100000000000001, "text"), "adjacent exact ids must not share an IV input")
			helpers.assert_contains(Plan.update_row_sql(DEVICE, maximum, {{ name = "text", value = "x" }}), "id = " .. maximum)
			local store = backend({}, { cursor = "vault:" .. maximum })
			local runner = new_runner(store)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(store.cursor, "vault:" .. maximum)
			runner.pump()
			helpers.assert_eq(store.sets[1], "vault:" .. maximum)
			for _, cursor in ipairs({ "vault:9007199254740992", "vault:9.007199254741e+15", "vault:not-a-number" }) do
				local bad = backend({}, { cursor = cursor })
				local other = new_runner(bad)
				helpers.assert_eq(other.start(DEVICE), false)
				helpers.assert_eq(bad.cursor, cursor)
				helpers.assert_eq(#bad.order, 0)
			end
		end)

		helpers.it("(text-migration-runner-contract) is built only from a complete set of ports", function()
			local store = backend({})
			helpers.assert_nil(Runner.new(nil))
			helpers.assert_nil(Runner.new({ log_tag = "T", cipher = cipher(), backend = store.port }))
			helpers.assert_nil(Runner.new({ logger = logger(), cipher = cipher(), backend = store.port }))
			helpers.assert_nil(Runner.new({ logger = logger(), log_tag = "T", backend = store.port }))
			helpers.assert_nil(Runner.new({ logger = logger(), log_tag = "T", cipher = cipher() }))
		end)

		helpers.it("(text-migration-runner-contract) refuses to start for no device or no database", function()
			local runner, log = new_runner(backend(plain_rows(1)))
			helpers.assert_eq(runner.start(""), false)
			helpers.assert_eq(runner.start(nil), false, "a pass over every device's rows is never allowed")
			helpers.assert_eq(runner.is_running(), false)
			helpers.assert_eq(log.lines[1].level, "error")
			local closed, closed_log = new_runner(backend(plain_rows(1), { available = false }))
			helpers.assert_eq(closed.start(DEVICE), false)
			helpers.assert_eq(closed_log.lines[1].level, "warn")
			helpers.assert_eq(closed.is_running(), false)
		end)

		helpers.it("(text-migration-runner-contract) seals every column of every row and only then advances the cursor", function()
			local rows = plain_rows(3)
			local store = backend(rows)
			local runner = new_runner(store)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(drain(runner), 3, "a short first batch goes on with the next table at once")
			helpers.assert_eq(runner.is_running(), false)
			for _, row in ipairs(rows) do
				helpers.assert_true(VaultCodec.is_envelope(row.values.text))
				helpers.assert_true(VaultCodec.is_envelope(row.values.events_json))
			end
			helpers.assert_eq(store.order, { "cursor", "apply", "cursor", "cursor", "cursor", "cursor", "cursor" },
				"initial durable intent precedes work; only committed batches advance progress")
			helpers.assert_eq(store.clears, 1, "the formatted copy is cleared once per pass")
			helpers.assert_eq(store.cleared_device, DEVICE, "only the local device's formatted copy is cleared")
			helpers.assert_eq(store.sets, { "vault:0", "vault:3", "vault:events_hotstring:0", "vault:events_roi:0",
				"vault:events_llm:0", "vault:finished:3:0:0:0" }, "each table is read to its end")
			local progress = runner.get_progress()
			helpers.assert_eq(progress.converted, 3)
			helpers.assert_eq(progress.scanned, 3)
			helpers.assert_eq(progress.running, false)
		end)

		helpers.it("(text-migration-runner-contract) refuses a pass whose formatted copy stays in clear", function()
			local store = backend(plain_rows(2), { clear_fails = true })
			local runner, log = new_runner(store)
			helpers.assert_eq(runner.start(DEVICE), false)
			helpers.assert_eq(runner.is_running(), false)
			helpers.assert_eq(store.clears, 1)
			helpers.assert_eq(store.order, {}, "no cursor and no row rewrite after a refused clear")
			helpers.assert_eq(log.lines[#log.lines].level, "error")

			local sql = Plan.clear_rich_text_sql("it's")
			helpers.assert_eq(sql, "UPDATE events_typing SET rich_text = NULL WHERE device_id = 'it''s' "
				.. "AND rich_text IS NOT NULL;")
		end)

		helpers.it("(text-migration-runner-contract) walks full batches before the short one and keeps the pass in flight between them", function()
			local rows = plain_rows(Plan.DEFAULT_BATCH_SIZE + 1)
			local store = backend(rows)
			local runner = new_runner(store)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(runner.pump(), true, "a full batch means more rows may follow")
			helpers.assert_eq(store.cursor, "vault:" .. Plan.DEFAULT_BATCH_SIZE)
			helpers.assert_eq(runner.is_running(), true)
			drain(runner)
			helpers.assert_eq(runner.get_progress().converted, Plan.DEFAULT_BATCH_SIZE + 1)
		end)

		helpers.it("(text-migration-runner-contract) skips values already in the target state so a restart converges", function()
			local double = cipher()
			local rows = { { id = 1, values = { text = double.seal("a"), events_json = "[1]" } } }
			local runner = new_runner(backend(rows), double)
			helpers.assert_true(runner.start(DEVICE)); drain(runner)
			helpers.assert_eq(double.sealed, 1, "only the clear column is sealed")
			helpers.assert_eq(rows[1].values.text, double.seal("a"), "an envelope is never wrapped twice")
		end)

		helpers.it("(text-migration-runner-contract) replaces nothing when the cipher hands the text back", function()
			local rows = plain_rows(2)
			local store = backend(rows)
			local runner, log = new_runner(store, cipher({ refuses = true }))
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(runner.pump(), false)
			helpers.assert_eq(store.order, { "cursor" }, "only initial intent is durable; refused conversion cannot advance it")
			helpers.assert_eq(store.cursor, "vault:0")
			helpers.assert_eq(rows[1].values.text, "t1")
			helpers.assert_eq(runner.is_running(), false)
			helpers.assert_eq(log.lines[#log.lines].level, "error")
		end)

		helpers.it("(text-migration-runner-contract) stops without moving the cursor when a batch cannot be read or written", function()
			local failing_write = backend(plain_rows(2), { apply_fails = true })
			local runner = new_runner(failing_write)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(runner.pump(), false)
			helpers.assert_eq(failing_write.order, { "cursor", "apply" }, "an unwritten batch cannot advance the initial intent")
			helpers.assert_eq(failing_write.cursor, "vault:0")
			helpers.assert_eq(runner.is_running(), false)
			local failing_read = backend(plain_rows(2), { fetch_fails = true })
			runner = new_runner(failing_read)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(runner.pump(), false)
			helpers.assert_eq(failing_read.order, { "cursor" })
			helpers.assert_eq(failing_read.cursor, "vault:0")
		end)

		helpers.it("(text-migration-runner-contract) (vault-update) goes on after its own cursor and ignores an older version's", function()
			local store = backend(plain_rows(5), { cursor = "vault:3" })
			local runner = new_runner(store)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(runner.get_progress().cursor, 3)
			runner.pump()
			helpers.assert_eq(store.applied[1].id, 4, "rows at or below the cursor are not reread")
			local other = backend(plain_rows(5), { cursor = "decrypt:3" })
			runner = new_runner(other)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(runner.get_progress().cursor, 0, "an older pass's cursor says nothing here")
		end)

		helpers.it("(text-migration-runner-contract) is a pause when cancelled, never a revert", function()
			local rows = plain_rows(Plan.DEFAULT_BATCH_SIZE + 1)
			local store = backend(rows)
			local runner = new_runner(store)
			helpers.assert_true(runner.start(DEVICE))
			runner.pump()
			runner.cancel()
			helpers.assert_eq(runner.is_running(), false)
			helpers.assert_eq(runner.pump(), false, "a cancelled pass does no more work")
			helpers.assert_true(VaultCodec.is_envelope(rows[1].values.text), "converted rows stay converted")
			helpers.assert_eq(store.cursor, "vault:" .. Plan.DEFAULT_BATCH_SIZE, "the cursor lets a later call resume")
			runner.cancel()
		end)

			helpers.it("(vault-migration) seals clear and version 1 values and leaves sealed ones alone", function()
			local double = cipher()
			local store = backend({
				{ id = 1, values = { text = "clear", events_json = "[1]" } },
				{ id = 2, values = { text = envelope("old"), events_json = envelope("[2]") } },
				{ id = 3, values = { text = double.seal("new"), events_json = double.seal("[3]") } },
			})
			local runner = new_runner(store, double)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(store.clears, 1, "the formatted copy is cleared")
			drain(runner)
			for id, text in ipairs({ "clear", "old", "new" }) do
				helpers.assert_eq(store.rows[id].values.text, double.seal(text))
				helpers.assert_eq(store.rows[id].values.events_json, double.seal("[" .. id .. "]"))
			end
			helpers.assert_eq(#store.applied, 2, "the sealed row is not written again")
			helpers.assert_eq(store.cursor, "vault:finished:3:0:0:0", "every table was read to its end")
			helpers.assert_eq(runner.get_progress().completed, true)
			helpers.assert_true(runner.start(DEVICE))
			drain(runner)
			helpers.assert_eq(double.sealed, 4, "a second pass seals nothing")
		end)

		helpers.it("(vault-migration) seals the hotstrings, candidates and predictions too, each from its first row", function()
			local others = {
				events_hotstring = { { id = 2, values = { trigger = "btw", replacement = "by the way" } } },
				events_roi = { { id = 1, values = { meta_json = '{"word":"clear"}' } } },
				events_llm = { { id = 9, values = { context = "clear", prediction = "" } } },
			}
			local double = cipher()
			local store = backend({ { id = 7, values = { text = "clear", events_json = "" } } }, { others = others })
			local runner = new_runner(store, double)
			helpers.assert_true(runner.start(DEVICE))
			helpers.assert_eq(runner.get_progress().total, 4)
			drain(runner)
			helpers.assert_eq(others.events_hotstring[1].values.trigger, double.seal("btw"), "a lower id than the typed rows'")
			helpers.assert_eq(others.events_hotstring[1].values.replacement, double.seal("by the way"))
			helpers.assert_eq(others.events_roi[1].values.meta_json, double.seal('{"word":"clear"}'))
			helpers.assert_eq(others.events_llm[1].values.context, double.seal("clear"))
			helpers.assert_eq(store.cursor, "vault:finished:7:2:1:9")
		end)

		helpers.it("(vault-migration) resumes in the table where it stopped", function()
			local others = { events_hotstring = { { id = 1, values = { trigger = "a", replacement = "b" } },
				{ id = 2, values = { trigger = "c", replacement = "d" } } } }
			local double = cipher()
			local store = backend({ { id = 5, values = { text = "clear", events_json = "" } } },
				{ others = others, cursor = "vault:events_hotstring:1" })
			local runner = new_runner(store, double)
			helpers.assert_true(runner.start(DEVICE))
			drain(runner)
			helpers.assert_eq(store.rows[1].values.text, "clear", "an earlier table is not read again")
			helpers.assert_eq(others.events_hotstring[1].values.trigger, "a")
			helpers.assert_eq(others.events_hotstring[2].values.trigger, double.seal("c"))
			for _, cursor in ipairs({ "vault:devices:1", "vault:events_roi:", "vault:events_roi:1:2", "vault:finished:1:2:3", "vault:finished:1:2:3:x" }) do
				runner = new_runner(backend({}, { cursor = cursor }), double)
				helpers.assert_eq(runner.start(DEVICE), false, cursor)
			end
		end)

		helpers.it("(vault-always) a finished pass goes on after its last row in every table", function()
			local others = { events_hotstring = { { id = 1, values = { trigger = "a", replacement = "b" } } } }
			local double = cipher()
			local rows = { { id = 2, values = { text = "one", events_json = "" } } }
			local store = backend(rows, { others = others })
			local runner = new_runner(store, double)
			runner.start(DEVICE)
			drain(runner)
			-- The vault was closed for a while: both tables got a row in clear
			rows[2] = { id = 3, values = { text = "two", events_json = "" } }
			others.events_hotstring[2] = { id = 4, values = { trigger = "c", replacement = "d" } }
			local before = double.sealed
			runner = new_runner(store, double)
			helpers.assert_true(runner.start(DEVICE))
			drain(runner)
			helpers.assert_eq(rows[2].values.text, double.seal("two"), "an earlier table than the last one")
			helpers.assert_eq(others.events_hotstring[2].values.trigger, double.seal("c"))
			helpers.assert_eq(double.sealed - before, 3, "the rows of the first pass are not read again")
			helpers.assert_eq(store.cursor, "vault:finished:3:4:0:0")
		end)

		helpers.it("(vault-migration) keeps a version 1 value this machine cannot open and goes on", function()
			local foreign = envelope("!foreign")
			local store = backend({
				{ id = 1, values = { text = foreign, events_json = "[1]" } },
				{ id = 2, values = { text = "clear", events_json = "[2]" } },
			})
			local double = cipher()
			local runner, log = new_runner(store, double)
			runner.start(DEVICE)
			drain(runner)
			helpers.assert_eq(store.rows[1].values.text, foreign, "the row is not lost")
			helpers.assert_eq(store.rows[1].values.events_json, double.seal("[1]"))
			helpers.assert_eq(store.rows[2].values.text, double.seal("clear"), "later rows are not left in clear")
			helpers.assert_eq(runner.get_progress().kept, 1)
			helpers.assert_eq(log.lines[#log.lines].level, "warn")
		end)

		helpers.it("(vault-migration) replaces nothing it cannot prove", function()
			for name, options in pairs({ garbled = { garbled = true }, version_1 = { version_1 = true },
				no_key = { no_legacy_key = true } }) do
				local old = name == "no_key" and envelope("old") or "clear"
				local store = backend({ { id = 1, values = { text = old, events_json = "" } } })
				local runner = new_runner(store, cipher(options))
				runner.start(DEVICE)
				helpers.assert_eq(runner.pump(), false, name)
				helpers.assert_eq(store.rows[1].values.text, old, name)
				helpers.assert_eq(store.cursor, "vault:0", name)
				helpers.assert_eq(runner.get_progress().completed, false, name)
			end
		end)

		helpers.it("(vault-migration) cuts a batch at its time budget without skipping a row", function()
			local store, now = backend(plain_rows(7)), 0
			local double = cipher()
			local seal = double.encrypt
			double.encrypt = function(...) now = now + 5 return seal(...) end
			local runner = Runner.new({ logger = logger(), log_tag = "TEST", cipher = double, backend = store.port,
				slice = { now_ms = function() return now end, budget_ms = 20 } })
			runner.start(DEVICE)
			helpers.assert_true(runner.pump())
			helpers.assert_eq(store.cursor, "vault:2", "two rows of two values spend the budget")
			drain(runner)
			for id, row in ipairs(store.rows) do helpers.assert_eq(row.values.text, double.seal("t" .. id)) end
		end)
	end)
end

return M
