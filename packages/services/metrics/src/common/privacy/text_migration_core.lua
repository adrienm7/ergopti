--- _shared/metrics/engine/privacy/text_migration_core.lua

--- ==============================================================================
--- MODULE: Typed-Text Migration Plan (shared)
--- DESCRIPTION:
--- The one definition of what it means to convert ALREADY-STORED events_typing
--- rows between clear text and the at-rest envelope, shared by the Linux and
--- macOS drivers and mirrored by the AutoHotkey driver.
---
--- WHY A MIGRATION EXISTS AT ALL:
--- Turning the setting on only ever protected rows written from that moment on,
--- so the promise made to a user with a year of logs was empty exactly where it
--- mattered most. Turning it off had the mirror problem: the rows stayed
--- encrypted, readable only by the machine that wrote them. This module is the
--- plan both directions follow.
---
--- WHY ONLY THE LOCAL DEVICE'S ROWS:
--- The key derives from the machine id, so a row imported from another device
--- belongs to that device's key domain — this machine could not decrypt it, and
--- encrypting it here would lock its owner out of its own data. Every statement
--- built here is therefore scoped to one device_id, and the caller passes its
--- own. Foreign rows are left exactly as they arrived.
---
--- FEATURES & RATIONALE:
--- 1. Idempotent by construction. needs_conversion() answers "is this value
---    already in the target state?", so a migration interrupted halfway and
---    restarted converges instead of double-wrapping. Restart-safety is then a
---    property of the plan rather than a bookkeeping file that can go stale.
--- 2. Batched by construction. select_batch_sql() takes a cursor and a limit, so
---    no caller can accidentally load a year of keystrokes into memory.
--- 3. The IV rule lives in ONE place. The writers derive it from (device_id, id)
---    for `text` and (device_id, id .. "j") for `events_json`; a migration that
---    re-derived it differently would write rows the reader cannot decrypt. Both
---    now read the suffix from the same table.
--- 4. Pure. Every function is data-in, string-out: nothing here opens a database
---    or spawns anything, so a test can assert the exact SQL and the exact
---    conversion decision without a SQLite binary in sight.
--- ==============================================================================

local M = {}
local SqliteLiteral = require("core.fs.engine.sqlite.literal")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")
local MAX_EXACT_ID = require("core.fs.engine.sqlite.event_id_policy").MAX_EXACT_LUA_CURSOR
local MAX_EXACT_ID_TEXT = string.format("%.0f", MAX_EXACT_ID)





-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

--- The table of the literal typed text, the one the version 1 option seals.
M.TABLE = require("metrics.engine.privacy.vault_data").migration.typed_table

--- The two columns holding what the user actually typed, with the suffix
--- each one's IV input carries. MUST stay in lockstep with the writers
--- (linux sqlite_writer.insert_typing_events, macos _builders.typing,
--- windows KL_BuildInsertTyping): the IV is not stored for the writer's benefit
--- but recomputed from the row identity, so a suffix that drifts produces rows
--- that decrypt to garbage.
M.COLUMNS = {
	{ name = "text",        iv_suffix = ""  },
	{ name = "events_json", iv_suffix = "j" },
}

--- Formatted copy of the typed text that no reader decrypts. An encrypted
--- database keeps it NULL: the writers store nothing there while encryption is
--- on, and an encrypt pass clears the rows written before (clear_rich_text_sql).
M.RICH_TEXT_COLUMN = "rich_text"

--- Every table of the ledger whose text a vault seals: the columns, with the IV
--- suffix of version 1, and the columns it empties instead because no reader
--- opens them.
M.SEALED_TABLES = {
	[M.TABLE] = { columns = M.COLUMNS, cleared = { M.RICH_TEXT_COLUMN } },
	events_hotstring = { cleared = {}, columns = {
		{ name = "trigger", iv_suffix = "t" }, { name = "replacement", iv_suffix = "p" },
	} },
	-- The words that could become hotstrings, and the hotstrings not used for long
	events_roi = { cleared = {}, columns = { { name = "meta_json", iv_suffix = "m" } } },
	events_llm = { cleared = {}, columns = {
		{ name = "context", iv_suffix = "c" }, { name = "predictions_json", iv_suffix = "l" },
		{ name = "prediction", iv_suffix = "q" }, { name = "all_predictions_json", iv_suffix = "a" },
		{ name = "deleted_text", iv_suffix = "d" },
	} },
}

