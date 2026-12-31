--- metrics/engine/ledger_import.lua

--- ==============================================================================
--- MODULE: Foreign Metrics Ledger Import (Linux)
--- DESCRIPTION:
--- Imports the other devices' append-only ledgers
--- (<config>/metrics/by_device/<id>/data.sql, keystats_spec.md §15.5) into
--- metrics.sqlite and rebuilds their aggregates, so a Linux device shows the
--- metrics of the Macs and PCs that sync the same metrics folder, as macOS
--- (export.lua sync_foreign_data_sql) and Windows (ledger catalogue) do.
---
--- FEATURES & RATIONALE:
--- 1. A foreign data.sql runs in the local store, so its text is never
---    executed. Each statement is parsed: only comments, the framing
---    (BEGIN TRANSACTION, COMMIT, PRAGMA foreign_keys = OFF) and
---    `INSERT OR IGNORE INTO events_* (columns) VALUES (literals);` are
---    admitted, every column must be one of the shared schema's for that
---    table, every value a literal (string, number, NULL, blob, or the
---    CAST(X'..' AS TEXT) a NUL-carrying text exports as) and the device_id the
---    folder's own. No subquery, ATTACH or function call can pass, and the
---    admitted rows are re-rendered from their parsed literals.
--- 2. The macOS watermark contract: devices.imported_data_sql_size is the byte
---    offset already applied, always a batch boundary, and
---    imported_data_sql_sha256 the SHA-256 of exactly that prefix. A prefix
---    whose digest no longer matches (a replaced generation, a truncation, a
---    legacy row without a digest) is replayed from byte 0. The file then stands
---    for the whole device: its former rows go in the transaction of the first
---    replayed slice, or a row numbered anew would count twice. A purge is known
---    by its instant, never by its number, so it is applied once. A file cut short
---    by the tool that copies it stands for nothing: it is replayed once whole.
--- 3. Raw and derived land together. The raw slice, its watermark and a pending
---    mark commit in one transaction; once the device is caught up, the
---    derived rebuild (ledger_rebuild) and the mark's removal commit in a
---    second one. A crash between the two leaves the mark, so the rebuild runs
---    at the next catch-up: a dashboard never shows raw rows without their
---    aggregates for longer than one catch-up.
--- 4. Bounded work per tick. The daemon's loop also reads the keyboard, so a
---    step hashes and admits at most a few hundred kilobytes; the digest stream
---    of a verified prefix is kept while the file's identity (inode, size,
---    modification time) is unchanged, so a large first import hashes each
---    byte once. A changed file is re-verified from byte 0, as macOS does.
--- 5. A store that lost this device's rows takes them back from its own data.sql,
---    through the same proof, grammar and slices. The rows recorded since the loss
---    get numbers above the file's in the first slice, and the counts of the file's
---    rows are added to theirs once, in the transaction that removes the mark.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Queries = require("metrics.engine.queries")
local SqliteCommand = require("metrics.engine.journal.sqlite_command")
local LedgerVersion = require("metrics.engine.journal.ledger_version")
local MetricsLedger = require("metrics.engine.ledger")
local Timings = require("core.timing.engine.timings")

local LOG = "keystats.ledger_import"
local PURGE = "'" .. require("metrics.engine.maintenance").TOMBSTONE_ACTION .. "'"





-- ===============================
-- ===============================
-- ======= 1/ Constants ==========
-- ===============================
-- ===============================

--- Bytes hashed per step while a prefix is being verified ([limits] ledger_verify_step_bytes).
M.VERIFY_BYTES_PER_STEP = Timings.count("limits", "ledger_verify_step_bytes")

--- Bytes of new ledger text read per step; a batch larger than this is read
--- whole, since a step that applies nothing makes no progress ([limits] ledger_import_step_bytes).
M.IMPORT_BYTES_PER_STEP = Timings.count("limits", "ledger_import_step_bytes")

--- Meta key marking a device whose raw rows are ahead of its aggregates.
M.PENDING_PREFIX = "linux_ledger_import_pending:"

