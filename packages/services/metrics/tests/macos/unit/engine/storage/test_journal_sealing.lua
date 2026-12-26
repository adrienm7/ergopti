--- tests/unit/metrics/engine/storage/test_journal_sealing.lua

--- ==============================================================================
--- MODULE: Journal Sealing Regression Tests
--- DESCRIPTION:
--- The vault sealed the SQLite text columns but every typing row went to
--- today.log in clear, where the typed text and per-key events stayed readable
--- until the day's rollover (audit WM-002, shared by macOS). These
--- cases append through the real Rotation into a real file, scan its bytes, then
--- read it back through the real tail reader.
---
--- The cipher is a reversible stand-in with the shared envelope format: the
--- property under test is which bytes reach the journal, not AES itself, which
--- test_text_cipher covers.
--- ==============================================================================

local helpers = require("tests.helpers")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")

local SLOTS = { "metrics.engine.journal.rotation", "metrics.engine.journal.set_aside", "metrics.engine.privacy.text_cipher", "core.logger.engine.logger", "hs.fs", "hs.json", "hs.sqlite3", "hs.timer" }

--- A reversible stand-in cipher with the shared envelope format.
--- @return table cipher With controllable `vault` and `unreadable` flags.
local function fake_cipher()
	local cipher = { vault = true, unreadable = false, ivs = {} }
	function cipher.is_enabled() return cipher.vault end
	function cipher.is_waiting() return false end
	function cipher.is_sealing() return cipher.vault end
	function cipher.vault_state() return cipher.vault and "unlocked" or "absent" end
	function cipher.encrypt(_, event_id, plaintext)
		if not cipher.vault then return plaintext end
		cipher.ivs[#cipher.ivs + 1] = event_id
		return VaultCodec.MARKER .. ":" .. cipher.hex(plaintext)
	end
	function cipher.hex(plaintext)
		return (plaintext:gsub(".", function(c) return string.format("%02x", c:byte() ~ 0x5a) end))
	end
	function cipher.decrypt(value)
		local _, payload = TextCrypto.unwrap(value)
		if VaultCodec.is_envelope(value) then payload = value:sub(#VaultCodec.MARKER + 2) end
		if not payload then return value end
		if cipher.unreadable then return "" end
		return (payload:gsub("%x%x", function(h) return string.char(tonumber(h, 16) ~ 0x5a) end))
	end
	return cipher
end

--- Loads a fresh Rotation on a fresh journal file with the stand-in cipher.
--- @return table fixture { rotation, cipher, path, disk(), restore() }
local function load_fixture()
	local saved = {}
	for _, name in ipairs(SLOTS) do saved[name] = package.loaded[name] end
	local cipher = fake_cipher()
	package.loaded["metrics.engine.journal.rotation"] = nil
	package.loaded["metrics.engine.privacy.text_cipher"] = cipher
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	local hs_stub = _G.hs or require("tests.stubs.hs")
	for _, name in ipairs({ "fs", "json", "sqlite3", "timer" }) do
		package.loaded["hs." .. name] = hs_stub[name]
	end
	local path = string.format("%s/ergopti_journal_sealing_%d_%d.log",
		helpers.temp_dir(), os.time(), math.random(1, 1e9))
	os.remove(path)
	local rotation = require("metrics.engine.journal.rotation")
	rotation.init({ paths = { today_log_path = path }, state = {}, recovery_turn_bytes = 65536 })
	return {
		rotation = rotation, cipher = cipher, path = path,
		disk = function()
			local fh = io.open(path, "rb")
			if not fh then return "" end
			local bytes = fh:read("a")
			fh:close()
			return bytes
		end,
		aside = function()
			local fh = io.open(path .. ".sealed", "rb")
			if not fh then return "" end
			local bytes = fh:read("a")
			fh:close()
			return bytes
		end,
		restore = function()
			os.remove(path)
			os.remove(path .. ".sealed")
			for _, name in ipairs(SLOTS) do package.loaded[name] = saved[name] end
		end,
	}
end

local function with_fixture(body)
	local fixture = load_fixture()
	local ok, err = xpcall(body, debug.traceback, fixture)
	fixture.restore()
	if not ok then error(err, 0) end
end

local function typing_entry()
	return { type = "typing", timestamp = "2026-11-06 10:00:00", app = "Editor",
		text = "zq-sealed-marker", rich_text = "zq-sealed-marker",
		events = { { "z", 120, { k = "zq-per-key" } } }, mouse_clicks = 0 }
end





-- ===================================
-- ===================================
-- ======= 1/ Sealed Journal =========
-- ===================================
-- ===================================

helpers.describe("keystats journal sealing", function()
	helpers.it("seals typed text and per-key events in today.log and reads them back", function()
		with_fixture(function(fixture)
			local entry = typing_entry()
			helpers.assert_true(fixture.rotation.append_log(entry), "the sealed row must be journaled")
			local disk = fixture.disk()
			helpers.assert_true(disk ~= "", "the journal must hold the row")
			helpers.assert_true(not disk:find("zq-sealed-marker", 1, true), "typed text must not reach today.log in clear")
			helpers.assert_true(not disk:find("zq-per-key", 1, true), "per-key events must not reach today.log in clear")
			helpers.assert_true(disk:find(VaultCodec.MARKER, 1, true) ~= nil, "the literal fields must be envelopes")
			helpers.assert_eq(entry.text, "zq-sealed-marker", "the accepted entry stays in clear for SQLite")
			helpers.assert_eq(entry._sealed, nil, "sealing works on a copy")
			helpers.assert_eq(#fixture.cipher.ivs, 3, "text, rich_text and events are sealed")
			helpers.assert_true(fixture.cipher.ivs[1] ~= fixture.cipher.ivs[3], "each field has its own IV input")

			local items, _, status = fixture.rotation.read_new_entries()
			helpers.assert_eq(status, fixture.rotation.READ_STATUS_EOF)
			helpers.assert_eq(#items, 1)
			local back = items[1].entry
			helpers.assert_eq(back.text, "zq-sealed-marker")
			helpers.assert_eq(back.rich_text, "zq-sealed-marker")
			helpers.assert_eq(back.events[1][3].k, "zq-per-key", "per-key events must decode back")
			helpers.assert_eq(back._sealed, nil, "the reader returns the ordinary journal form")
		end)
	end)

	-- The reader opened version 1 envelopes only: under a vault, the day's typed
	-- text would have reached the database as unreadable envelopes.
	helpers.it("(vault-journal) reads back every text a vault sealed, and seals the other text rows", function()
		with_fixture(function(fixture)
			local rows = {
				typing_entry(),
				{ type = "hotstring", app = "Editor", trigger = "zq-trigger", replacement = "zq-replacement", net_saved_chars = 3 },
				{ type = "new_trigger_candidate", app = "Editor", word = "zq-word", occurrences = 5 },
				{ type = "trigger_halflife", app = "Editor", trigger = "zq-old", days_since_use = 30 },
				{ type = "llm_accepted", app = "Editor", context = "zq-context", all_predictions = { "zq-a", "zq-b" } },
				{ type = "app_switch", app = "Editor", next_app = "Other" },
			}
			for _, row in ipairs(rows) do
				row.timestamp = "2026-11-06 10:00:00"
				helpers.assert_true(fixture.rotation.append_log(row), row.type)
			end
			helpers.assert_nil(fixture.disk():find("zq-", 1, true), "no text reaches today.log in clear")
			local items = fixture.rotation.read_new_entries()
			helpers.assert_eq(#items, #rows)
			for index, item in ipairs(items) do helpers.assert_eq(item.entry, rows[index], rows[index].type) end
		end)
	end)
end)

helpers.describe("keystats journal sealing refusals", function()
	helpers.it("(vault-always) keeps the journal in clear, and whole, without an open vault", function()
		with_fixture(function(fixture)
			fixture.cipher.vault = false
			helpers.assert_true(fixture.rotation.append_log(typing_entry()))
			helpers.assert_true(fixture.disk():find("zq-sealed-marker", 1, true) ~= nil,
				"control: the byte scan sees the marker when nothing is sealed")
		end)
	end)

	helpers.it("(vault-always) reads a day a former version sealed under its own key", function()
		with_fixture(function(fixture)
			local entry = typing_entry()
			local function former(text) return TextCrypto.wrap(string.rep("0", 32), fixture.cipher.hex(text)) end
			local json = require("hs.json")
			local handle = assert(io.open(fixture.path, "wb"))
			assert(handle:write(json.encode({ type = "typing", timestamp = entry.timestamp, app = "Editor", mouse_clicks = 0,
				text = former(entry.text), rich_text = former(entry.rich_text), events = former(json.encode(entry.events)),
				_sealed = 1 }) .. "\n"))
			assert(handle:close())
			local items = fixture.rotation.read_new_entries()
			helpers.assert_eq(#items, 1)
			helpers.assert_eq(items[1].entry.text, entry.text)
			helpers.assert_eq(items[1].entry.events[1][3].k, "zq-per-key")
		end)
	end)

	helpers.it("(vault-always) sets a row a closed vault cannot open aside, reads on, and gives it back", function()
		with_fixture(function(fixture)
			local rotation, sealed, clear = fixture.rotation, typing_entry(), typing_entry()
			clear.text = "after"
			helpers.assert_true(rotation.append_log(sealed))
			fixture.cipher.vault, fixture.cipher.unreadable = false, true
			helpers.assert_true(rotation.append_log(clear))
			for _ = 1, 2 do
				local items, offset, status = rotation.read_new_entries()
				helpers.assert_eq(status, rotation.READ_STATUS_EOF)
				helpers.assert_eq(offset, #fixture.disk(), "the journal is not held")
				helpers.assert_eq(#items, 1)
				helpers.assert_eq(items[1].entry.text, "after")
			end
			local _, kept = fixture.aside():gsub("\n", "")
			helpers.assert_eq(kept, 1, "a tail read twice keeps its row once")
			helpers.assert_eq(fixture.aside(), fixture.disk():match("^[^\n]*\n"), "the exact sealed line is kept")
			helpers.assert_true(fixture.aside() ~= "", "nothing goes back while the vault is closed")
			rotation.set_offset(#fixture.disk())
			fixture.cipher.vault, fixture.cipher.unreadable = true, false
			local items = rotation.read_new_entries()
			helpers.assert_eq(#items, 1)
			helpers.assert_eq({ items[1].entry.text, items[1].entry.timestamp }, { sealed.text, sealed.timestamp })
			helpers.assert_eq(fixture.aside(), "")
		end)
	end)

	helpers.it("(vault-always) holds the journal when a sealed row cannot be set aside", function()
		with_fixture(function(fixture)
			helpers.assert_true(fixture.rotation.append_log(typing_entry()))
			fixture.cipher.vault, fixture.cipher.unreadable = false, true
			local files = require("core.fs.adapters.file_system")
			local write = files.write
			files.write = function() return false, "disk full" end
			local called, items, offset, status = pcall(fixture.rotation.read_new_entries)
			files.write = write
			helpers.assert_true(called)
			helpers.assert_eq({ #items, offset, status }, { 0, 0, fixture.rotation.READ_STATUS_FAILED })
		end)
	end)
end)