--- The tables a pass converts, in order. The version 1 option keeps its scope,
--- the typed rows.
local TYPED_TABLES = { M.TABLE }
local VAULT_TABLES = { M.TABLE, "events_hotstring", "events_roi", "events_llm" }

--- @param mode string One of M.MODES.
--- @return table names
function M.tables_for(mode)
	return mode == M.MODE_VAULT and VAULT_TABLES or TYPED_TABLES
end

--- The convertible columns of one table.
local function columns_of(name)
	return assert(M.SEALED_TABLES[name], "not a sealed table: " .. tostring(name)).columns
end

--- Makes SQLite overwrite the bytes a rewrite replaces: an UPDATE alone would
--- leave the old text readable in the database file's free space.
M.SECURE_DELETE_SQL = "PRAGMA secure_delete = ON;"

--- The directions a migration can run in. A vault pass (vault_keyring.lua) seals
--- every clear or version 1 value under the vault's folder key; once a vault
--- exists it is the only one, since the vault stays on.
M.MODE_ENCRYPT = "encrypt"
M.MODE_DECRYPT = "decrypt"
M.MODE_VAULT = require("metrics.engine.privacy.vault_data").migration.mode
M.MODES = { [M.MODE_ENCRYPT] = true, [M.MODE_DECRYPT] = true, [M.MODE_VAULT] = true }

--- The pass that brings stored rows to the posture in force.
--- @param encrypt_enabled boolean Whether at-rest encryption is on.
--- @param vault_state string|nil The keyring's state.
--- @return string|nil mode nil while the vault is locked: no pass can run.
function M.mode_for(encrypt_enabled, vault_state)
	if vault_state == "unlocked" then return M.MODE_VAULT end
	if vault_state == "locked" then return nil end
	return encrypt_enabled and M.MODE_ENCRYPT or M.MODE_DECRYPT
end

--- Rows fetched per batch. Small enough that a machine with a year of logs never
--- holds more than a few hundred rows in memory, large enough that the per-batch
--- SQLite round trip is amortised over real work.
M.DEFAULT_BATCH_SIZE = 200

--- Field separator for the one-line-per-row read format. The fields around it are
--- a decimal id and hex digests, neither of which can contain it.
M.ROW_SEPARATOR = "|"





-- ===============================
-- ===============================
-- ======= 2/ Row Planning =======
-- ===============================
-- ===============================

--- Parses a SQLite row identity or cursor only within the exact integer range
--- shared by LuaJIT and Lua 5.4. SQLite INTEGER itself supports larger values;
--- rounding one here could update a different row of private text.
--- @param value string|number Decimal SQLite id or cursor.
--- @return number|nil Exact supported integer, or nil when unsafe.
function M.exact_id(value)
	local maximum = MAX_EXACT_ID_TEXT
	if type(value) == "string" then
		if not value:match("^%d+$") then return nil end
		local digits = value:gsub("^0+", "")
		if digits == "" then digits = "0" end
		if #digits > #maximum or (#digits == #maximum and digits > maximum) then return nil end
		return tonumber(digits)
	end
	if type(value) ~= "number" or value ~= value or value < 0
		or value > MAX_EXACT_ID or value % 1 ~= 0 then return nil end
	return value
end