-- Where an empty store starts numbering its rows (journal/sqlite_writer.lua)
local NEXT_ID_KEY = require("core.fs.engine.sqlite.event_id_policy").LINUX_CURSOR_KEY

--- Meta key of a device with sealed rows no key opens here; its value is the keys
--- that were tried (text_cipher.readable_keys).
M.UNREAD_PREFIX = "linux_ledger_unread:"

local DIGEST_PATTERN = "^" .. string.rep("%x", 64) .. "$"

--- The OS names the shared devices table admits.
local KNOWN_OS = { darwin = true, windows = true, linux = true }





-- ===============================
-- ===============================
-- ======= 2/ Pure Helpers =======
-- ===============================
-- ===============================

--- Whether a folder name can be another device's id: one path component of
--- the characters every driver mints its ids from.
--- @param name any Candidate.
--- @return boolean
function M.is_foreign_device_id(name)
	return type(name) == "string" and #name >= 1 and #name <= 255 and name ~= "." and name ~= ".."
		and not name:find("[^%w%.%-_]")
end

--- The columns of every raw events_* table of the shared schema.
--- @param schema string Text of _shared/metrics/data/db/schema.sql.
--- @return table columns { [table] = { [column] = true } }
function M.raw_columns(schema)
	local out = {}
	for name, body in schema:gmatch("CREATE TABLE IF NOT EXISTS (events_[%w_]+) %((.-)\n%);") do
		local columns = {}
		for line in (body .. "\n"):gmatch("([^\n]*)\n") do
			local column = line:match("^%s*([%a_][%w_]*)%s+%u")
			if column and column ~= "PRIMARY" and column ~= "UNIQUE" and column ~= "CHECK" and column ~= "FOREIGN" then
				columns[column] = true
			end
		end
		assert(columns.device_id and columns.id, "a raw table without device_id and id: " .. name)
		out[name] = columns
	end
	assert(next(out) ~= nil, "the shared schema names no raw table")
	return out
end

--- The offset just past the last "COMMIT;\n" that sits outside a string
--- literal and a comment: the export.lua _last_complete_batch_offset rule.
--- @param chunk string Bytes starting at a batch boundary.
--- @return integer offset 0 when no batch is complete.
function M.last_complete_batch(chunk)
	local find, sub = string.find, string.sub
	local last_commit, i = 0, 1
	while true do
		local at = find(chunk, "[-'\n]", i)
		if not at then return last_commit end
		local ch = sub(chunk, at, at)
		if ch == "-" then
			if sub(chunk, at + 1, at + 1) == "-" then
				local ending = find(chunk, "\n", at + 2, true)
				if not ending then return last_commit end
				i = ending + 1
			else
				i = at + 1
			end
		elseif ch == "'" then
			local close = at
			repeat
				close = find(chunk, "'", close + 1, true)
				if not close then return last_commit end
				local doubled = sub(chunk, close + 1, close + 1) == "'"
				if doubled then close = close + 1 end
			until not doubled
			i = close + 1
		elseif sub(chunk, at + 1, at + 8) == "COMMIT;\n" then
			last_commit, i = at + 8, at + 9
		else
			i = at + 1
		end
	end
end

--- Reads the end of a file, more of it each time, until `judge` has an answer.
--- @param size integer Bytes of the file.
--- @param read fun(offset:integer, length:integer):string|nil
--- @param judge fun(tail:string):any Nil when it needs more of the file.
--- @return any answer Nil too when the file cannot be read.
local function from_the_end(size, read, judge)
	local length, answer = 0, nil
	repeat
		length = math.min(size, math.max(M.IMPORT_BYTES_PER_STEP, 2 * length))
		local tail = read(size - length, length)
		if type(tail) ~= "string" or #tail ~= length then return nil end
		answer = judge(tail)
	until answer ~= nil or length == size
	return answer
end

--- Whether the end of a ledger follows a complete batch: only day markers and blank
--- lines may. A tool that copies the file can leave it cut in a statement.
local function ends_whole(tail)
	local rest = tail:match("^.*\nCOMMIT;\n(.*)$")
	local statement = (rest or tail):gsub("%-%-[^\n]*\n", ""):find("%S")
	if rest or statement then return not statement end
	return nil
