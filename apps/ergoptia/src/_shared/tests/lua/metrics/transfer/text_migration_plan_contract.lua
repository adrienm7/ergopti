--- _shared/tests/lua/metrics/transfer/text_migration_plan_contract.lua

--- ==============================================================================
--- MODULE: Typed-Text Migration Plan Contract
--- DESCRIPTION:
--- Rows stored before the vault opened are sealed in place: which identity each
--- column's old envelope was derived from, what a row is read and rewritten
--- with, and what is left alone rather than lost.
--- ==============================================================================

local M = {}

local Core = require("metrics.engine.privacy.text_migration_core")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")

local IV = string.rep("cd", 16)

--- A vault envelope holding `text` for the scripted cipher below.
local function envelope(text)
	return VaultCodec.MARKER .. ":" .. (text:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

local function opened(value)
	local body = value:sub(#VaultCodec.MARKER + 2)
	return (body:gsub("%x%x", function(p) return string.char(tonumber(p, 16)) end))
end

--- A cipher that seals into readable envelopes and reads a clear value as itself.
local function cipher(over)
	local c = { sealed = {}, sealing = true, legacy = true }
	c.is_sealing = function() return c.sealing end
	c.legacy_available = function() return c.legacy end
	c.encrypt = function(_, id, value) c.sealed[#c.sealed + 1] = { id, value } return envelope(value) end
	c.decrypt = function(value)
		if VaultCodec.is_envelope(value) then return opened(value) end
		if TextCrypto.is_encrypted(value) then return select(2, TextCrypto.unwrap(value)) end
		return value
	end
	for name, port in pairs(over or {}) do c[name] = port end
	return c
end

local SUFFIXES = {
	{ "events_typing", { text = "", events_json = "j" } },
	{ "events_hotstring", { trigger = "t", replacement = "p" } },
	{ "events_roi", { meta_json = "m" } },
	{ "events_llm", { context = "c", predictions_json = "l", prediction = "q", all_predictions_json = "a",
		deleted_text = "d" } },
}

--- Identities and row ids.
local function identity_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_core: identities", function()
		helpers.it("derives each column's IV from the row id and that column's own suffix", function()
			for _, case in ipairs(SUFFIXES) do
				for column, suffix in pairs(case[2]) do
					helpers.assert_eq(Core.iv_event_id("007", column, case[1]), "7" .. suffix, column)
					helpers.assert_true(Core.is_migratable_column(column, case[1]), column)
				end
			end
			helpers.assert_eq(Core.iv_event_id(7, "events_json"), "7j", "the typed rows without a table")
		end)

		helpers.it("refuses a table no pass seals, by name", function()
			local ok, failure = pcall(Core.iv_event_id, 1, "text", "events_other")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "not a sealed table: events_other")
		end)

		helpers.it("reads an id only when both runtimes hold it exactly", function()
			helpers.assert_eq(Core.exact_id("0"), 0)
			helpers.assert_eq(Core.exact_id("000"), 0)
			helpers.assert_eq(Core.exact_id(string.rep("0", 30) .. "7"), 7, "leading zeros do not make it too long")
			local largest = require("core.fs.engine.sqlite.event_id_policy").MAX_EXACT_LUA_CURSOR
			helpers.assert_eq(Core.exact_id(largest), largest)
			helpers.assert_eq(Core.exact_id(string.format("%.0f", largest)), largest)
			helpers.assert_nil(Core.exact_id(largest * 2))
			for _, bad in ipairs({ true, false, {}, -1, 1.5, 0 / 0, math.huge, "-1", "1.0", "", "x" }) do
				helpers.assert_nil(Core.exact_id(bad), tostring(bad))
			end
			helpers.assert_nil(Core.exact_id(nil))
		end)
	end)
end

--- Sealing a stored value or a new row.
local function sealing_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_core: sealing", function()
		helpers.it("seals a clear value without the former key, and a former envelope with it", function()
			local c = cipher()
			c.legacy = false
			helpers.assert_eq(Core.seal(c, "dev", "7", "typed"), envelope("typed"))
			local old = TextCrypto.wrap(IV, "kept words")
			helpers.assert_nil(Core.seal(c, "dev", "7", old), "not without the former key")
			c.legacy = true
			helpers.assert_eq(Core.seal(c, "dev", "7", old), envelope("kept words"))
			helpers.assert_true(Core.opens_to(c, envelope("kept words"), old))
		end)

		helpers.it("seals a typed text that itself looks like an envelope", function()
			local typed = envelope("abc")
			helpers.assert_eq(Core.seal(cipher(), "dev", "7", typed), envelope(typed))
		end)

		helpers.it("never takes an empty text as proof", function()
			helpers.assert_eq(Core.opens_to(cipher(), envelope(""), ""), false)
		end)

		helpers.it("seals the texts of a new row, and only them", function()
			local c = cipher()
			local values = { trigger = "brb", replacement = "", count = 3 }
			Core.seal_row(c, "events_hotstring", "dev", 4, values)
			helpers.assert_eq(values, { trigger = envelope("brb"), replacement = "", count = 3 })
			helpers.assert_eq(c.sealed, { { "4t", "brb" } })
			local numbers = { trigger = 12 }
			Core.seal_row(c, "events_hotstring", "dev", 4, numbers)
			helpers.assert_eq(numbers, { trigger = 12 })
		end)

		helpers.it("touches nothing when the vault is not sealing or the row has no exact id", function()
			local c = cipher()
			c.sealing = false
			local values = { trigger = "brb" }
			Core.seal_row(c, "events_hotstring", "dev", 4, values)
			c.sealing = true
			Core.seal_row(c, "events_hotstring", "dev", -1, values)
			helpers.assert_eq({ values, c.sealed }, { { trigger = "brb" }, {} })
		end)

		helpers.it("drops a text that may not be written in clear", function()
			local values = { trigger = "brb" }
			Core.seal_row(cipher({ encrypt = function() return nil end }), "events_hotstring", "dev", 4, values)
			helpers.assert_eq(values, { trigger = "" })
		end)
	end)