--- Returns the identifier the per-row IV is derived from, for one column.
--- @param row_id number|string The row id.
--- @param column string        Column name, as listed in M.SEALED_TABLES.
--- @param table_name string|nil Its table; the typed rows without it.
--- @return string|nil The IV input id, or nil when the column is not migratable.
function M.iv_event_id(row_id, column, table_name)
	local id = M.exact_id(row_id)
	if id == nil then return nil end
	for _, spec in ipairs(columns_of(table_name or M.TABLE)) do
		if spec.name == column then
			return string.format("%.0f", id) .. spec.iv_suffix
		end
	end
	return nil
end

--- Decides whether one stored value still has to be converted.
--- This is the whole of the restart-safety story: a value already in the target
--- state is skipped, so re-running a half-finished migration converges instead of
--- double-wrapping an envelope or "decrypting" text that was never encrypted.
--- @param mode         string   One of M.MODES.
--- @param value        any      The stored column value.
--- @param is_encrypted function Version 1 envelope test, supplied by the codec.
--- @param is_sealed    function|nil Vault envelope test; a vault pass needs it.
--- @return boolean True when the value must be rewritten.
function M.needs_conversion(mode, value, is_encrypted, is_sealed)
	if type(value) ~= "string" or value == "" then return false end
	if type(is_encrypted) ~= "function" then return false end
	local sealed = type(is_sealed) == "function" and is_sealed(value) == true
	if mode == M.MODE_VAULT then return type(is_sealed) == "function" and not sealed end
	local wrapped = sealed or is_encrypted(value) == true
	if mode == M.MODE_ENCRYPT then return not wrapped end
	if mode == M.MODE_DECRYPT then return wrapped end
	return false
end




--- Whether a stored value still has to be sealed by the vault.
--- @param value any
--- @return boolean
function M.needs_seal(value)
	return type(value) == "string" and value ~= "" and not VaultCodec.is_envelope(value)
end

--- Seals one clear or version 1 value under the vault, and proves it: the new
--- envelope must open to the exact text before the old form may be dropped.
--- @param cipher table The driver's text cipher (encrypt, decrypt, legacy_available).
--- @param device_id string The LOCAL device.
--- @param iv_event_id string The row and column identity the cipher logs.
--- @param value string The stored value.
--- @return string|nil sealed nil when it cannot be sealed.
--- @return boolean|nil keep True for a version 1 value this machine's key does
---   not open: rewriting it would lose it, so it stays as it is.
function M.seal(cipher, device_id, iv_event_id, value)
	local plain = value
	if TextCrypto.is_encrypted(value) then
		if not cipher.legacy_available() then return nil end
		plain = cipher.decrypt(value)
		if type(plain) ~= "string" or plain == "" then return nil, true end
	end
	local sealed = cipher.encrypt(device_id, iv_event_id, plain)
	if not M.opens_to(cipher, sealed, plain) then return nil end
	return sealed
end

--- Whether an envelope of the vault opens to exactly what a stored value says.
--- @param cipher table The driver's text cipher.
--- @param sealed any The stored envelope.
--- @param value string The clear or version 1 value it replaces.
--- @return boolean
function M.opens_to(cipher, sealed, value)
	if not VaultCodec.is_envelope(sealed) then return false end
	local plain = value
	if TextCrypto.is_encrypted(value) then plain = cipher.decrypt(value) end
	return type(plain) == "string" and plain ~= "" and cipher.decrypt(sealed) == plain
end




-- ====================================
-- ====================================
-- ======= 3/ SQL Composition =========
-- ====================================
-- ====================================

--- Escapes a value for a single-quoted SQLite literal.
--- @param value any
--- @return string The literal body, WITHOUT its surrounding quotes.
function M.sql_quote(value)
	if type(value) ~= "string" then value = tostring(value == nil and "" or value) end
	return SqliteLiteral.escape(value)
end

