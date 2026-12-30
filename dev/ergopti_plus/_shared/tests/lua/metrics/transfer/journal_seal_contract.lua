--- _shared/tests/lua/metrics/transfer/journal_seal_contract.lua

--- ==============================================================================
--- MODULE: Journal Sealing Contract
--- DESCRIPTION:
--- Under an open vault no typed text waits in clear in the day's journal. These
--- cases pin which fields of which events are sealed, when a row stays as it is
--- or is withheld, and that a field that cannot be opened stops the reader.
--- ==============================================================================

local M = {}

local Seal = require("metrics.engine.journal.seal")

local VAULT = require("metrics.engine.privacy.vault_codec").MARKER .. ":"
local LEGACY = require("metrics.engine.privacy.text_crypto").MARKER .. ":"

--- A sealed text, told apart by the vault's marker.
local function envelope(plain) return VAULT .. plain end

local function ports(overrides)
	local seen = {}
	local made = {
		cipher = {
			is_sealing = function() return true end,
			encrypt = function(device, iv, plain)
				seen[#seen + 1] = { device, iv, plain }
				return envelope(plain)
			end,
			decrypt = function(value) return value:sub(#VAULT + 1) end,
		},
		encode = function(value) return "json(" .. table.concat(value, ",") .. ")" end,
		decode = function(text)
			local inner = text:match("^json%((.*)%)$")
			if not inner then error("not json") end
			local list = {}
			for item in inner:gmatch("[^,]+") do list[#list + 1] = item end
			return list
		end,
		iv_id = function(field) return "row-" .. field end,
	}
	for key, value in pairs(overrides or {}) do made.cipher[key] = value end
	return made, seen
end

--- The literal fields of each kind of event.
local FIELDS = {
	typing = { "text", "rich_text", "events" },
	hotstring = { "trigger", "replacement" }, hotstring_suggested = { "trigger", "replacement" },
	hotstring_dismissed = { "trigger", "replacement" }, hotstring_near_miss = { "trigger", "replacement" },
	manual_typed_known_trigger = { "trigger", "replacement" },
	new_trigger_candidate = { "word" }, trigger_halflife = { "trigger" },
	llm_generation = { "context", "prediction", "predictions", "all_predictions", "deleted_text" },
}
for _, kind in ipairs({ "llm_suggested", "llm_dismissed", "llm_accepted" }) do FIELDS[kind] = FIELDS.llm_generation end

local LISTS = { events = true, predictions = true, all_predictions = true }

--- What goes to disk.
local function seal_cases(helpers)
	helpers.describe("metrics.engine.journal.seal: what waits in the journal", function()
		helpers.it("seals every literal field of every kind of event, and reopens it", function()
			for kind, fields in pairs(FIELDS) do
				local entry = { type = kind, count = 3 }
				for _, field in ipairs(fields) do entry[field] = LISTS[field] and { "a", field } or ("typed " .. field) end
				local used, seen = ports()
				local sealed = Seal.seal(entry, used)
				helpers.assert_eq(sealed.count, 3, kind)
				helpers.assert_eq(sealed._sealed, 1, kind)
				for index, field in ipairs(fields) do
					local plain = LISTS[field] and ("json(a," .. field .. ")") or ("typed " .. field)
					helpers.assert_eq(sealed[field], envelope(plain), kind .. "." .. field)
					helpers.assert_eq(seen[index], { "journal", "row-" .. field, plain }, kind .. "." .. field)
				end
				helpers.assert_nil(entry._sealed, "the accepted event is not changed")
				helpers.assert_eq(Seal.unseal(sealed, used), entry, kind)
			end
		end)

		helpers.it("leaves an event without literal text, an absent field and no open vault alone", function()
			local used = ports()
			for _, entry in ipairs({ { type = "app_switch", text = "x" }, "line", 4 }) do
				helpers.assert_true(rawequal(Seal.seal(entry, used), entry))
				helpers.assert_true(rawequal(Seal.unseal(entry, used), entry))
			end
			helpers.assert_eq(Seal.seal({ type = "typing", text = "x" }, used),
				{ type = "typing", text = envelope("x"), _sealed = 1 })
			local closed = ports({ is_sealing = function() return false end })
			local entry = { type = "typing", text = "x" }
			helpers.assert_true(rawequal(Seal.seal(entry, closed), entry))
		end)

		helpers.it("withholds a row it could not seal, and keeps whole one that may stay clear", function()
			local entry = { type = "typing", text = "secret", events = { "a" } }
			local refused = ports({ encrypt = function() return nil end })
			helpers.assert_nil(Seal.seal(entry, refused))
			local clear = ports({ encrypt = function(_, _, plain) return plain end })
			helpers.assert_true(rawequal(Seal.seal(entry, clear), entry))
			local empty = ports({ encrypt = function(_, _, plain) return plain end })
			helpers.assert_eq(Seal.seal({ type = "typing", text = "" }, empty), { type = "typing", text = "", _sealed = 1 },
				"an empty text is its own envelope")
			helpers.assert_eq(Seal.seal({ type = "typing", text = 12 }, ports()).text, envelope("12"))
		end)
	end)
end

--- What is read back.
local function unseal_cases(helpers)
	helpers.describe("metrics.engine.journal.seal: reading a sealed row back", function()
		helpers.it("opens only a row marked sealed", function()
			local used = ports()
			local typed = { type = "typing", text = envelope("typed by hand") }
			helpers.assert_eq(Seal.unseal(typed, used).text, envelope("typed by hand"))
		end)

		helpers.it("leaves a field that is no envelope, and every field of an unknown kind", function()
			local used = ports({ decrypt = function() return "opened" end })
			local row = Seal.unseal({ type = "other", _sealed = 1, text = "plain", rich_text = 4 }, used)
			helpers.assert_eq(row, { type = "other", text = "plain", rich_text = 4 })
			helpers.assert_eq(Seal.unseal({ type = "other", _sealed = 1, text = envelope("x") }, used).text, "opened")
			helpers.assert_eq(Seal.unseal({ _sealed = 1, text = envelope("x") }, used).text, "opened")
		end)

		helpers.it("opens an older envelope too", function()
			local used = ports({ decrypt = function() return "opened" end })
			helpers.assert_eq(Seal.unseal({ type = "typing", _sealed = 1, text = LEGACY .. "aa:bb" }, used).text, "opened")
		end)

		helpers.it("holds the reader on a field it cannot open", function()
			for _, decrypt in ipairs({ function() return "" end, function() return nil end, function() return false end }) do
				local row, field = Seal.unseal({ type = "typing", _sealed = 1, rich_text = envelope("x") },
					ports({ decrypt = decrypt }))
				helpers.assert_eq({ row, field }, { nil, "rich_text" })
			end
			for _, case in ipairs({ { "events", "not json" }, { "predictions", "nothing" } }) do
				local kind = case[1] == "events" and "typing" or "llm_accepted"
				local row, field = Seal.unseal({ type = kind, _sealed = 1, [case[1]] = envelope(case[2]) }, ports())
				helpers.assert_eq({ row, field }, { nil, case[1] })
			end
			local used = ports()
			used.decode = function() return nil end
			local row, field = Seal.unseal({ type = "typing", _sealed = 1, events = envelope("json()") }, used)
			helpers.assert_eq({ row, field }, { nil, "events" })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	seal_cases(helpers)
	unseal_cases(helpers)
end

return M
