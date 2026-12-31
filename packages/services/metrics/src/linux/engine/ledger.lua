--- metrics/engine/ledger.lua

--- ==============================================================================
--- MODULE: Per-Device Metrics Ledger (Linux)
--- DESCRIPTION:
--- Publishes this device's raw metrics events as the append-only SQL ledger
--- macOS and Windows write and import: <config>/metrics/by_device/<id>/ holds
--- device.json and data.sql, in the canonical format of keystats_spec.md §15.5.
--- A Mac or a PC that syncs the metrics folder replays it like any other
--- device's ledger and rebuilds its aggregates from the raw rows.
---
--- FEATURES & RATIONALE:
--- 1. The SQLite store stays the authority. Linux keeps metrics.sqlite in the
---    XDG data folder, which no OS purges, so the ledger is a projection of its
---    committed local rows rather than a second journal: every row with an id
---    above the exported cursor is rendered and appended. One exporter covers
---    the history recorded before the ledger existed and every later flush.
--- 2. Ids order the export. Every raw family takes its id from one reservation
---    counter and a single flush owner commits them in order, so "id above the
---    cursor" never skips a committed row.
--- 3. A divergence rebuilds instead of guessing. When data.sql is missing or
---    its size is not the one recorded with the cursor (a crash between the
---    append and the cursor commit, a sync tool restoring an older copy, a hand
---    edit), the whole file is regenerated beside it and renamed over it once it
---    is flushed and read back whole (journal/ledger_publication.lua). The
---    importers on macOS and Windows verify a prefix digest, so a replaced
---    generation is replayed rather than misread. The at-rest text migration
---    rewrites stored rows, so it requests the same rebuild when it finishes.
--- 4. Canonical framing. One INSERT OR IGNORE per line, device_id and id first,
---    each batch under an « ingest batch » header inside BEGIN/COMMIT, and a
---    « day rollover » marker between batches when the exported date advances:
---    the exact shapes the macOS scanner and the Windows frame index admit.
--- 5. Identity as on the other drivers: the folder whose device.json carries
---    this host's signature (/etc/machine-id) is this device; an unreadable
---    identity refuses the ledger rather than minting a second one. A store
---    recorded before the ledger keeps its "linux-<hostname>" id, so its history
---    stays one device; a new store gets a UUID v4 as on macOS and Windows.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Queries = require("metrics.engine.queries")
local Publication = require("metrics.engine.journal.ledger_publication")
local LedgerVersion = require("metrics.engine.journal.ledger_version")
local ClipboardEvents = require("metrics.engine.capture.clipboard_events")
local SqliteCommand = require("metrics.engine.journal.sqlite_command")

local LOG = "keystats.metrics_ledger"





-- ===============================
-- ===============================
-- ======= 1/ Constants ==========
-- ===============================
-- ===============================

--- Meta key naming the vault folder key whose pass sealed every stored row, once
--- data.sql was regenerated from them.
M.VAULT_META = require("metrics.engine.privacy.vault_data").migration.ledger_meta

--- Rows rendered per export query. One query is one sqlite3 spawn; at a few
--- kilobytes per typing row a batch stays well under a megabyte of SQL text.
M.ROWS_PER_STEP = 500

--- The raw event statements of the shared catalogue, which are the ledger's
--- vocabulary: every driver's cache accepts exactly these tables and columns.
M.RAW_STATEMENTS = {
	"events.typing", "events.app_switch", "events.window_switch", "events.shortcut",
	"events.system", "events.hotstring", "events.session", "events.llm", "events.network", "events.roi",
	"events.window_topo", "events.av",
}

--- Raw tables both Lua drivers render outside the catalogue, with their columns
--- in schema order (keystats.clipboard_events says why it is not catalogued).
M.RAW_TABLES = {
	{ table = "events_clipboard", columns = ClipboardEvents.COLUMNS },
}

--- Meta keys holding the export state, committed together.
M.META = {
	device = "linux_ledger_device",
	cursor = "linux_ledger_cursor",
	date = "linux_ledger_date",
	size = "linux_ledger_size",
	-- How many purge rows the store held when data.sql was last regenerated
	purges = "linux_ledger_purges",
	-- The highest row number of the data.sql being read back into a store that lost it
	restore = "linux_ledger_restore",
	-- No meta row: the name meta_query answers the store's purge row count under
	purge_rows = "linux_ledger_purge_rows",
}

-- The purge rows of every device
local PURGE_ROWS = "events_system WHERE action='metrics_purge'"