--- Seals a new row's texts before it is written, when a vault exists.
--- @param cipher table The driver's text cipher.
--- @param table_name string One of M.SEALED_TABLES.
--- @param device_id string The local device.
--- @param row_id number
--- @param values table Column values, changed in place.
--- @return boolean|nil sealed nil when a text cannot be sealed: the row must not be written.
function M.seal_row(cipher, table_name, device_id, row_id, values)
	if cipher.vault_state() == "absent" then return true end
	for _, spec in ipairs(columns_of(table_name)) do
		local value = values[spec.name]
		if type(value) == "string" and value ~= "" then
			local iv_event_id = M.iv_event_id(row_id, spec.name, table_name)
			local sealed = iv_event_id and cipher.encrypt(device_id, iv_event_id, value)
			if not VaultCodec.is_envelope(sealed) then return nil end
			values[spec.name] = sealed
		end
	end
	return true
end

--- Counts the rows of one table this migration is allowed to touch, so progress
--- can be reported as a fraction rather than as an ever-growing tally.
--- @param device_id string The LOCAL device; foreign rows are never counted.
--- @param table_name string|nil One of M.SEALED_TABLES; the typed rows without it.
--- @return string One SELECT statement.
function M.count_sql(device_id, table_name)
	-- Aliased because the macOS reader addresses columns by name: without it the
	-- column would be called "COUNT(*)" and the row would read back as nil.
	return string.format("SELECT COUNT(*) AS row_count FROM %s WHERE device_id = '%s';",
		table_name or M.TABLE, M.sql_quote(device_id))
end

--- Clears the formatted copy of the typed text for the local device.
--- An encrypt pass runs it first: the columns above are encrypted in place,
--- while this one has no reader that could decrypt it, so it is emptied instead.
--- Idempotent, and a decrypt pass never restores it.
--- @param device_id string The LOCAL device; foreign rows are never touched.
--- @return string One UPDATE statement.
function M.clear_rich_text_sql(device_id)
	return string.format("UPDATE %s SET %s = NULL WHERE device_id = '%s' AND %s IS NOT NULL;",
		M.TABLE, M.RICH_TEXT_COLUMN, M.sql_quote(device_id), M.RICH_TEXT_COLUMN)
end

