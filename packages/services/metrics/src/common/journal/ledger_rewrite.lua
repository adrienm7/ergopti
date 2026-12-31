--- common/metrics/engine/journal/ledger_rewrite.lua

--- ==============================================================================
--- MODULE: Ledger Rewrite (Shared)
--- DESCRIPTION:
--- Seals the typed text that an append-only data.sql already holds. The file is
--- copied statement by statement into a stage beside it, with every clear or
--- version 1 value of this device sealed by the metrics vault, then the stage
--- replaces the file in one move.
---
--- WHY IT EXISTS:
--- On macOS data.sql is the store and SQLite its cache: converting the cached
--- rows alone would protect nothing, because the clear rows stay in the synced
--- folder and come back with the next cache. Windows rewrites its own ledger the
--- same way (windows/metrics/engine/privacy/text_migration.ahk) and Linux
--- regenerates the file from its database (linux/metrics/engine/ledger.lua).
---
--- FEATURES & RATIONALE:
--- 1. The original is untouched until the move. A stop at any point leaves it
---    whole, and the state a step returns resumes the copy where it stopped.
--- 2. Appends go on meanwhile. The copy only ever reads complete statements of
---    a growing file, and the owner publishes in the same turn that found
---    nothing left to read, so no appended row can fall between the two.
--- 3. Everything that is not a typing row of this device passes byte for byte:
---    the batch and rollover markers position the journal reader, and another
---    device's rows belong to its key.
--- 4. Fail closed: a typing row this parser does not understand stops the pass
---    instead of being copied in clear under a claim that all is sealed.
--- 5. Read back whole before the move (ledger_check.lua): each statement of the
---    stage must be the ledger's own bytes, or differ only by envelopes that open
---    to exactly the text they replace. The trailing bytes are written once per
---    size, so a flush the owner made of the finished stage stays true.
--- 6. Pure: files, cipher and clock are ports, so a test drives every stop.
--- ==============================================================================

local M = {}

local LedgerCheck = require("metrics.engine.journal.ledger_check")
local Plan = require("metrics.engine.privacy.text_migration_core")
local SqliteLiteral = require("core.fs.engine.sqlite.literal")
local trim = require("core.text.engine.utils_core").trim

--- Bytes read per block.
local REWRITE_BLOCK_BYTES = require("core.timing.engine.timings").count("limits", "ledger_rewrite_block_bytes")

--- Why no step can start: a fixed text, as every other reason.
M.NO_LEDGER = "the ledger is missing"

local INSERT_PREFIX = "^INSERT OR IGNORE INTO ([%w_]+)%s*%("





-- ==============================
-- ==============================
-- ======= 1/ SQL parsing =======
-- ==============================
-- ==============================

--- Position after the string literal that opens at `at`, or nil when it is cut.
local function literal_end(sql, at)
	local from = at + 1
	while true do
		local quote = sql:find("'", from, true)
		if not quote then return nil end
		if sql:byte(quote + 1) ~= 39 then return quote + 1 end
		from = quote + 2
	end
end

--- Position of the `;` ending the statement that starts at `at`, or nil when the
--- text does not hold it yet. Typed text can carry semicolons, quotes and dashes.
--- @param sql string
--- @param at integer
--- @return integer|nil
function M.statement_end(sql, at)
	local from = at
	while true do
		local found = sql:find("['%-;]", from)
		if not found then return nil end
		local byte = sql:byte(found)
		if byte == 59 then return found end
		if byte == 39 then
			from = literal_end(sql, found)
		elseif sql:byte(found + 1) == 45 then
			local line = sql:find("\n", found, true)
			from = line and line + 1 or nil
		else
			from = found + 1
		end
		if not from then return nil end
	end
end

--- Position of the first byte that is neither blank nor in a `--` comment.
local function code_start(sql)
	local at = 1
	while true do
		at = sql:find("%S", at)
		if not at then return #sql + 1 end
		if sql:sub(at, at + 1) ~= "--" then return at end
		local line = sql:find("\n", at, true)
		if not line then return #sql + 1 end
		at = line + 1
	end