--- The one query that reads every ledger meta key: one line per stored key,
--- its key and value JSON-quoted around a tab, so a value holding a NUL or a
--- line break survives the CLI's line framing. Each sqlite3 query is a process
--- of its own (about 4 ms at boot); the four keys used to be four of them.
--- @return string
function M.meta_query()
	local keys = {}
	for _, meta_key in pairs(M.META) do keys[#keys + 1] = "'" .. SqliteCommand.escape_literal(meta_key) .. "'" end
	table.sort(keys)
	return "SELECT json_quote(key) || char(9) || json_quote(value) FROM meta WHERE key IN ("
		.. table.concat(keys, ", ") .. ") UNION ALL SELECT json_quote('" .. M.META.purge_rows
		.. "') || char(9) || json_quote(CAST(count(*) AS TEXT)) FROM " .. PURGE_ROWS .. ";"
end

--- Decodes meta_query()'s lines into { field = value } by M.META's fields.
--- @param lines table|nil Output lines; nil when the query was refused, any
---   other value counted as one malformed answer.
--- @return table recorded Absent and undecodable keys are left nil.
--- @return number malformed Lines that did not decode.
function M.decode_meta(lines)
	-- Not a list of lines (a store breaking the query_rows contract) is malformed.
	if lines ~= nil and type(lines) ~= "table" then return {}, 1 end
	local field_of, recorded, malformed = {}, {}, 0
	for field, meta_key in pairs(M.META) do field_of[meta_key] = field end
	for _, line in ipairs(lines or {}) do
		local quoted_key, quoted_value = line:match("^(\"[^\t]*\")\t(\".*\")$")
		local ok_key, key = pcall(Json.decode, quoted_key or "")
		local ok_value, value = pcall(Json.decode, quoted_value or "")
		local field = ok_key and field_of[key] or nil
		if field and ok_value and type(value) == "string" then recorded[field] = value
		elseif line ~= "" then malformed = malformed + 1 end
	end
	return recorded, malformed
end

-- Enough of a ledger to hold its header, its first batch marker and row start
local FIRST_ROW_BYTES = 8 * LedgerVersion.HEAD_BYTES

local LEGACY_PREFIX = "linux-"
local DATE_PATTERN = "^%d%d%d%d%-%d%d%-%d%d$"
local UUID_PATTERN = "^%x%x%x%x%x%x%x%x%-%x%x%x%x%-4%x%x%x%-[89ab]%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$"





-- ===============================
-- ===============================
-- ======= 2/ Pure Helpers =======
-- ===============================
-- ===============================

--- Formats 16 random bytes as a version-4 UUID.
--- @param bytes string Exactly 16 bytes.
--- @return string uuid
function M.format_uuid(bytes)
	assert(type(bytes) == "string" and #bytes == 16, "a UUID needs 16 random bytes")
	local b = { bytes:byte(1, 16) }
	b[7] = (b[7] % 16) + 64
	b[9] = (b[9] % 64) + 128
	return string.format("%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
		b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15], b[16])
end

--- Whether a name can be a device folder and a device id.
--- @param id any Candidate.
--- @return boolean
function M.is_device_id(id)
	return type(id) == "string" and (id:match(UUID_PATTERN) ~= nil
		or (id:sub(1, #LEGACY_PREFIX) == LEGACY_PREFIX and #id > #LEGACY_PREFIX and #id <= 255
			and not id:find("[^%w%.%-_]")))
end

--- The metrics folder's Git exclusion, as macOS writes it.
M.GITIGNORE = "# Local hot-path log — never commit, never sync. One writer per device.\ntoday.log\n"

--- One SQL value as a literal: quote() stops at a NUL, so a text holding one
--- travels as its exact bytes.
--- @param column string Column name.
--- @return string expression
local function literal_expression(column)
	return string.format("CASE WHEN typeof(%s)='text' AND instr(%s,char(0))>0 THEN 'CAST(X''' || hex(%s) || ''' AS TEXT)' ELSE quote(%s) END",
		column, column, column, column)
end

--- The table a raw catalogue statement inserts into.
--- @param name string Catalogue name such as "events.typing".
--- @return string table_name
local function table_of(name)
	return (name:gsub("^events%.", "events_"))
end

--- Builds the query that renders this device's next rows as ledger statements.
--- Each output line is "<id> <hex date> <hex statement>": the statement can
--- hold a newline inside a literal, which no line framing could carry.
--- @param device_id string Local device id.
--- @param cursor integer Last exported id.
--- @param limit integer Maximum rows.
--- @return string sql
function M.export_query(device_id, cursor, limit)
	assert(M.is_device_id(device_id), "invalid ledger device id")
	assert(type(cursor) == "number" and cursor >= 0 and cursor % 1 == 0, "invalid ledger cursor")
	assert(type(limit) == "number" and limit >= 1 and limit % 1 == 0, "invalid ledger limit")
	local device = "'" .. SqliteCommand.escape_literal(device_id) .. "'"
	local raw = {}
	for _, name in ipairs(M.RAW_STATEMENTS) do raw[#raw + 1] = { table = table_of(name), columns = Queries.params(name) } end
	for _, entry in ipairs(M.RAW_TABLES) do raw[#raw + 1] = entry end
	local parts = {}
	-- Of its own purge rows a device's file holds the newest alone
	local superseded = " AND (action<>'metrics_purge' OR id=(SELECT max(id) FROM events_system"
		.. " WHERE action='metrics_purge' AND device_id=" .. device .. "))"
	for _, entry in ipairs(raw) do
		local columns = entry.columns
		assert(columns[1] == "device_id" and columns[2] == "id", "a ledger statement starts with device_id, id")
		local values = {}
		for index, column in ipairs(columns) do values[index] = literal_expression(column) end
		parts[#parts + 1] = string.format(
			"SELECT id, date, 'INSERT OR IGNORE INTO %s (%s) VALUES (' || %s || ');' AS stmt FROM %s WHERE device_id=%s AND id>%.0f%s",
			entry.table, table.concat(columns, ", "), table.concat(values, " || ', ' || "),
			entry.table, device, cursor, entry.table == "events_system" and superseded or "")
	end
	return "SELECT id || ' ' || hex(coalesce(date,'')) || ' ' || hex(stmt) FROM ("
		.. table.concat(parts, " UNION ALL ") .. string.format(") ORDER BY id LIMIT %d;", limit)
end

local function unhex(text)
	if #text % 2 ~= 0 or text:find("[^%x]") then return nil end
	return (text:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- Decodes the export query's output lines.
--- @param lines table Output lines.
--- @return table|nil rows Array of { id, date, sql }; nil when a line is malformed.
function M.decode_rows(lines)
	local rows = {}
	for _, line in ipairs(lines) do
		local id, date_hex, sql_hex = line:match("^(%d+) (%x*) (%x+)$")
		local date, sql = date_hex and unhex(date_hex), sql_hex and unhex(sql_hex)
		if not id or not date or not sql or sql:find("%z") then return nil end
		rows[#rows + 1] = { id = tonumber(id), date = date, sql = sql }
	end
	return rows
end

--- Frames exported rows as ledger text: one batch per run of rows, a rollover
--- marker between batches whenever the date moves forward.
--- @param rows table Decoded rows in id order.
--- @param state table { cursor, date } Export position before these rows.
--- @param now_ts string Batch header timestamp.
--- @return string text
--- @return integer cursor Last id framed.
--- @return string date Last exported date.
function M.frame(rows, state, now_ts)
	local out, batch = {}, {}
	local cursor, date = state.cursor, state.date
	local batch_from = cursor
	local function close()
		if #batch == 0 then return end
		out[#out + 1] = string.format("\n-- === ingest batch %s (offset %.0f -> %.0f, %d entry(ies)) ===\nBEGIN TRANSACTION;\n%s\nCOMMIT;\n",
			now_ts, batch_from, cursor, #batch, table.concat(batch, "\n"))
		batch, batch_from = {}, cursor
	end
	for _, row in ipairs(rows) do
		assert(row.id > cursor, "ledger rows must follow the cursor in id order")
		local row_date = row.date:match(DATE_PATTERN) and row.date or nil
		if row_date and (date == "" or row_date > date) then
			if date ~= "" then
				close()
				out[#out + 1] = string.format("\n-- === day rollover %s -> %s ===\n", date, row_date)
			end
			date = row_date
		end
		batch[#batch + 1] = row.sql
		cursor = row.id
	end
	close()
	return table.concat(out), cursor, date
end





-- ===================================
-- ===================================
-- ======= 3/ Device Identity ========
-- ===================================
-- ===================================

--- Resolves this device's identity under the metrics folder.
--- @param opts table {
---   metrics_dir string, host_signature string, hostname string, os_version string,
---   legacy_registered fun(id:string):boolean|nil, random_bytes fun(n):string|nil,
---   now_ts string, list fun(path):table|nil,string, read fun(path):string|nil,string }
--- @return table|nil identity { device_id, name, os, os_version, host_signature, created_at, schema_version }
--- @return boolean|string created_or_reason True when this identity is new; the refusal otherwise.
function M.resolve_identity(opts)
	if type(opts.host_signature) ~= "string" or opts.host_signature == "" then
		return nil, "the host signature (/etc/machine-id) is unreadable"
	end
	local by_root = opts.metrics_dir .. "/by_device"
	local entries, list_error = opts.list(by_root)
	if entries == nil then return nil, "cannot list " .. by_root .. ": " .. tostring(list_error) end
	local names = {}
	for _, entry in ipairs(entries) do
		if entry.kind == "directory" then
			names[entry.name] = true
			local raw, status = opts.read(by_root .. "/" .. entry.name .. "/device.json")
			if status ~= "absent" then
				if status ~= "ok" then return nil, "a device identity is unreadable: " .. entry.name end
				local ok, obj = pcall(Json.decode, raw)
				if not ok or type(obj) ~= "table" or type(obj.device_id) ~= "string" or obj.device_id == ""
					or type(obj.host_signature) ~= "string" or obj.host_signature == "" then
					return nil, "a device identity is malformed: " .. entry.name
				end
				if obj.host_signature == opts.host_signature then
					if obj.device_id ~= entry.name or not M.is_device_id(obj.device_id) then
						return nil, "this host's device identity does not match its folder: " .. entry.name
					end
					return obj, false
				end
			end
		end
	end
	local legacy = LEGACY_PREFIX .. opts.hostname
	local device_id
	if M.is_device_id(legacy) and not names[legacy] and opts.legacy_registered(legacy) == true then
		device_id = legacy
	else
		local bytes = opts.random_bytes(16)
		if type(bytes) ~= "string" or #bytes ~= 16 then return nil, "no random bytes for a device id" end
		device_id = M.format_uuid(bytes)
	end
	return {
		device_id = device_id, name = opts.hostname, os = "linux", os_version = opts.os_version or "",
		host_signature = opts.host_signature, created_at = opts.now_ts, schema_version = LedgerVersion.VERSION,
	}, true
end





-- ===================================
-- ===================================
-- ======= 4/ Ledger Exporter ========
-- ===================================
-- ===================================

--- Creates the exporter of one identified device.
--- @param opts table {
---   metrics_dir string, identity table, store { query_rows, get_meta, exec_sql },
---   fs { read_with_status, write, write_new, append, mkdir, size, rename, sync, read_range },
---   digest_stream fun():table|nil,
---   now_ts fun():string, logger table,
---   after_purge fun():boolean, called once data.sql no longer holds what a purge erased }
--- @return table ledger
function M.new(opts)
	assert(type(opts) == "table" and type(opts.identity) == "table", "the ledger needs an identity")
	local identity = opts.identity
	assert(M.is_device_id(identity.device_id), "the ledger needs a safe device id")
	assert(type(opts.after_purge) == "function", "the ledger needs after_purge")
	local store, fs, logger = opts.store, opts.fs, opts.logger
	local folder = opts.metrics_dir .. "/by_device/" .. identity.device_id
	local self = {
		path = folder .. "/data.sql",
		rebuild_path = folder .. "/data.sql.rebuild",
		device_json_path = folder .. "/device.json",
		device_id = identity.device_id,
	}
	-- rebuilding: nil (appending) or { cursor, date, size, publication } of the file being regenerated.
	local state, rebuilding, prepared, failed = nil, nil, false, nil

	--- @param rebuilt boolean|nil True when the whole file was just replaced: it then
	---   holds no row any purge of the store erased.
	local function persist(cursor, date, size, rebuilt)
		local statements = { "BEGIN IMMEDIATE;" }
		for key, value in pairs({ device = self.device_id, cursor = string.format("%.0f", cursor), date = date,
			size = string.format("%.0f", size) }) do
			statements[#statements + 1] = Queries.render("meta.set", "cli_json", { key = M.META[key], value = value })
		end
		if rebuilt then
			statements[#statements + 1] = string.format("INSERT OR REPLACE INTO meta (key, value) SELECT '%s', count(*) FROM %s;",
				M.META.purges, PURGE_ROWS)
		end
		statements[#statements + 1] = "COMMIT;"
		return store.exec_sql(table.concat(statements, "\n")) == true
	end

	--- Whether this store may replace a file it never recorded writing. A new or lost
	--- store must hold the file's first row, unless a purge explains its absence:
	--- regenerating would otherwise drop rows only the file has.
	--- @return boolean allowed
	--- @return boolean|nil lost Whether the store is known not to hold that row.
	local function may_replace(purge_rows)
		local size = fs.size(self.path)
		if purge_rows > 0 or not size then return true end
		-- The first statement follows the header and a batch marker
		local head = fs.read_range(self.path, 0, math.min(size, FIRST_ROW_BYTES))
		if type(head) ~= "string" then return false end
		local name, id, ts = head:match("\nINSERT OR IGNORE INTO ([%w_]+) %b() VALUES %('[^']*', (%d+), '([^']*)'")
		if not name then return true end
		local rows = store.query_rows(string.format("SELECT count(*) FROM %s WHERE id=%s AND ts='%s';", name, id,
			SqliteCommand.escape_literal(ts)))
		if rows == nil then return false end
		return rows[1] == "1", rows[1] == "0"
	end

	local function start_rebuild(reason)
		logger.info(LOG, "Regenerating the metrics ledger of this device (%s).", reason)
		local header = LedgerVersion.header(self.device_id)
		local publication, refusal = Publication.new({ source = self.rebuild_path, destination = self.path,
			folder = folder, digest_stream = opts.digest_stream, fs = fs })
		if not publication then return false, refusal end
		if not fs.write(self.rebuild_path, header) or not publication.append(header) then
			return false, "cannot start the ledger regeneration"
		end
		rebuilding = { cursor = 0, date = "", size = #header, publication = publication }
		return true
	end

	--- Publishes a missing file whole or not at all: a full disk cuts its staging file.
	local function publish_new(path, content)
		local staged = path .. ".tmp"
		return fs.write(staged, content) == true and fs.rename(staged, path) == true
	end

	--- Creates the folder, the identity and the Git exclusion, then decides
	--- whether data.sql can be extended or must be regenerated.
	--- @return boolean ok
	--- @return string|nil reason
	--- @return boolean|nil lost True when the store lost the rows data.sql has: they are
	---   to be read back before this file is written again (ledger_import restore).
	function self:prepare()
		if not fs.mkdir(folder) then return false, "cannot create " .. folder end
		-- The store regenerates this file whenever its size is not the recorded
		-- one, so a ledger of a newer app would be overwritten without this.
		if fs.size(self.path) ~= nil then
			local head = fs.read_range(self.path, 0, math.min(fs.size(self.path), LedgerVersion.HEAD_BYTES))
			if type(head) ~= "string" then return false, "data.sql is unreadable" end
			local refusal = LedgerVersion.refusal(head)
			if refusal then return false, refusal end
		end
		local _, gitignore_status = fs.read_with_status(opts.metrics_dir .. "/.gitignore")
		if gitignore_status == "absent" and not publish_new(opts.metrics_dir .. "/.gitignore", M.GITIGNORE) then
			logger.warn(LOG, "The metrics folder's Git exclusion could not be written.")
		end
		local _, json_status = fs.read_with_status(self.device_json_path)
		if json_status == "absent" then
			local encoded = Json.encode(identity)
			if not publish_new(self.device_json_path, encoded .. "\n") then
				return false, "cannot publish device.json"
			end
		elseif json_status ~= "ok" then
			return false, "device.json is unreadable"
		end
		-- An unreadable or malformed record regenerates the file, as an absent one does.
		local recorded, malformed = M.decode_meta(store.query_rows(M.meta_query()))
		if malformed > 0 then logger.warn(LOG, "The ledger's recorded position is malformed; data.sql is regenerated.") end
		local size = fs.size(self.path)
		local cursor, recorded_size = tonumber(recorded.cursor), tonumber(recorded.size)
		prepared = true
		if recorded.device == self.device_id and cursor and recorded_size and size == recorded_size
			and type(recorded.date) == "string" then
			state = { cursor = cursor, date = recorded.date, size = size }
			-- A tombstone is never deleted: more of them than the file was
			-- regenerated for means it still holds text a purge erased
			if (tonumber(recorded.purge_rows) or 0) <= (tonumber(recorded.purges) or 0) then return true end
		end
		if recorded.device ~= self.device_id then
			-- Half read back, the store holds the first row and not the last
			local allowed, lost = false, true
			if not recorded.restore then allowed, lost = may_replace(tonumber(recorded.purge_rows) or 0) end
			if not allowed then
				prepared = false
				return false, "the store holds none of what data.sql has; the file is kept", lost
			end
		end
		local ok, reason = start_rebuild((size == nil and "no ledger yet")
			or (state and "a purge erased stored text") or "its recorded size does not match")
		if not ok then prepared = false end
		return ok, reason
	end

	--- Discards the current file at the next step and regenerates it from the store.
	function self:request_rebuild()
		if prepared then
			local ok, reason = start_rebuild("stored rows were rewritten")
			if not ok then failed = reason end
		end
	end

	--- Whether the file just replaced is the first without what a purge erased.
	local function covers_new_purge()
		local recorded = M.decode_meta(store.query_rows(M.meta_query()))
		return (tonumber(recorded.purge_rows) or 0) > (tonumber(recorded.purges) or 0)
	end

	--- Takes the finished regeneration one step towards data.sql's place. No row
	--- is added to it any more: the ones committed meanwhile are appended after.
	--- @return string status "more" or "failed"
	--- @return string|nil reason
	local function publish()
		local done = rebuilding
		done.publishing = true
		local status, reason = done.publication.step(done.size)
		if status == "more" then return "more" end
		if status == "failed" then
			failed = reason
			return "failed", failed
		end
		rebuilding = nil
		-- Told before the purge is recorded as covered: a stop in between tells again
		if covers_new_purge() and opts.after_purge() ~= true then
			failed = "the safety copy's refresh could not be recorded"
			return "failed", failed
		end
		if not persist(done.cursor, done.date, done.size, true) then
			failed = "the ledger cursor could not be committed"
			return "failed", failed
		end
		state = { cursor = done.cursor, date = done.date, size = done.size }
		logger.info(LOG, "Metrics ledger regenerated (%d byte(s)).", done.size)
		return "more"
	end

	--- Starts again after a refusal: a full disk or an unreachable share passes,
	--- and the refusal must not outlive it. The whole file is regenerated, which
	--- also covers a requested rebuild the refusal interrupted.
	function self:retry()
		if not failed or not prepared then return end
		failed = nil
		local ok, reason = start_rebuild("retrying after a refusal")
		if not ok then failed = reason end
	end

	--- Exports the next bounded slice of rows.
	--- @return string status "idle", "more" or "failed".
	--- @return string|nil reason
	function self:step()
		if failed then return "failed", failed end
		if not prepared then return "failed", "the ledger was not prepared" end
		if rebuilding and rebuilding.publishing then return publish() end
		local position = rebuilding or state
		local lines = store.query_rows(M.export_query(self.device_id, position.cursor, M.ROWS_PER_STEP))
		if lines == nil then return "failed", "the export query was refused" end
		local rows = M.decode_rows(lines)
		if rows == nil then
			failed = "the export query returned a malformed row"
			return "failed", failed
		end
		if #rows > 0 then
			local text, cursor, date = M.frame(rows, position, opts.now_ts())
			local target = rebuilding and self.rebuild_path or self.path
			if fs.size(target) ~= position.size then
				if rebuilding then
					failed = "the ledger regeneration file changed under the exporter"
					return "failed", failed
				end
				local ok, reason = start_rebuild("data.sql changed outside the exporter")
				if not ok then failed = reason; return "failed", reason end
				return "more"
			end
			if not fs.append(target, text) then return "failed", "cannot append to " .. target end
			local size = position.size + #text
			if fs.size(target) ~= size then
				failed = "the ledger append was not completely written"
				return "failed", failed
			end
			if rebuilding then
				if not rebuilding.publication.append(text) then
					failed = "the ledger regeneration could not be hashed"
					return "failed", failed
				end
				rebuilding = { cursor = cursor, date = date, size = size, publication = rebuilding.publication }
			elseif not persist(cursor, date, size) then
				-- The bytes are in data.sql but the cursor is not: the next prepare
				-- sees the size mismatch and regenerates.
				failed = "the ledger cursor could not be committed"
				return "failed", failed
			else
				state = { cursor = cursor, date = date, size = size }
			end
			if #rows >= M.ROWS_PER_STEP then return "more" end
		end
		if rebuilding then return publish() end
		return "idle"
	end

	--- Diagnostic snapshot.
	function self:status()
		return {
			path = self.path, device_id = self.device_id, failed = failed,
			rebuilding = rebuilding ~= nil, cursor = (rebuilding or state or {}).cursor,
		}
	end

	return self
end

--- @return table ports The file ports of the daemon (journal/ledger_ports.lua).
function M.native_ports() return require("metrics.engine.journal.ledger_ports").native() end

return M