--- Builds the batch read.
--- `after_id` is an exclusive cursor over the primary key, which is why the
--- statement can never re-read a row it has already returned and why a caller
--- cannot accidentally ask for the whole table.
--- @param device_id string  The LOCAL device.
--- @param after_id  number  Exclusive lower bound on the row id; 0 to start.
--- @param limit     number  Maximum rows to return.
--- @param opts      table|nil { hex = boolean } — hex packs the row into ONE
---   line of hex digits, which is the only delimiter-safe way to read typed text
---   back through a CLI whose output separator can occur inside the text itself.
---   opts.table names one of M.SEALED_TABLES; the typed rows without it.
--- @return string One SELECT statement.
function M.select_batch_sql(device_id, after_id, limit, opts)
	after_id = M.exact_id(after_id)
	if after_id == nil then return nil end
	opts = opts or {}
	local table_name = opts.table or M.TABLE
	local columns = columns_of(table_name)
	local projection
	if opts.hex then
		local fields = { "id" }
		for _, spec in ipairs(columns) do
			fields[#fields + 1] = string.format("COALESCE(hex(%s), '')", spec.name)
		end
		projection = table.concat(fields, string.format(" || '%s' || ", M.ROW_SEPARATOR))
	else
		local fields = { "CAST(id AS TEXT) AS id" }
		for _, spec in ipairs(columns) do
			fields[#fields + 1] = spec.name
		end
		projection = table.concat(fields, ", ")
	end
	return string.format(
		"SELECT %s FROM %s WHERE device_id = '%s' AND id > %d ORDER BY id LIMIT %d;",
		projection, table_name, M.sql_quote(device_id),
		math.floor(tonumber(after_id) or 0), math.floor(tonumber(limit) or M.DEFAULT_BATCH_SIZE))
end

--- Builds the in-place rewrite for ONE row.
--- Only the columns that actually changed are assigned: the aggregates the
--- dashboard computes over — n-grams, counters, WPM, scancodes — are never named
--- by this statement, and encrypting them would cost every query a decryption it
--- does not need.
--- @param device_id   string The LOCAL device.
--- @param row_id      number The row id.
--- @param assignments table  Array of { name = column, value = new value }.
--- @param table_name  string|nil One of M.SEALED_TABLES; the typed rows without it.
--- @return string|nil One UPDATE statement, or nil when nothing changed.
function M.update_row_sql(device_id, row_id, assignments, table_name)
	if not M.exact_id(row_id) or type(assignments) ~= "table" or #assignments == 0 then return nil end
	local sets = {}
	for _, assignment in ipairs(assignments) do
		if not M.is_migratable_column(assignment.name, table_name) then return nil end
		sets[#sets + 1] = string.format("%s = '%s'", assignment.name, M.sql_quote(assignment.value))
	end
	return string.format("UPDATE %s SET %s WHERE device_id = '%s' AND id = %d;",
		table_name or M.TABLE, table.concat(sets, ", "), M.sql_quote(device_id), math.floor(tonumber(row_id) or 0))
end

--- Composes the UPDATE statements of one batch, all or nothing: a single row
--- that yields no statement refuses the whole batch, so a caller can never
--- commit half of what the runner asked for.
--- @param device_id string The LOCAL device.
--- @param updates   table  Array of { id, assignments }.
--- @param table_name string|nil One of M.SEALED_TABLES; the typed rows without it.
--- @return table|nil statements One UPDATE per row, or nil when a row has none.
--- @return any|nil refused_id The id of the first row that produced no statement.
function M.update_statements(device_id, updates, table_name)
	local statements = {}
	for _, update in ipairs(updates) do
		local sql = M.update_row_sql(device_id, update.id, update.assignments, table_name)
		if not sql then return nil, update.id end
		statements[#statements + 1] = sql
	end
	return statements, nil
end

--- Reports whether a column name is one this migration may write.
--- A guard rather than a convenience: a typo'd or caller-supplied column name
--- reaching update_row_sql() would UPDATE an aggregate with an encrypted blob.
--- @param name any
--- @param table_name string|nil One of M.SEALED_TABLES; the typed rows without it.
--- @return boolean
function M.is_migratable_column(name, table_name)
	for _, spec in ipairs(columns_of(table_name or M.TABLE)) do
		if spec.name == name then return true end
	end
	return false
end




-- ==================================
-- ==================================
-- ======= 4/ Value Decoding ========
-- ==================================
-- ==================================

--- Turns the hex form produced by select_batch_sql{hex=true} back into bytes.
--- @param hex any Hex digits, or "" for an absent value.
--- @return string The decoded bytes; "" when the input is not usable hex.
function M.decode_hex(hex)
	if type(hex) ~= "string" or hex == "" then return "" end
	if #hex % 2 ~= 0 or hex:match("^%x+$") == nil then return "" end
	return (hex:gsub("%x%x", function(byte) return string.char(tonumber(byte, 16)) end))
end

--- Splits one line of select_batch_sql{hex=true} output into its fields.
--- @param line any One output line.
--- @param table_name string|nil One of M.SEALED_TABLES; the typed rows without it.
--- @return number|nil id, table|nil { [column] = decoded value }.
function M.parse_hex_row(line, table_name)
	local columns = columns_of(table_name or M.TABLE)
	if type(line) ~= "string" or line == "" then return nil, nil end
	local fields = {}
	for field in (line .. M.ROW_SEPARATOR):gmatch("([^" .. M.ROW_SEPARATOR .. "]*)" .. M.ROW_SEPARATOR) do
		fields[#fields + 1] = field
	end
	local row_id = M.exact_id(fields[1])
	if not row_id or #fields ~= #columns + 1 then return nil, nil end
	local values = {}
	for index, spec in ipairs(columns) do
		values[spec.name] = M.decode_hex(fields[index + 1])
	end
	return row_id, values
end

return M
