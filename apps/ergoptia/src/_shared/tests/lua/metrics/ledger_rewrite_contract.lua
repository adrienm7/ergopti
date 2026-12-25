--- _shared/tests/lua/metrics/ledger_rewrite_contract.lua

--- ==============================================================================
--- MODULE: Ledger Rewrite Contract
--- DESCRIPTION:
--- Drives the shared ledger rewrite over an in-memory ledger on both Lua
--- drivers: clear and version 1 values of this device are sealed, every other
--- byte is kept, a stop at any step resumes without losing or repeating a
--- statement, rows appended during the copy are in the result, and a stage that
--- lost or changed one byte never replaces the ledger.
--- ==============================================================================

local M = {}

local DEVICE = "local-device"

-- Set by register().
local helpers, Rewrite, Literal, TextCrypto, Vault

local function hex(text) return (text:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end
local function unhex(text) return (text:gsub("%x%x", function(p) return string.char(tonumber(p, 16)) end)) end
local function sealed(text) return Vault.MARKER .. ":" .. hex(text) end
local function version_1(text) return TextCrypto.wrap(("a"):rep(32), hex(text)) end

--- A reversible cipher over both versions; "foreign" does not open.
local function cipher()
	return {
		legacy_available = function() return true end,
		encrypt = function(_, _, value) return sealed(value) end,
		decrypt = function(value)
			if Vault.is_envelope(value) then return unhex(value:sub(#Vault.MARKER + 2)) end
			local _, payload = TextCrypto.unwrap(value)
			local text = payload and unhex(payload) or value
			return text == "foreign" and "" or text
		end,
	}
end

local function quote(text) return text == nil and "NULL" or "'" .. Literal.escape(text) .. "'" end

local function row(id, text, json, device, rich)
	return string.format("INSERT OR IGNORE INTO events_typing (device_id, id, app, text, rich_text, events_json, wpm)\n"
		.. "VALUES (%s, %d, 'it''s (a) app; --', %s, %s, %s, 1.5);\n",
		quote(device or DEVICE), id, quote(text), quote(rich), quote(json))
end

--- An in-memory ledger and its stage behind the file ports.
local function disk(text)
	local store = { ledger = text, stage = "", waits = 0, discarded = 0, writes = 0 }
	store.files = {
		read = function(offset, count) return store.ledger:sub(offset + 1, offset + count) end,
		write = function(offset, bytes)
			if store.write_refused then return false end
			assert(offset <= #store.stage, "a hole in the stage")
			store.writes = store.writes + 1
			store.stage = store.stage:sub(1, offset) .. bytes .. store.stage:sub(offset + #bytes + 1)
			return true
		end,
		read_stage = function(offset, count) return store.stage:sub(offset + 1, offset + count) end,
		publish = function(source_size, stage_size)
			if store.waits > 0 then store.waits = store.waits - 1 return "wait" end
			if #store.ledger ~= source_size then return "wait" end
			if #store.stage ~= stage_size then return nil, "stage size" end
			store.ledger, store.published = store.stage, true
			return "done"
		end,
		discard = function() store.discarded = store.discarded + 1 end,
	}
	return store
end

--- Runs a rewrite to its end; every `restart_every` steps a new process
--- resumes from the persisted state, as long as the copy moved since the last
--- one: the final check is never persisted, so it needs one session to itself.
local function run(store, options)
	options = options or {}
	local now, state, steps, copied = 0, nil, 0, nil
	local function start()
		return Rewrite.new({ device_id = DEVICE, cipher = options.cipher or cipher(), files = store.files, state = state,
			convert = options.convert,
			now_ms = function() now = now + 1 return now end, budget_ms = options.budget_ms or 1000000 })
	end
	local rewrite = start()
	while true do
		steps = steps + 1
		assert(steps < 5000, "the rewrite never ended")
		local status, reason = rewrite.step()
		if status ~= "more" then return status, reason, rewrite.state(), steps end
		if options.on_step then options.on_step(steps) end
		state = rewrite.state()
		if options.restart_every and steps % options.restart_every == 0 and state.source ~= copied then
			copied, rewrite = state.source, start()
		end
	end
end

local HEADER = "-- it's the ledger; of one device\nPRAGMA foreign_keys=OFF;\n"
local BATCH = "\n-- === ingest batch 2026-01-01 (offset 0 -> 9, 1 rows) ===\nBEGIN TRANSACTION;\n"
local END = "COMMIT;\n-- === day rollover 2026-01-01 -> 2026-01-02 ===\n"

--- What a rewrite converts.
local function conversion_cases()
	helpers.it("(ledger-rewrite) reads back every literal the encoder writes and nothing else", function()
		for _, text in ipairs({ "", "plain", "it's", "''", "a\0b", "\r\n", "\0", "'\r'\0'", "||char(0)||", "é — 'x'" }) do
			helpers.assert_eq(Literal.decode("'" .. Literal.escape(text) .. "'"), text)
		end
		for _, literal in ipairs({ "NULL", "'a", "'a'b", "'a'||char(65)||'b'", "'a'||x||'b'", "char(0)", "" }) do
			helpers.assert_nil(Literal.decode(literal), literal)
		end
	end)

	helpers.it("(ledger-rewrite) seals this device's text and keeps every other byte", function()
		local tricky = "l'été; -- (x), 'y'\r\n\0fin"
		local other = "INSERT OR IGNORE INTO events_shortcut (device_id, id, app, key) VALUES ('" .. DEVICE .. "', 9, 'a;b', 'c');\n"
		local store = disk(HEADER .. BATCH .. row(1, tricky, "[1]", nil, "rich") .. row(2, version_1("old"), "")
			.. row(3, sealed("new"), sealed("[3]")) .. row(4, "theirs", "[4]", "other-device") .. other .. END)
		local status, reason, state = run(store)
		helpers.assert_eq(status, "done", reason)
		helpers.assert_eq(store.ledger, HEADER .. BATCH .. row(1, sealed(tricky), sealed("[1]")) .. row(2, sealed("old"), "")
			.. row(3, sealed("new"), sealed("[3]")) .. row(4, "theirs", "[4]", "other-device") .. other .. END)
		helpers.assert_eq(state.changed, 4)
	end)

	helpers.it("(ledger-rewrite) resumes from every stop and takes the rows appended meanwhile", function()
		local parts, expected = { HEADER }, { HEADER }
		for id = 1, 60 do
			local text = ("texte " .. id .. " "):rep(id * 7)
			parts[#parts + 1], expected[#expected + 1] = row(id, text, "[]"), row(id, sealed(text), sealed("[]"))
		end
		local store = disk(table.concat(parts))
		local late = 0
		store.waits = 2
		local status, reason, _, steps = run(store, { budget_ms = 3, restart_every = 1, on_step = function()
			if late < 5 then
				late = late + 1
				store.ledger = store.ledger .. row(100 + late, sealed("late" .. late), sealed("[]"))
				expected[#expected + 1] = row(100 + late, sealed("late" .. late), sealed("[]"))
			end
		end })
		helpers.assert_eq(status, "done", reason)
		helpers.assert_true(steps > 10, "the copy was cut into steps")
		helpers.assert_eq(store.ledger, table.concat(expected))
	end)

	helpers.it("(ledger-rewrite) keeps a version 1 value of another machine and counts it", function()
		local store = disk(row(1, version_1("foreign"), "[1]"))
		local status, _, state = run(store)
		helpers.assert_eq(status, "done")
		helpers.assert_eq(store.ledger, row(1, version_1("foreign"), sealed("[1]")))
		helpers.assert_eq(state.kept, 1)
	end)
end

--- A ledger with every kind of statement and trailing comments.
local function mixed_ledger()
	return HEADER .. BATCH .. row(1, "l'été; --", "[1]", nil, "rich")
		.. row(2, "deux", "") .. row(3, "theirs", "[4]", "other-device") .. row(4, sealed("new"), sealed("[3]")) .. END
end

--- What stands between the finished stage and the ledger's place.
local function read_back_cases()
	local clear = mixed_ledger()

	helpers.it("(ledger-rewrite) never replaces the ledger by a stage that lost or changed a byte", function()
		local whole = disk(clear)
		helpers.assert_eq((run(whole)), "done")
		for at = 1, #whole.ledger do
			local store = disk(clear)
			local write = store.files.write
			store.files.write = function(offset, bytes)
				local written = write(offset, bytes)
				-- The disk lost the byte after the write was read back
				if #store.stage >= at then
					store.stage = store.stage:sub(1, at - 1) .. "\1" .. store.stage:sub(at + 1)
				end
				return written
			end
			helpers.assert_eq((run(store)), "failed", "byte " .. at)
			helpers.assert_eq(store.ledger, clear, "byte " .. at)
		end
	end)

	helpers.it("(ledger-rewrite) refuses a valid envelope that opens to another text", function()
		local store = disk(clear)
		local write = store.files.write
		store.files.write = function(offset, bytes)
			return write(offset, (bytes:gsub(hex("deux"), hex("dieu"))))
		end
		helpers.assert_eq((run(store)), "failed")
		helpers.assert_eq(store.ledger, clear)
	end)

	helpers.it("(ledger-rewrite) holds the whole old or the whole new ledger, cut after any step", function()
		local expected = disk(clear)
		helpers.assert_eq((run(expected)), "done")
		local _, _, _, steps = run(disk(clear), { budget_ms = 1 })
		helpers.assert_true(steps > 5, "the copy and its check are cut into steps")
		for cut = 1, steps do
			local store = disk(clear)
			local now, state = 0, nil
			local function start()
				return Rewrite.new({ device_id = DEVICE, cipher = cipher(), files = store.files, state = state,
					now_ms = function() now = now + 1 return now end, budget_ms = 1 })
			end
			local rewrite, status = start(), "more"
			for step = 1, 1000 do
				-- The state on disk may be one step late
				if step == cut + 1 then rewrite = start() end
				state = step < cut and rewrite.state() or state
				status = rewrite.step()
				if status ~= "more" then break end
				helpers.assert_eq(store.ledger, clear, "cut " .. cut)
			end
			helpers.assert_eq(status, "done", "cut " .. cut)
			helpers.assert_eq(store.ledger, expected.ledger, "cut " .. cut)
		end
	end)

	helpers.it("(ledger-rewrite) leaves a finished stage alone while its flush runs", function()
		local store = disk(clear)
		store.waits = 3
		local writes = {}
		helpers.assert_eq((run(store, { on_step = function() writes[#writes + 1] = store.writes end })), "done")
		helpers.assert_eq(writes[1], writes[3], "a write would undo the flush")
	end)
end

--- One stored event of the system table.
local function event(id, action, metadata, device)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json)\n"
		.. "VALUES (%s, %d, '2026-01-01 08:00:00.000', '2026-01-01', %s, %s);\n",
		quote(device or DEVICE), id, quote(action), quote(metadata))
end

--- The other conversion: readable Wi-Fi names to their hash.
local function network_name_cases()
	local NetworkName = require("metrics.engine.privacy.network_name")
	local function hash(name) return "hash" .. hex(name) end

	helpers.it("(network-names) replaces each stored Wi-Fi name and nothing else", function()
		local name = "L'hôpital; \"salle\" 2"
		local stored = '{"ssid":' .. require("core.text.engine.json").quote(name) .. "}"
		local function ledger(first, second, theirs)
			return HEADER .. BATCH .. event(1, "wifi_change", first) .. event(2, "wifi_change", second)
				.. event(3, "wifi_change", theirs, "other-device") .. event(4, "space_change", '{"space_id":5}')
				.. event(5, "wifi_change", '{"ssid_hash":"known"}') .. event(6, "lock", nil)
				.. event(7, "other", '{"ssid":"kept"}') .. row(8, '{"ssid":"typed"}', '["ssid"]') .. END
		end
		local store = disk(ledger(stored, '{"ssid":"Disconnected"}', '{"ssid":"Bureau"}'))
		local convert = NetworkName.statement_converter(hash)
		local status, reason, state = run(store, { convert = convert, budget_ms = 1, restart_every = 1 })
		helpers.assert_eq(status, "done", reason)
		helpers.assert_eq(store.ledger, ledger('{"ssid_hash":"' .. hash(name) .. '"}', "{}",
			'{"ssid_hash":"' .. hash("Bureau") .. '"}'))
		helpers.assert_eq(state.changed, 3)
		store.published = nil
		helpers.assert_eq((run(store, { convert = convert })), "done")
		helpers.assert_nil(store.published, "a clean ledger stays the file it is")
	end)

	helpers.it("(network-names) leaves the ledger as it is when a name cannot be replaced, and names none", function()
		for label, case in pairs({
			hash = { event(1, "wifi_change", '{"ssid":"Bureau"}'), function() return "" end },
			fields = { event(1, "wifi_change", '{"ssid":"Bureau"'), hash },
		}) do
			local store = disk(HEADER .. case[1])
			local status, reason = run(store, { convert = NetworkName.statement_converter(case[2]) })
			helpers.assert_eq(status, "failed", label)
			helpers.assert_eq(store.ledger, HEADER .. case[1], label)
			helpers.assert_nil(reason:find("Bureau", 1, true), "the reason is logged")
		end
	end)
end

--- What it leaves alone or refuses.
local function refusal_cases()
	helpers.it("(ledger-rewrite) replaces nothing when there is nothing to seal", function()
		local text = HEADER .. row(1, sealed("a"), sealed("[]")) .. END
		local store = disk(text)
		helpers.assert_eq((run(store)), "done")
		helpers.assert_nil(store.published)
		helpers.assert_eq(store.discarded, 1)
	end)

	helpers.it("(ledger-rewrite) stops on a row it cannot read or seal, the ledger untouched", function()
		local cases = {
			cut = row(1, "clear", "[]"):sub(1, -8),
			update = "UPDATE events_typing SET text = 'clear' WHERE id = 1;\n",
			replace = "INSERT OR REPLACE INTO events_typing (device_id, id, text) VALUES ('" .. DEVICE .. "', 1, 'clear');\n",
			expression = "INSERT OR IGNORE INTO events_typing (device_id, id, text) VALUES ('" .. DEVICE .. "', 1, upper('x'));\n",
			columns = "INSERT OR IGNORE INTO events_typing (device_id, id, text) VALUES ('" .. DEVICE .. "', 1);\n",
		}
		for name, text in pairs(cases) do
			local store = disk(HEADER .. text)
			helpers.assert_eq((run(store)), "failed", name)
			helpers.assert_eq(store.ledger, HEADER .. text, name)
		end
		local refusing = cipher()
		refusing.encrypt = function(_, _, value) return value end
		local store = disk(row(1, "clear", "[]"))
		helpers.assert_eq((run(store, { cipher = refusing })), "failed", "an unsealed value is never accepted")
		store.write_refused = true
		helpers.assert_eq((run(store)), "failed", "a refused stage write")
		helpers.assert_eq(store.ledger, row(1, "clear", "[]"))
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	Rewrite = require("metrics.engine.journal.ledger_rewrite")
	Literal = require("core.fs.engine.sqlite.literal")
	TextCrypto = require("metrics.engine.privacy.text_crypto")
	Vault = require("metrics.engine.privacy.vault_codec")
	helpers.describe("metrics ledger rewrite (ledger-rewrite)", function()
		conversion_cases()
		refusal_cases()
		read_back_cases()
		network_name_cases()
	end)
end

return M
