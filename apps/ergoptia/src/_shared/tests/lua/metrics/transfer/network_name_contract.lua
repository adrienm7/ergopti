--- _shared/tests/lua/metrics/transfer/network_name_contract.lua

--- ==============================================================================
--- MODULE: Stored Wi-Fi Name Contract
--- DESCRIPTION:
--- A readable Wi-Fi name says where its user is, so every stored one is replaced
--- by its hash: in an event's fields, in their JSON text and in the ledger
--- statement that holds them. These cases pin what is replaced, what is left
--- byte for byte and what is refused without ever quoting the name.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")

local function hash(name) return "#" .. #name end

local Name = require("metrics.engine.privacy.network_name")

--- One event, in its fields and in its stored text.
local function event_cases(helpers)
	helpers.describe("metrics.engine.privacy.network_name: no stored Wi-Fi name stays readable", function()
		helpers.it("replaces the name by its hash and keeps the other fields", function()
			local event = { ssid = "Home", action = "wifi_change", signal = 3 }
			local fields = Name.scrub(event, hash)
			helpers.assert_eq(fields, { ssid_hash = "#4", action = "wifi_change", signal = 3 })
			helpers.assert_eq(event.ssid, "Home", "the caller's table is not changed")
		end)

		helpers.it("drops an empty or absent network without hashing anything", function()
			local function never() error("nothing to hash") end
			for _, stored in ipairs({ "", "Disconnected", 42, false }) do
				helpers.assert_eq(Name.scrub({ ssid = stored, up = true }, never), { up = true })
			end
			helpers.assert_nil(Name.scrub({ up = true }, never), "an event without a name is not rewritten")
		end)

		helpers.it("keeps nothing when the name cannot be hashed", function()
			for label, broken in pairs({ empty = function() return "" end,
				missing = function() return nil end, number = function() return 7 end }) do
				local fields, reason = Name.scrub({ ssid = "Home" }, broken)
				helpers.assert_nil(fields, label)
				helpers.assert_eq(reason, "a name could not be hashed", label)
			end
		end)

		helpers.it("converts the stored JSON text, and only one that holds a name", function()
			local converted = Name.scrub_text(Json.encode({ ssid = "Home", up = true }), hash)
			helpers.assert_eq(Json.decode(converted), { ssid_hash = "#4", up = true })
			helpers.assert_eq(Name.scrub_text('{"ssid":""}', hash), "{}", "an emptied event stays an object")
			helpers.assert_nil(Name.scrub_text('{"other":"ssid"}', hash))
			for _, text in ipairs({ "not json at all", "not json about an ssid", '{"ssid_hash":"#4' }) do
				local replaced, reason = Name.scrub_text(text, hash)
				helpers.assert_eq({ replaced, reason }, {}, "no name in " .. text)
			end
		end)

		helpers.it("says why a text could not be converted, without quoting it", function()
			for label, text in pairs({ cut = '{"ssid":"Secret', scalar = '"ssid"' }) do
				local converted, reason = Name.scrub_text(text, hash)
				helpers.assert_nil(converted, label)
				helpers.assert_eq(reason, "unreadable event fields", label)
			end
			local converted, reason = Name.scrub_text('{"ssid":"Secret"}', function() return "" end)
			helpers.assert_nil(converted)
			helpers.assert_eq(reason, "a name could not be hashed")
		end)
	end)
end

--- The ledger statements and the mark left on a cleaned cache.
local function ledger_cases(helpers)
	helpers.describe("metrics.engine.privacy.network_name: stored ledgers and caches", function()
		helpers.it("marks a cleaned cache under the key stored ones already carry", function()
			helpers.assert_eq(Name.CLEANED, { key = "network_names_hashed", value = "1" })
		end)

		helpers.it("counts nothing for a statement that names no network", function()
			local sql = "INSERT OR IGNORE INTO events_system (device_id, id, action, metadata_json) "
				.. "VALUES ('d', 1, 'wifi_change', '{\"ssid_hash\":\"#4\"}');"
			local converted, changed, kept = Name.statement_converter(hash)(sql)
			helpers.assert_eq({ converted, changed, kept }, { sql, 0, 0 })
		end)

		helpers.it("converts the Wi-Fi events of a ledger statement and leaves every other statement", function()
			local convert = Name.statement_converter(hash)
			local head = "INSERT OR IGNORE INTO events_system (device_id, id, action, metadata_json) VALUES ('d', 1, "
			local function statement(action, ssid)
				return head .. "'" .. action .. "', '{\"ssid\":\"" .. ssid .. "\"}');"
			end
			local converted, changed = convert(statement("wifi_change", "Home"))
			helpers.assert_eq(converted, head .. "'wifi_change', '{\"ssid_hash\":\"#4\"}');")
			helpers.assert_eq(changed, 1)
			local other = statement("screen_lock", "Home")
			helpers.assert_eq((convert(other)), other, "another event keeps its bytes")
			local elsewhere = "INSERT OR IGNORE INTO events_text (device_id, id, metadata_json) VALUES ('d', 1, '{\"ssid\":\"Home\"}');"
			helpers.assert_eq((convert(elsewhere)), elsewhere, "another table keeps its bytes")
			local sql = "COMMIT;"
			local same, count, kept = convert(sql)
			helpers.assert_eq({ same, count, kept }, { sql, 0, 0 })
		end)
	end)

	helpers.describe("metrics.engine.privacy.hotstring_family: no user name is stored in clear", function()
		local Family = require("metrics.engine.privacy.hotstring_family")

		helpers.it("stores a group of the user's own, and a missing one, as such", function()
			helpers.assert_eq(Family.of("My Clients"), Family.of("another private name"))
			helpers.assert_eq(Family.of(""), Family.UNCLASSIFIED)
			helpers.assert_eq(Family.of(12), Family.UNCLASSIFIED)
			helpers.assert_true(Family.of("My Clients") ~= "My Clients")
		end)
	end)
end

--- Text that only resembles the stored field is none of the rule's business.
local function lookalike_cases(helpers)
	local NetworkName = require("metrics.engine.privacy.network_name")
	helpers.describe("metrics.engine.privacy.network_name: what only looks like a name", function()
		helpers.it("says nothing about a key that only ends like the field", function()
			helpers.assert_eq({ NetworkName.scrub_text('{"bssid":', function() return "h" end) }, {})
		end)

		helpers.it("passes a statement without the field untouched, readable or not", function()
			local convert = NetworkName.statement_converter(function() return "h" end)
			local sql = "INSERT OR IGNORE INTO events_system (broken"
			helpers.assert_eq({ convert(sql) }, { sql, 0, 0 })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	event_cases(helpers)
	ledger_cases(helpers)
	lookalike_cases(helpers)
end

return M