end

--- Splits a parenthesised list into its fields and returns the closing position.
--- @param sql string
--- @param open integer Position of the opening parenthesis.
--- @return table|nil fields { { from, to } }, integer|nil close
local function split_list(sql, open)
	local fields, start, depth, from = {}, open + 1, 1, open + 1
	while true do
		local found = sql:find("['(),]", from)
		if not found then return nil end
		local byte = sql:byte(found)
		if byte == 39 then
			from = literal_end(sql, found)
			if not from then return nil end
		else
			if byte == 40 then
				depth = depth + 1
			elseif byte == 41 then
				depth = depth - 1
				if depth == 0 then
					fields[#fields + 1] = { start, found - 1 }
					return fields, found
				end
			elseif depth == 1 then
				fields[#fields + 1] = { start, found - 1 }
				start = found + 1
			end
			from = found + 1
		end
	end
end

local function trimmed(sql, field)
	return trim(sql:sub(field[1], field[2]))
end





-- =======================================
-- =======================================
-- ======= 2/ Statement conversion =======
-- =======================================
-- =======================================

--- The sealed table a statement inserts into.
--- @param head string The statement's first characters.
--- @return table|nil spec Its entry of Plan.SEALED_TABLES, nil for any other statement.
--- @return string|nil reason Set when the statement writes to a sealed table another
---   way, which this parser would miss.
local function sealed_table(head)
	local name = head:match(INSERT_PREFIX)
	if name and Plan.SEALED_TABLES[name] then return Plan.SEALED_TABLES[name] end
	if head:find("^DELETE%s") then return nil end
	for word in head:match("^[^'(]*"):gmatch("[%w_]+") do
		if Plan.SEALED_TABLES[word] then return nil, "unsupported statement on " .. word end
	end
	return nil
end

--- Reads the row an INSERT holds.
--- @param start integer Position of the statement's first word.
--- @return table|nil row { index = { [column] = position }, values = { { from, to } } }
--- @return string|nil reason
local function read_row(sql, start)
	-- A staged statement that lost its row has no list at all to split
	local open = sql:find("(", start, true)
	if not open then return nil, "unreadable row" end
	local names, names_close = split_list(sql, open)
	local values_open = names_close and sql:match("^%s*VALUES%s*()%(", names_close + 1)
	local values = values_open and split_list(sql, values_open)
	if not values or #values ~= #names then return nil, "unreadable row" end
	local index = {}
	for position, field in ipairs(names) do index[trimmed(sql, field)] = position end
	if not index.device_id or not index.id then return nil, "row without an identity" end
	return { index = index, values = values }
end

--- Seals one column of a row.
--- @param target table { sql, row, row_id, device_id, cipher }
--- @param column table An entry of the table's columns.
--- @return string|nil literal The SQL literal to store instead; nil to leave the value.
--- @return integer|string kept 1 for a value this machine's key cannot open, else 0;
---   the reason when the value cannot be read or sealed.
local function seal_column(target, column)
	local position = target.row.index[column.name]
	local literal = position and trimmed(target.sql, target.row.values[position]) or "NULL"
	if literal == "NULL" then return nil, 0 end
	local value = SqliteLiteral.decode(literal)
	if value == nil then return nil, "unreadable " .. column.name end
	if not Plan.needs_seal(value) then return nil, 0 end
	local sealed, keep = Plan.seal(target.cipher, target.device_id, target.row_id .. column.iv_suffix, value)
	if sealed then return "'" .. SqliteLiteral.escape(sealed) .. "'", 0 end
	if keep then return nil, 1 end
	return nil, "a value could not be sealed"
end

--- The values a row must store instead of its own.
--- @return table|nil replaced { [position] = literal }
--- @return integer|string changed Their number, or the reason of a refusal.
--- @return integer|nil kept Version 1 values this machine's key cannot open.
local function replacements(target, spec)
	local replaced, changed, kept = {}, 0, 0
	for _, column in ipairs(spec.columns) do
		local literal, outcome = seal_column(target, column)
		if type(outcome) == "string" then return nil, outcome end
		kept = kept + outcome
		if literal then replaced[target.row.index[column.name]], changed = literal, changed + 1 end
	end
	for _, column in ipairs(spec.cleared) do
		local position = target.row.index[column]
		if position and trimmed(target.sql, target.row.values[position]) ~= "NULL" then
			replaced[position], changed = "NULL", changed + 1
		end
	end
	return replaced, changed, kept
end

--- Writes a statement again with some of its values replaced.
local function splice(sql, values, replaced)
	local out, from = {}, 1
	for position, field in ipairs(values) do
		if replaced[position] then
			out[#out + 1] = sql:sub(from, field[1] - 1)
			if position > 1 then out[#out + 1] = " " end
			out[#out + 1] = replaced[position]
			from = field[2] + 1
		end
	end
	out[#out + 1] = sql:sub(from)
	return table.concat(out)
end

--- Seals the typed text of one statement.
--- @param sql string One complete statement, with the blanks and comments before it.
--- @param device_id string The local device.
--- @param cipher table The driver's text cipher, its vault unlocked.
--- @return string|nil sql The statement to store, nil when it cannot be converted.
--- @return integer|string changed Values sealed, or the reason of the refusal.
--- @return integer|nil kept Version 1 values this machine's key cannot open.
function M.convert(sql, device_id, cipher)
	local start = code_start(sql)
	local spec, unsupported = sealed_table(sql:sub(start, start + 80))
	if unsupported then return nil, unsupported end
	if not spec then return sql, 0, 0 end
	local row, unreadable = read_row(sql, start)
	if not row then return nil, unreadable end
	if SqliteLiteral.decode(trimmed(sql, row.values[row.index.device_id])) ~= device_id then return sql, 0, 0 end
	local row_id = trimmed(sql, row.values[row.index.id])
	local replaced, changed, kept = replacements(
		{ sql = sql, row = row, row_id = row_id, device_id = device_id, cipher = cipher }, spec)
	if not replaced then return nil, changed end
	if changed == 0 then return sql, 0, kept end
	return splice(sql, row.values, replaced), changed, kept
end

--- Whether a stored literal is an envelope that opens to the text of another.
local function opens_to(cipher, sealed, original)
	local value = SqliteLiteral.decode(original)
	return Plan.needs_seal(value) and Plan.opens_to(cipher, SqliteLiteral.decode(sealed), value)
end

--- Whether a staged statement holds everything its source does: the same bytes
--- but for columns now sealed, each opening to the text it replaces, and columns
--- a pass clears.
--- @param sql string The ledger's statement.
--- @param staged string The stage's.
--- @param cipher table The driver's text cipher, its vault unlocked.
--- @return boolean
function M.holds(sql, staged, cipher)
	local start = code_start(sql)
	local spec = sealed_table(sql:sub(start, start + 80))
	if not spec then return false end
	local row, sealed_row = read_row(sql, start), read_row(staged, start)
	if not row or not sealed_row or #row.values ~= #sealed_row.values then return false end
	local replaced = {}
	for _, column in ipairs(spec.columns) do
		local position = row.index[column.name]
		if position then
			local before, after = trimmed(sql, row.values[position]), trimmed(staged, sealed_row.values[position])
			if before ~= after and not opens_to(cipher, after, before) then return false end
			replaced[position] = after
		end
	end
	for _, column in ipairs(spec.cleared) do
		local position = row.index[column]
		if position and trimmed(sql, row.values[position]) ~= "NULL" then replaced[position] = "NULL" end
	end
	return splice(sql, row.values, replaced) == staged
end

--- Reads the row one complete INSERT statement holds, without converting it.
--- @param sql string One statement, with the blanks and comments before it.
--- @return string|nil table_name Nil for any other statement or an unreadable row.
--- @return function|nil literal fn(column) -> the column's SQL literal, nil when absent.
function M.insert_row(sql)
	local start = code_start(sql)
	local name = sql:sub(start, start + 80):match(INSERT_PREFIX)
	local row = name and read_row(sql, start)
	if not row then return nil end
	return name, function(column)
		local position = row.index[column]
		return position and trimmed(sql, row.values[position]) or nil
	end
end

--- Replaces columns of a statement that inserts into one table, on whichever
--- device the row was written.
--- @param sql string One complete statement, with the blanks and comments before it.
--- @param table_name string Every other statement is returned as it is.
--- @param replace function fn(field) -> { [column] = SQL literal }|nil, reason: nil
---   leaves the row; field(name) reads a text column of the row.
--- @return string|nil sql The statement to store, nil when it cannot be converted.
--- @return integer|string changed Values replaced, or the reason of the refusal.
--- @return integer|nil kept Always 0: nothing here depends on a key.
function M.replace_columns(sql, table_name, replace)
	local start = code_start(sql)
	if sql:sub(start, start + 80):match(INSERT_PREFIX) ~= table_name then return sql, 0, 0 end
	local row, unreadable = read_row(sql, start)
	if not row then return nil, unreadable end
	local literals, reason = replace(function(name)
		local position = row.index[name]
		return position and SqliteLiteral.decode(trimmed(sql, row.values[position])) or nil
	end)
	if reason then return nil, reason end
	local replaced, changed = {}, 0
	for column, literal in pairs(literals or {}) do
		replaced[row.index[column]], changed = literal, changed + 1
	end
	if changed == 0 then return sql, 0, 0 end
	return splice(sql, row.values, replaced), changed, 0
end





-- ====================================
-- ====================================
-- ======= 3/ Resumable rewrite =======
-- ====================================
-- ====================================

--- Whether a persisted state can be resumed.
local function is_state(state)
	if type(state) ~= "table" then return false end
	for _, key in ipairs({ "source", "stage", "changed", "kept" }) do
		if type(state[key]) ~= "number" or state[key] < 0 or state[key] % 1 ~= 0 then return false end
	end
	return true
end

--- Puts the finished stage, read back whole, in the ledger's place.
--- @param state table The rewrite's offsets.
--- @param rest string Trailing comments and blanks: the rollover marker is one.
local function publish(files, state, rest)
	local published, reason = files.publish(state.source + #rest, state.stage + #rest)
	if published == "done" then return "done" end
	if published == "wait" then return "more" end
	return "failed", reason
end

--- The conversion of a rewrite, and the check that a staged statement is its result.
--- @return function convert, function same
local function conversion(options)
	-- Another conversion depends on no key: made again, it must give the same bytes
	local own = options.convert
	if own then return own, function(source, staged) return own(source) == staged end end
	local device_id, cipher = options.device_id, options.cipher
	assert(type(device_id) == "string" and device_id ~= "", "a ledger rewrite needs its device")
	return function(sql) return M.convert(sql, device_id, cipher) end,
		function(source, staged) return M.holds(source, staged, cipher) end
end

--- The copy of a ledger into its stage.
--- @param options table The rewrite's.
--- @param state table The rewrite's offsets, advanced here.
--- @param convert function What to do with each statement.
--- @return function copy_until
local function copier(options, state, convert)
	local files = options.files

	--- Copies the statements of `text` that are complete, up to the deadline.
	--- @return integer|nil consumed, string|nil reason
	local function copy(text, deadline)
		local out, consumed, size = {}, 0, 0
		repeat
			local finish = M.statement_end(text, consumed + 1)
			if not finish then break end
			local converted, changed, kept = convert(text:sub(consumed + 1, finish))
			if not converted then return nil, changed end
			out[#out + 1], size, consumed = converted, size + #converted, finish
			state.changed, state.kept = state.changed + changed, state.kept + kept
		until options.now_ms() >= deadline
		if size > 0 then
			if files.write(state.stage, table.concat(out)) ~= true then return nil, "the stage could not be written" end
			state.source, state.stage = state.source + consumed, state.stage + size
		end
		return consumed
	end

	--- Copies statements until the ledger's end or the deadline.
	--- @return string|nil rest What follows the last statement, once the end is reached.
	--- @return string|nil status "more" or "failed" otherwise
	--- @return string|nil reason
	local function copy_until(deadline)
		local text = ""
		while true do
			local block = files.read(state.source + #text, REWRITE_BLOCK_BYTES)
			if type(block) ~= "string" then return nil, "failed", "the ledger could not be read" end
			text = text .. block
			local consumed, reason = copy(text, deadline)
			if not consumed then return nil, "failed", reason end
			text = text:sub(consumed + 1)
			local late = options.now_ms() >= deadline
			if block == "" then
				if late and M.statement_end(text, 1) then return nil, "more" end
				return text
			end
			-- A statement larger than one block keeps reading: a step must progress
			if consumed > 0 and late then return nil, "more" end
		end
	end

	return copy_until
end

--- Starts or resumes the rewrite of one ledger.
--- @param options table {
---   device_id = string, cipher = the driver's text cipher,
---   convert = function|nil: what to do with each statement instead of sealing
---     it, with the results of M.convert; it needs neither device nor cipher,
---   state = table|nil: what state() returned before a stop, for this same ledger,
---   files = {
---     read = function(offset, count) -> string|nil: the ledger's bytes, "" at its end,
---     write = function(offset, text) -> boolean: puts bytes in the stage and reads them back,
---     read_stage = function(offset, count) -> string|nil: the stage's bytes,
---     publish = function(source_size, stage_size) -> "done", "wait" or nil, reason:
---       replaces the ledger by a stage of exactly that size, once every byte
---       written is on disk; "wait" asks for another step, because the flush is
---       running or the ledger grew or is being appended to,
---     discard = function(): removes the stage },
---   now_ms = function, budget_ms = number }
--- @return table rewrite { step, state, cancel }
function M.new(options)
	local files = options.files
	local convert, same = conversion(options)
	for _, name in ipairs({ "read", "write", "read_stage", "publish", "discard" }) do
		assert(type(files[name]) == "function", "a ledger rewrite needs the port " .. name)
	end
	-- Offsets of the ledger bytes copied and of the stage bytes written
	local state = is_state(options.state) and options.state or { source = 0, stage = 0, changed = 0, kept = 0 }
	local copy_until = copier(options, state, convert)
	local rewrite = {}
	local check = LedgerCheck.new({ files = files, statement_end = M.statement_end, block_bytes = REWRITE_BLOCK_BYTES,
		same = same })

	--- Runs one bounded step.
	--- @return string status "more", "done" or "failed"
	--- @return string|nil reason
	function rewrite.step()
		local deadline = options.now_ms() + options.budget_ms
		local rest, status, reason = copy_until(deadline)
		if not rest then return status, reason end
		if code_start(rest) <= #rest then return "failed", "the ledger ends inside a statement" end
		if state.changed > 0 then
			status, reason = check.finish(state.source, state.stage, rest, function() return options.now_ms() >= deadline end)
			if status ~= "done" then return status, reason end
			return publish(files, state, rest)
		end
		-- Nothing to seal: the ledger stays the file it is
		files.discard()
		return "done"
	end

	--- The resume point: { source, stage, changed, kept }, plain data.
	function rewrite.state()
		return { source = state.source, stage = state.stage, changed = state.changed, kept = state.kept }
	end

	--- Abandons the copy; the ledger was never touched.
	function rewrite.cancel() files.discard() end

	return rewrite
end

return M
