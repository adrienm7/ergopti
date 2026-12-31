--- common/metrics/engine/privacy/network_name.lua

--- ==============================================================================
--- MODULE: Stored Wi-Fi Names (Shared)
--- DESCRIPTION:
--- The one rule that turns the readable Wi-Fi name of a stored `wifi_change`
--- event into its hash, for a metadata table, its JSON text and the ledger
--- statement that holds it.
---
--- FEATURES & RATIONALE:
--- 1. macOS stored the name until 2026-12-23. A name says where its user is
---    (home, a client, a hospital); Windows only ever stored the hash.
--- 2. Only an event with the readable field changes. Every other byte of the
---    ledger is copied as it is.
--- 3. Reasons are fixed words: a parser's own message could quote the name.
--- 4. Pure: the hash is a port, so both sides use the network adapter's own.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")

--- The event that carried the name, its table and its field.
M.TABLE = "events_system"
M.ACTION = "wifi_change"
M.FIELD = "ssid"

--- Record, in a cache's meta table, that its stored names were all replaced.
M.CLEANED = { key = "network_names_hashed", value = "1" }

--- What was stored in place of a name when there was no network.
local NO_NETWORK = "Disconnected"

--- The field as every writer spelled it in the JSON text.
local QUOTED_FIELD = '"' .. M.FIELD .. '"'

--- Replaces the readable name of one event by its hash.
--- @param metadata table The event's fields.
--- @param hash function fn(name) -> hexadecimal digest, "" on failure.
--- @return table|nil fields A new table, or nil when there is no name to replace.
--- @return string|nil reason Set when a name is there and could not be hashed.
function M.scrub(metadata, hash)
	local name = metadata[M.FIELD]
	if name == nil then return nil end
	local fields = {}
	for key, value in pairs(metadata) do
		if key ~= M.FIELD then fields[key] = value end
	end
	if type(name) == "string" and name ~= "" and name ~= NO_NETWORK then
		local digest = hash(name)
		if type(digest) ~= "string" or digest == "" then return nil, "a name could not be hashed" end
		fields.ssid_hash = digest
	end
	return fields
end

--- Replaces the readable name in one stored metadata text.
--- @param text string The JSON object of an event.
--- @param hash function As for scrub.
--- @return string|nil replaced nil when the text holds no name.
--- @return string|nil reason Set when the text could not be converted.
function M.scrub_text(text, hash)
	if not text:find(QUOTED_FIELD, 1, true) then return nil end
	local read, metadata = pcall(Json.decode, text)
	if not read or type(metadata) ~= "table" then return nil, "unreadable event fields" end
	local fields, reason = M.scrub(metadata, hash)
	if not fields then return nil, reason end
	return next(fields) == nil and "{}" or Json.encode(fields)
end

--- The conversion the ledger rewrite applies to each statement.
--- @param hash function As for scrub.
--- @return function convert fn(sql) -> sql|nil, changed|reason, kept
function M.statement_converter(hash)
	-- Loaded here: the writer of every event reads the rule above, never a ledger.
	local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")
	local SqliteLiteral = require("core.fs.engine.sqlite.literal")
	return function(sql)
		if not sql:find(QUOTED_FIELD, 1, true) then return sql, 0, 0 end
		return LedgerRewrite.replace_columns(sql, M.TABLE, function(field)
			local value = field("metadata_json")
			if value == nil or field("action") ~= M.ACTION then return nil end
			local text, reason = M.scrub_text(value, hash)
			return text and { metadata_json = "'" .. SqliteLiteral.escape(text) .. "'" }, reason
		end)
	end
end

return M