end

--- The highest row number of a Linux ledger, which the header of its last batch states.
local function last_row_id(tail)
	local last = nil
	for id in tail:gmatch("\n%-%- === ingest batch [^\n]* %-> (%d+), %d+ entry%(ies%)%) ===\nBEGIN TRANSACTION;\n") do
		last = tonumber(id)
	end
	return last
end

--- Reads one single-quoted SQL string at `pos`, doubled quotes included.
--- @return string|nil quoted Its exact text, quotes included.
--- @return integer|nil next Position after it.
local function read_quoted(chunk, pos)
	local close = pos
	repeat
		close = chunk:find("'", close + 1, true)
		if not close then return nil end
		local doubled = chunk:sub(close + 1, close + 1) == "'"
		if doubled then close = close + 1 end
	until not doubled
	return chunk:sub(pos, close), close + 1
end

--- Reads one SQL literal at `pos`.
--- @return string|nil literal Its exact text.
--- @return integer|nil next Position after it.
local function read_literal(chunk, pos)
	local first = chunk:sub(pos, pos)
	if first == "'" then
		local quoted, after = read_quoted(chunk, pos)
		if not quoted then return nil end
		-- Every driver writes a CR or a NUL as a char() concatenation
		-- (core/fs/engine/sqlite/literal.lua, Windows SQLite_Q): only that form joins literals,
		-- re-rendered as the exact bytes it stores.
		if chunk:sub(after, after + 1) ~= "||" then return quoted, after end
		local parts = { (quoted:sub(2, -2):gsub("''", "'")) }
		while chunk:sub(after, after + 1) == "||" do
			local code = chunk:match("^||char%((%d+)%)", after)
			if code == "0" or code == "13" then
				parts[#parts + 1] = string.char(tonumber(code))
				after = after + #"||char()" + #code
			elseif chunk:sub(after + 2, after + 2) == "'" then
				local next_quoted, next_after = read_quoted(chunk, after + 2)
				if not next_quoted then return nil end
				parts[#parts + 1] = (next_quoted:sub(2, -2):gsub("''", "'"))
				after = next_after
			else
				return nil
			end
		end
		local bytes = table.concat(parts)
		return "CAST(X'" .. (bytes:gsub(".", function(c) return string.format("%02X", c:byte()) end)) .. "' AS TEXT)", after
	end
	for _, pattern in ipairs({
		"^NULL", "^[xX]'%x*'", "^CAST%(X'%x*' AS TEXT%)",
		"^%-?%d+%.%d+[eE][%+%-]?%d+", "^%-?%d+[eE][%+%-]?%d+", "^%-?%d+%.%d+", "^%-?%d+",
	}) do
		local literal = chunk:match(pattern, pos)
		if literal then
			local hex = literal:match("'(%x*)'")
			if hex and #hex % 2 ~= 0 then return nil end
			return literal, pos + #literal
		end
	end
	return nil
end

--- Renders an admitted row. A purge this device already asked at that instant is
--- not inserted again: its trigger would erase the day of the purge on every device.
--- @param names table Column names.
--- @param values table Their literals.
local function render_row(table_name, names, values)
	local into = string.format("INSERT OR IGNORE INTO %s (%s)", table_name, table.concat(names, ", "))
	local value_of = {}
	for index, name in ipairs(names) do value_of[name] = values[index] end
	-- Of the raw tables, events_system alone has an action
	if value_of.action ~= PURGE or not value_of.ts then
		return string.format("%s VALUES (%s);", into, table.concat(values, ", "))
	end
	return string.format("%s SELECT %s WHERE NOT EXISTS (SELECT 1 FROM events_system WHERE device_id=%s AND action=%s AND ts=%s);",
		into, table.concat(values, ", "), values[1], PURGE, value_of.ts)
end

--- Removes the raw rows of a device whose ledger was written again. Its purges stay,
--- out of the numbers a file can use: a row under a kept number would be ignored.
--- @param device_id string
--- @param columns table M.raw_columns() of the shared schema.
--- @return string sql
local function forget_rows(device_id, columns)
	local owner = "device_id='" .. SqliteCommand.escape_literal(device_id) .. "'"
	local out = { string.format("UPDATE events_system SET id=-rowid WHERE %s AND action=%s;", owner, PURGE) }
	for name in pairs(columns) do
		out[#out + 1] = string.format("DELETE FROM %s WHERE %s%s;", name, owner,
			name == "events_system" and " AND action<>" .. PURGE or "")
	end
	return table.concat(out, "\n")
end

--- Moves the rows of a device, and the numbers it will give, above a number.
--- @param device_id string
--- @param columns table M.raw_columns() of the shared schema.
--- @param above integer
--- @return string sql
local function renumber_rows(device_id, columns, above)
	local owner = "device_id='" .. SqliteCommand.escape_literal(device_id) .. "'"
	local out = { string.format("INSERT OR IGNORE INTO meta (key, value) VALUES ('%s', '1');", NEXT_ID_KEY),
		string.format("UPDATE meta SET value=CAST(value AS INTEGER)+%.0f WHERE key='%s';", above, NEXT_ID_KEY) }
	for name in pairs(columns) do
		-- Through negative numbers: no row may take the number of one not moved yet
		out[#out + 1] = string.format("UPDATE %s SET id=-id WHERE %s;", name, owner)
		out[#out + 1] = string.format("UPDATE %s SET id=%.0f-id WHERE %s;", name, above, owner)
	end
	return table.concat(out, "\n")
end

--- Admits a run of complete ledger batches.
--- @param chunk string Ledger text ending at a batch boundary.
--- @param device_id string The folder's device id.
--- @param columns table M.raw_columns() of the shared schema.
--- @return table|nil statements Re-rendered INSERT statements.
--- @return string|nil reason Why the text was refused, with its byte.
function M.admit(chunk, device_id, columns)
	local own = "'" .. SqliteCommand.escape_literal(device_id) .. "'"
	local statements, pos, n = {}, 1, #chunk
	local function refuse(why) return nil, string.format("%s at byte %d", why, pos - 1) end
	while true do
		pos = chunk:find("[^ \t\r\n]", pos) or (n + 1)
		if pos > n then break end
		if chunk:sub(pos, pos + 1) == "--" then
			local ending = chunk:find("\n", pos, true)
			if not ending then return refuse("unterminated comment") end
			pos = ending + 1
		else
			local framing = chunk:match("^BEGIN TRANSACTION;", pos) or chunk:match("^COMMIT;", pos)
				or chunk:match("^PRAGMA foreign_keys = OFF;", pos)
			if framing then
				pos = pos + #framing
			else
				local table_name, list, after = chunk:match("^INSERT OR IGNORE INTO (events_[%w_]+) %(([%w_, ]+)%) VALUES %(()", pos)
				if not table_name then return refuse("statement outside the ledger grammar") end
				local allowed = columns[table_name]
				if not allowed then return refuse("unknown raw table " .. table_name) end
				local names, seen = {}, {}
				for name in (list .. ","):gmatch("%s*([^,]-)%s*,") do
					if not allowed[name] or seen[name] then return refuse("column refused: " .. name) end
					seen[name] = true
					names[#names + 1] = name
				end
				if names[1] ~= "device_id" or names[2] ~= "id" then return refuse("a row must start with device_id, id") end
				local values = {}
				pos = after
				while true do
					local literal, next_pos = read_literal(chunk, pos)
					if not literal then return refuse("value is not a literal") end
					values[#values + 1] = literal
					local comma = chunk:match("^%s*,%s*", next_pos)
					if comma then
						pos = next_pos + #comma
					else
						local close = chunk:match("^%s*%);", next_pos)
						if not close then return refuse("value is not followed by a separator") end
						pos = next_pos + #close
						break
					end
				end
				if #values ~= #names then return refuse("column and value counts differ") end
				if values[1] ~= own then return refuse("a row of another device") end
				if not values[2]:match("^%d+$") then return refuse("an event id is not an integer") end
				statements[#statements + 1] = render_row(table_name, names, values)
			end
		end
	end
	return statements
end





-- ===================================
-- ===================================
-- ======= 3/ Importer ===============
-- ===================================
-- ===================================

--- Creates the importer of the foreign ledgers under one metrics folder.
--- @param opts table {
---   metrics_dir string, local_device_id string, schema string,
---   store { query_rows, exec_sql },
---   fs { list(path), read(path) -> content, status, stat(path) -> { size, ino, mtime }|nil,
---        read_range(path, offset, length) -> string|nil },
---   digest_stream fun():table|nil, rebuild fun(device_id, up_to:integer|nil):string,number
---     (`up_to`: what the rows up to that number add, instead of the whole device),
---   media_rebuild fun(device_id):string, readable_keys fun():string,
---   now_ts fun():string, logger table }
--- @return table importer
function M.new(opts)
	assert(type(opts) == "table" and type(opts.metrics_dir) == "string", "the importer needs a metrics folder")
	local store, fs, logger = opts.store, opts.fs, opts.logger
	local columns = M.raw_columns(opts.schema)
	local by_root = opts.metrics_dir .. "/by_device"
	local self = {}
	-- Per device: the verified prefix { identity, offset, stream } and the
	-- verification in progress { identity, offset, stream, target, digest }.
	local verified, verifying, refused = {}, {}, {}

	local function identity_of(stat)
		return string.format("%s:%s:%s", tostring(stat.ino), tostring(stat.size), tostring(stat.mtime))
	end

	local function warn_once(device_id, reason)
		if refused[device_id] ~= reason then
			refused[device_id] = reason
			logger.warn(LOG, device_id == opts.local_device_id and "This device's ledger %s is not read back: %s."
				or "Foreign ledger %s not imported: %s.", device_id, reason)
		end
	end

	--- The committed watermark of a device: offset and digest; nil when unreadable.
	local function watermark(device_id)
		local lines = store.query_rows(string.format(
			"SELECT imported_data_sql_size || ' ' || hex(coalesce(imported_data_sql_sha256,'')) FROM devices WHERE device_id='%s';",
			SqliteCommand.escape_literal(device_id)))
		if lines == nil then return nil end
		if #lines == 0 then return 0, nil end
		local size, hex = lines[1]:match("^(%d+) (%x*)$")
		if not size then return nil end
		local digest = (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
		return tonumber(size), digest
	end

	--- The meta key of the mark that a device's raw rows are ahead of its aggregates.
	local function mark_key(device_id)
		return device_id == opts.local_device_id and MetricsLedger.META.restore or M.PENDING_PREFIX .. device_id
	end

	--- That mark.
	--- @return string|false|nil mark False without one; nil when the store cannot answer,
	---   which is asked again at the next scan.
	local function mark_of(device_id)
		local lines = store.query_rows(Queries.render("meta.get", "cli_json", { key = mark_key(device_id) }))
		if lines == nil or #lines == 0 then return lines and false end
		-- The catalogue quotes a value as JSON
		local decoded, mark = pcall(Json.decode, lines[1])
		return decoded and type(mark) == "string" and mark or nil
	end

	--- Proves the committed prefix, a bounded slice per call.
	--- @return string state "proved", "more", "replay" (from byte 0) or "failed".
	local function prove(device_id, path, stat, offset, digest)
		local identity = identity_of(stat)
		local known = verified[device_id]
		if known and known.identity == identity and known.offset == offset then return "proved" end
		if offset == 0 then
			local stream = opts.digest_stream()
			if not stream then return "failed" end
			verified[device_id] = { identity = identity, offset = 0, stream = stream }
			return "proved"
		end
		if offset > stat.size or type(digest) ~= "string" or not digest:match(DIGEST_PATTERN) then return "replay" end
		local job = verifying[device_id]
		if not job or job.identity ~= identity or job.target ~= offset or job.digest ~= digest then
			local stream = opts.digest_stream()
			if not stream then return "failed" end
			job = { identity = identity, target = offset, digest = digest, offset = 0, stream = stream }
			verifying[device_id] = job
		end
		local length = math.min(M.VERIFY_BYTES_PER_STEP, job.target - job.offset)
		local bytes = fs.read_range(path, job.offset, length)
		if type(bytes) ~= "string" or #bytes ~= length or not job.stream.update(bytes) then
			verifying[device_id] = nil
			return "failed"
		end
		job.offset = job.offset + length
		if job.offset < job.target then return "more" end
		verifying[device_id] = nil
		if job.stream.digest() ~= digest:lower() then return "replay" end
		verified[device_id] = { identity = identity, offset = offset, stream = job.stream }
		return "proved"
	end

	--- Registers the device and applies one slice of its ledger.
	--- @param replayed boolean True for the first slice of a file that replaces the one imported.
	--- @param own table|nil { up_to, opening }: of this device's own file, the mark of its
	---   rows and what the first slice runs before them.
	--- @return string state "idle", "more" or "failed".
	local function import_slice(device_id, path, stat, offset, descriptor, replayed, own)
		local known = verified[device_id]
		if offset >= stat.size then return "idle" end
		local length = math.min(M.IMPORT_BYTES_PER_STEP, stat.size - offset)
		local chunk, boundary = "", 0
		while true do
			local bytes = fs.read_range(path, offset + #chunk, length)
			if type(bytes) ~= "string" or #bytes ~= length then return "failed" end
			chunk = chunk .. bytes
			boundary = M.last_complete_batch(chunk)
			if boundary > 0 or offset + #chunk >= stat.size then break end
			length = math.min(#chunk, stat.size - offset - #chunk)
		end
		if boundary == 0 then return "idle" end
		if replayed then
			local function read(at, count)
				return at + count <= #chunk and chunk:sub(at + 1, at + count) or fs.read_range(path, at, count)
			end
			if from_the_end(stat.size, read, ends_whole) ~= true then
				warn_once(device_id, "its file is cut short; its rows are kept until the whole file is back")
				return "failed"
			end
			logger.info(LOG, "Foreign ledger %s: the imported prefix is not proved; replaying from byte 0.", device_id)
		end
		chunk = chunk:sub(1, boundary)
		local statements, reason = M.admit(chunk, device_id, columns)
		if not statements then
			warn_once(device_id, "its ledger holds " .. tostring(reason))
			return "failed"
		end
		local stream = known.stream.copy()
		if not stream.update(chunk) then return "failed" end
		local digest = stream.digest()
		if not digest then return "failed" end
		local applied = offset + boundary
		local q = SqliteCommand.escape_literal
		local now_ts = opts.now_ts()
		local now = q(now_ts)
		local script = {
			"BEGIN IMMEDIATE;",
			string.format("INSERT OR IGNORE INTO devices (device_id, name, os, os_version, host_signature, created_at, updated_at) "
				.. "VALUES ('%s','%s','%s','%s','%s','%s','%s');", q(device_id), q(descriptor.name), q(descriptor.os),
				q(descriptor.os_version), q(descriptor.host_signature), q(descriptor.created_at), now),
			replayed and forget_rows(device_id, columns) or own and own.opening or "",
			table.concat(statements, "\n"),
			Queries.render("devices.import_watermark", "cli_json", {
				size = applied, digest = digest, updated_at = now_ts, device_id = device_id }),
			Queries.render("meta.set", "cli_json", { key = mark_key(device_id), value = own and own.up_to or "1" }),
			"COMMIT;",
		}
		if store.exec_sql(table.concat(script, "\n")) ~= true then
			warn_once(device_id, "the store refused its rows")
			return "failed"
		end
		verified[device_id] = { identity = identity_of(stat), offset = applied, stream = stream }
		logger.debug(LOG, "Foreign ledger %s: %d statement(s) applied up to byte %.0f.", device_id, #statements, applied)
		if applied < stat.size then return "more" end
		return "idle"
	end

	--- Rebuilds the aggregates of a caught-up device whose raw rows moved. Of this device,
	--- adds what the rows read back count to what was counted since.
	local function rebuild(device_id)
		local mark = mark_of(device_id)
		if not mark then return "idle" end
		local own = device_id == opts.local_device_id
		local up_to = own and assert(tonumber(mark), "the mark of the rows read back is a row number") or nil
		local ok, sql, unread = pcall(opts.rebuild, device_id, up_to)
		if not ok or type(sql) ~= "string" then
			warn_once(device_id, "its aggregates cannot be rebuilt (" .. tostring(ok and unread or sql) .. ")")
			return "failed"
		end
		-- On its own, for one media row nobody can read refuses them all; and first, for
		-- the mark the second transaction removes asks for both.
		if store.exec_sql("BEGIN IMMEDIATE;\n" .. opts.media_rebuild(device_id) .. "\nCOMMIT;") ~= true then
			warn_once(device_id, "its media keys cannot be counted")
		end
		local unread_key = SqliteCommand.escape_literal(M.UNREAD_PREFIX .. device_id)
		local unread_mark = string.format("DELETE FROM meta WHERE key='%s';\n", unread_key)
		if unread > 0 then
			logger.warn(LOG, "Device %s: %d sealed row(s) no key opens here; the recovery code of its vault opens them.",
				device_id, unread)
			unread_mark = string.format("INSERT OR REPLACE INTO meta(key,value) VALUES('%s','%s');\n", unread_key,
				SqliteCommand.escape_literal(opts.readable_keys()))
		end
		local script = "BEGIN IMMEDIATE;\n" .. sql .. "\n" .. (own and "" or unread_mark)
			.. string.format("DELETE FROM meta WHERE key='%s';\n", SqliteCommand.escape_literal(mark_key(device_id)))
			.. Queries.render("meta.rev_bump", "cli_json") .. "\nCOMMIT;"
		if store.exec_sql(script) ~= true then
			warn_once(device_id, "the store refused its rebuilt aggregates")
			return "failed"
		end
		refused[device_id] = nil
		logger.info(LOG, own and "Read the metrics of this device (%s) back from its data.sql."
			or "Imported the metrics of device %s.", device_id)
		return "rebuilt"
	end

	--- Reads a folder's device.json; nil when it does not name this folder.
	local function descriptor_of(device_id)
		local raw, status = fs.read(by_root .. "/" .. device_id .. "/device.json")
		if status ~= "ok" then return nil, "its device.json is unreadable" end
		local ok, obj = pcall(Json.decode, raw)
		if not ok or type(obj) ~= "table" or obj.device_id ~= device_id then
			return nil, "its device.json does not identify the folder"
		end
		local function text(value) return type(value) == "string" and value or "" end
		-- The devices table admits only these (schema CHECK); INSERT OR IGNORE
		-- would drop another value silently and leave no watermark to advance.
		if not KNOWN_OS[obj.os] then return nil, "its device.json names no known OS" end
		return { name = obj.name == nil and "?" or text(obj.name), os = obj.os,
			os_version = text(obj.os_version), host_signature = text(obj.host_signature),
			created_at = type(obj.created_at) == "string" and obj.created_at or opts.now_ts() }
	end

	--- Why a folder's ledger waits for a newer app; nil when this one reads it.
	local function newer_ledger(path, stat)
		local head = fs.read_range(path, 0, math.min(stat.size, LedgerVersion.HEAD_BYTES))
		-- An unreadable ledger is reported by the proof of its prefix.
		return type(head) == "string" and LedgerVersion.refusal(head) or nil
	end

	--- Asks for another reading of the devices with sealed rows, when this device
	--- holds other keys than at the last one.
	--- @return boolean asked False when the store refused.
	function self:reread()
		return store.exec_sql(string.format("INSERT OR REPLACE INTO meta(key,value) SELECT '%s'||substr(key,%d),'1' FROM meta "
			.. "WHERE substr(key,1,%d)='%s' AND value<>'%s';", M.PENDING_PREFIX, #M.UNREAD_PREFIX + 1, #M.UNREAD_PREFIX,
			M.UNREAD_PREFIX, SqliteCommand.escape_literal(opts.readable_keys()))) == true
	end

	--- Reads this device's own ledger back into a store that lost its rows, one bounded
	--- slice at a time. The caller keeps the exporter away from the file until "done".
	--- @param descriptor table This device's identity.
	--- @return string state "more", "done" or "failed".
	function self:restore(descriptor)
		local device_id = opts.local_device_id
		local path = by_root .. "/" .. device_id .. "/data.sql"
		local stat, mark = fs.stat(path), mark_of(device_id)
		local offset, digest = watermark(device_id)
		if not stat or mark == nil or not offset then return "failed" end
		local own = { up_to = mark, opening = "" }
		if not mark then
			local last = from_the_end(stat.size, function(at, length) return fs.read_range(path, at, length) end, last_row_id)
			if not last then
				warn_once(device_id, "no batch states its last row")
				return "failed"
			end
			own.up_to, own.opening = string.format("%.0f", last), renumber_rows(device_id, columns, last)
			offset, digest = 0, nil
		end
		local state = prove(device_id, path, stat, offset, digest)
		if state == "replay" then
			-- The file changed since: its rows already here are ignored by their numbers
			verified[device_id], verifying[device_id] = nil, nil
			offset = 0
			state = prove(device_id, path, stat, 0, nil)
		end
		if state ~= "proved" then return state end
		local slice = import_slice(device_id, path, stat, offset, descriptor, false, own)
		if slice ~= "idle" then return slice end
		return rebuild(device_id) == "rebuilt" and "done" or "failed"
	end

	--- Advances every foreign device by one bounded slice.
	--- @return string status "idle" (every device caught up) or "more".
	--- @return table rebuilt Device ids whose aggregates were rebuilt.
	function self:step()
		local entries = fs.list(by_root)
		if entries == nil then return "idle", {} end
		table.sort(entries, function(a, b) return a.name < b.name end)
		local status, rebuilt = "idle", {}
		for _, entry in ipairs(entries) do
			local device_id = entry.name
			if entry.kind == "directory" and device_id ~= opts.local_device_id and M.is_foreign_device_id(device_id) then
				local path = by_root .. "/" .. device_id .. "/data.sql"
				local stat = fs.stat(path)
				local descriptor, unidentified
				if stat and stat.size > 0 then descriptor, unidentified = descriptor_of(device_id) end
				if descriptor then unidentified = newer_ledger(path, stat) end
				if unidentified then
					warn_once(device_id, unidentified)
				elseif descriptor then
					local offset, digest = watermark(device_id)
					local state = offset ~= nil and prove(device_id, path, stat, offset, digest) or "failed"
					local replayed = state == "replay"
					if replayed then
						verified[device_id], verifying[device_id] = nil, nil
						state = prove(device_id, path, stat, 0, nil)
						offset = 0
					end
					if state == "more" then
						status = "more"
					elseif state == "proved" then
						local slice = import_slice(device_id, path, stat, offset, descriptor, replayed)
						if slice == "more" then
							status = "more"
						elseif slice == "idle" and rebuild(device_id) == "rebuilt" then
							rebuilt[#rebuilt + 1] = device_id
						end
					end
				end
			end
		end
		return status, rebuilt
	end

	return self
end





-- ===================================
-- ===================================
-- ======= 4/ Native Ports ===========
-- ===================================
-- ===================================

--- The file ports of the daemon: the ledger exporter's, plus stat.
--- @return table ports
function M.native_ports()
	local uv = require("luv")
	local ports = MetricsLedger.native_ports()
	function ports.stat(path)
		local called, stat = pcall(uv.fs_stat, path)
		if not called or type(stat) ~= "table" or stat.type ~= "file" then return nil end
		local mtime = type(stat.mtime) == "table" and string.format("%d.%09d", stat.mtime.sec, stat.mtime.nsec) or ""
		return { size = tonumber(stat.size), ino = stat.ino, mtime = mtime }
	end
	return ports
end

return M
