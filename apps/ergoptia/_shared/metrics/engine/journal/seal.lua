--- _shared/metrics/engine/journal/seal.lua

--- ==============================================================================
--- MODULE: Journal Sealing (Shared)
--- DESCRIPTION:
--- Seals the literal typed text of a typing row before it is written to the
--- today.log JSONL journal, and reopens it when the journal is read back. The
--- Windows mirror is KL_JournalSealEntry / KL_JournalUnsealEntry in
--- windows/metrics/engine/journal/journal.ahk; both seal the same fields.
---
--- FEATURES & RATIONALE:
--- 1. "Encrypt logs on disk" used to seal only the SQL columns, while every
---    typing row first sat in today.log in clear until the day's rollover. A
---    sealed row keeps its aggregates readable and turns `text`, `rich_text`
---    and `events` into envelopes of the shared at-rest codec.
--- 2. The `_sealed` flag, not a content prefix, tells the reader to open the
---    fields: typed text may itself begin with an envelope marker.
--- 3. Fail closed both ways. A seal that cannot run returns nil so the caller
---    keeps the row instead of writing plaintext; a sealed field that cannot be
---    opened returns nil so the reader holds its checkpoint instead of
---    acknowledging text that never reached the database.
--- 4. A vault (vault_keyring.lua) seals every text the ledger holds, so the
---    hotstring, word candidate and prediction rows are sealed here too. The
---    version 1 option keeps its own scope, the typing rows.
--- 5. The accepted entry is never mutated: the seal works on a shallow copy, so
---    the in-memory row keeps feeding the database writer in clear.
--- ==============================================================================

local M = {}

local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")

--- Typing-row fields that hold what the user literally typed.
M.FIELDS = { "text", "rich_text", "events" }

local HOTSTRING_FIELDS = { "trigger", "replacement" }
local PREDICTION_FIELDS = { "context", "prediction", "predictions", "all_predictions", "deleted_text" }

--- The fields a vault seals, by journal event type.
M.VAULT_FIELDS = {
	typing = M.FIELDS,
	hotstring = HOTSTRING_FIELDS, hotstring_suggested = HOTSTRING_FIELDS, hotstring_dismissed = HOTSTRING_FIELDS,
	hotstring_near_miss = HOTSTRING_FIELDS, manual_typed_known_trigger = HOTSTRING_FIELDS,
	new_trigger_candidate = { "word" }, trigger_halflife = { "trigger" },
	llm_generation = PREDICTION_FIELDS, llm_suggested = PREDICTION_FIELDS, llm_dismissed = PREDICTION_FIELDS,
	llm_accepted = PREDICTION_FIELDS,
}

--- Fields that hold a JSON value rather than a text.
local JSON_FIELDS = { events = true, predictions = true, all_predictions = true }

--- Journal member marking a sealed row.
M.MARK = "_sealed"




-- =============================================
-- =============================================
-- ======= 1/ Public API =======================
-- =============================================
-- =============================================

--- Returns the journal form of an accepted entry.
--- @param entry table Accepted event.
--- @param ports table {
---   cipher = { is_enabled(), vault_state(), encrypt(device_id, event_id, plaintext) },
---   encode = function(value) -> string: JSON encoder,
---   iv_id = function(field) -> string: a per-row, per-field unique IV input }
--- @return table|nil sealed The entry itself or a sealed copy; nil when sealing failed.
--- @return string|nil err The field that could not be sealed.
function M.seal(entry, ports)
	if type(entry) ~= "table" or not ports.cipher.is_enabled() then return entry end
	local fields = M.VAULT_FIELDS[entry.type]
	if not fields or (entry.type ~= "typing" and ports.cipher.vault_state() == "absent") then return entry end
	local sealed = {}
	for key, value in pairs(entry) do sealed[key] = value end
	for _, field in ipairs(fields) do
		local value = entry[field]
		if value ~= nil then
			local plain = JSON_FIELDS[field] and ports.encode(value) or tostring(value)
			local envelope = ports.cipher.encrypt("journal", ports.iv_id(field), plain)
			if type(envelope) ~= "string" or (plain ~= "" and envelope == plain) then
				return nil, field
			end
			sealed[field] = envelope
		end
	end
	sealed[M.MARK] = 1
	return sealed
end

--- Reopens a sealed journal row; a plain row is returned unchanged.
--- @param entry table Decoded JSONL record, mutated in place.
--- @param ports table {
---   cipher = { decrypt(value) -> string: "" when an envelope cannot be read },
---   decode = function(text) -> any: JSON decoder }
--- @return table|nil entry The opened record; nil when a sealed field cannot be opened.
--- @return string|nil err The field that could not be opened.
function M.unseal(entry, ports)
	if type(entry) ~= "table" or entry[M.MARK] == nil then return entry end
	for _, field in ipairs(M.VAULT_FIELDS[entry.type] or M.FIELDS) do
		local value = entry[field]
		if TextCrypto.is_encrypted(value) or VaultCodec.is_envelope(value) then
			local plain = ports.cipher.decrypt(value)
			if type(plain) ~= "string" or plain == "" then return nil, field end
			if JSON_FIELDS[field] then
				local ok, decoded = pcall(ports.decode, plain)
				if not ok or decoded == nil then return nil, field end
				entry[field] = decoded
			else
				entry[field] = plain
			end
		end
	end
	entry[M.MARK] = nil
	return entry
end

return M