end

--- The statements of a pass.
local function statement_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_core: statements", function()
		helpers.it("quotes whatever identifies a device as one literal", function()
			helpers.assert_eq(Core.sql_quote("o'k"), "o''k")
			helpers.assert_eq(Core.sql_quote(7), "7")
			helpers.assert_eq(Core.sql_quote(nil), "")
			helpers.assert_eq(Core.sql_quote(false), "false")
		end)

		helpers.it("counts one device's rows of the table asked for", function()
			helpers.assert_eq(Core.count_sql("dev"),
				"SELECT COUNT(*) AS row_count FROM events_typing WHERE device_id = 'dev';")
			helpers.assert_eq(Core.count_sql("dev", "events_llm"),
				"SELECT COUNT(*) AS row_count FROM events_llm WHERE device_id = 'dev';")
		end)

		helpers.it("reads a batch by name after a cursor, 200 rows unless told", function()
			helpers.assert_eq(Core.select_batch_sql("dev", "0", nil),
				"SELECT CAST(id AS TEXT) AS id, text, events_json FROM events_typing "
					.. "WHERE device_id = 'dev' AND id > 0 ORDER BY id LIMIT 200;")
			helpers.assert_eq(Core.select_batch_sql("dev", 9, 5, { table = "events_roi" }),
				"SELECT CAST(id AS TEXT) AS id, meta_json FROM events_roi "
					.. "WHERE device_id = 'dev' AND id > 9 ORDER BY id LIMIT 5;")
			for _, cursor in ipairs({ -1, "x", 1.5 }) do
				helpers.assert_nil(Core.select_batch_sql("dev", cursor, 5), tostring(cursor))
			end
		end)

		helpers.it("asks SQLite to overwrite what a rewrite replaces", function()
			helpers.assert_eq(Core.SECURE_DELETE_SQL, "PRAGMA secure_delete = ON;")
		end)
	end)
end

--- Reading a hex row back.
local function decoding_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_core: hex rows", function()
		helpers.it("decodes nothing from what is no hex", function()
			helpers.assert_eq(Core.decode_hex("6869"), "hi")
			for _, bad in ipairs({ "", "6", "686", "zz", 12, {}, false }) do
				helpers.assert_eq(Core.decode_hex(bad), "", tostring(bad))
			end
			helpers.assert_eq(Core.decode_hex(nil), "")
		end)

		helpers.it("takes a line only with its id and every column", function()
			local id, values = Core.parse_hex_row("5|6869|")
			helpers.assert_eq({ id, values }, { 5, { text = "hi", events_json = "" } })
			for _, line in ipairs({ "5|6869", "5|68|69|70", "x|68|69", "", 5, false }) do
				local bad_id, bad_values = Core.parse_hex_row(line)
				helpers.assert_nil(bad_id, tostring(line))
				helpers.assert_nil(bad_values, tostring(line))
			end
			helpers.assert_nil(Core.parse_hex_row(nil))
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	identity_cases(helpers)
	sealing_cases(helpers)
	statement_cases(helpers)
	decoding_cases(helpers)
end

return M
