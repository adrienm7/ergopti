--- metrics/engine/journal/id_restarts.lua

--- ==============================================================================
--- MODULE: Row Numbers That Restarted In data.sql (macOS)
--- DESCRIPTION:
--- Until version 7c1baaf16d, a cache that was lost numbered its rows from 1 again.
--- The ledger then holds two generations of rows under the same ids, and every
--- cache built from it drops the later ones. This writes the ledger again with
--- one id per row.
---
--- FEATURES & RATIONALE:
--- 1. A generation starts with the first batch that goes back to an id already
---    seen. Its ids move above the highest one before it, in every table at once,
---    since one counter numbers them all.
--- 2. A lost cache also counted the journal of the day again. A later row goes only
---    when an earlier generation holds the same row in all but its id; two equal
---    rows of one generation are two rows.
--- 3. A batch appended twice is no restart. Everything else passes byte for byte.
--- 4. The copy is read back whole before it replaces anything.
--- 5. Pure: files, clock and cipher are ports.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")
local Literal = require("core.fs.engine.sqlite.literal")
local Plan = require("metrics.engine.privacy.text_migration_core")
local Statements = require("metrics.engine.journal.ledger_statements")

local UNREADABLE = "a row could not be read"

--- The constants of FNV-1a over 64 bits.
local FNV_OFFSET, FNV_PRIME = 0xcbf29ce484222325, 0x100000001b3





-- =============================
-- =============================
-- ======= 1/ Rows =============
-- =============================
-- =============================

--- Reads the numbered row of this device a statement inserts.
--- @return table|nil row { name, id, ts, literal }, nil for any other statement.
--- @return boolean|nil unreadable
local function row_of(code, device_id)
	if not code:find("^INSERT[^'(]-%sevents_") then return nil end
	local name, literal = LedgerRewrite.insert_row(code)
	if not name then return nil, true end
	if Literal.decode(literal("device_id")) ~= device_id then return nil end
	local id, ts = math.tointeger(tonumber(literal("id"))), Literal.decode(literal("ts") or "NULL")
	if not id or type(ts) ~= "string" then return nil, true end
	return { name = name, id = id, ts = ts, literal = literal }
end

--- The names of the columns a statement fills, in order.
local function columns_of(code)
	return code:match("^[^(]+(%b())"):gmatch("[%w_]+")
end

--- Writes a row again under another id.
local function numbered(code, row, id)
	local values = {}
	for column in columns_of(code) do
		values[#values + 1] = column == "id" and tostring(id) or row.literal(column)
	end
	return string.format("%s VALUES (%s);", code:match("^[^(]+%b()"), table.concat(values, ", "))
end

--- Whether a statement holds this one row and nothing else.
local function is_whole(code, row)
	return (numbered(code, row, row.id):gsub("%s", "")) == (code:gsub("%s", ""))
end

--- A decoded value as text, its names in one order: the encoder fixes none.
local function ordered(value)
	local text = tostring(value)
	if type(value) == "table" then
		local parts = {}
		for name, one in pairs(value) do parts[#parts + 1] = ordered(name) .. ordered(one) end
		table.sort(parts)
		text = table.concat(parts)
	end
	-- Its length first, or a text could imitate what follows it
	return type(value) .. #text .. ":" .. text
end

--- A text to compare: two JSON texts that say the same are the same.
local function canonical(text)
	if not text:find("^[%[{]") then return text end
	local ok, value = pcall(Json.decode, text)
	return ok and type(value) == "table" and ordered(value) or text
end

--- What tells two rows apart: their sealed texts, which only compare once open,
--- and everything else but the id and the copies a vault clears.
--- @return string key
--- @return table texts Stored values of the sealed columns.
local function identity(code, row)
	local sealed, skipped, parts, texts = Plan.SEALED_TABLES[row.name] or { columns = {}, cleared = {} }, { id = true }, { row.name }, {}
	for _, column in ipairs(sealed.columns) do
		skipped[column.name] = true
		texts[#texts + 1] = Literal.decode(row.literal(column.name) or "NULL") or row.literal(column.name) or ""
	end
	for _, column in ipairs(sealed.cleared) do skipped[column] = true end
	for column in columns_of(code) do
		if not skipped[column] then
			local literal = row.literal(column)
			parts[#parts + 1] = column .. "=" .. canonical(Literal.decode(literal) or literal)
		end
	end
	return table.concat(parts, "\0"), texts
end





-- ==================================
-- ==================================
-- ======= 2/ First reading =========
-- ==================================
-- ==================================

--- Follows the batches of a ledger. A row outside a batch is one of its own.
local function follow(pass, statement)
	local comments, code = Statements.split(statement)
	if code:find("^BEGIN[%s;]") then
		pass:open()
	elseif code:find("^COMMIT%s*;") then
		pass:commit()
	else
		local row, unreadable = row_of(code, pass.device_id)
		if unreadable then pass.unreadable = true end
		if row then
			local loose = not pass.batch
			if loose then pass:open() end
			code = pass:row(row, code) or ""
			if loose then pass:commit() end
		end
	end
	if pass.out then pass.out[#pass.out + 1] = comments .. code end
end

--- Adds a text to the digest of the ones before it (FNV-1a, eight bytes at a time).
--- @param sum integer|nil Nil before the first.
--- @return integer sum
local function digest(sum, text)
	sum = sum or FNV_OFFSET
	-- Its length first, then blank bytes up to a whole number of eight
	local whole = string.pack("<!8s4Xi8", text)
	for at = 1, #whole, 8 do sum = (sum ~ (string.unpack("<i8", whole, at))) * FNV_PRIME end
	return sum
end

local Look = {}
Look.__index = Look

function Look:open()
	-- A batch cut before its end numbered nothing
	if self.batch then self.kept[self.at] = self.base end
	self.at = self.at + 1
	self.batch = {}
end

function Look:row(row, code)
	local batch = self.batch
	self.rows = self.rows + 1
	batch.mark = digest(batch.mark, code)
	batch.low = math.min(batch.low or row.id, row.id)
	batch.high = math.max(batch.high or row.id, row.id)
	if batch.ts == nil or row.ts < batch.ts then batch.ts = row.ts end
	return code
end

function Look:commit()
	local batch = self.batch
	self.batch = nil
	local mark = batch and batch.mark
	if not mark then return end
	if self.seen[mark] then
		self.kept[self.at] = self.seen[mark]
		return
	end
	if batch.low <= self.high then
		self.base, self.high = self.base + self.high, 0
		self.starts[#self.starts + 1] = { at = self.at, base = self.base, since = batch.ts }
	end
	self.seen[mark] = self.base
	self.high = math.max(self.high, batch.high)
	local generation = self.starts[#self.starts]
	if generation and batch.ts < generation.since then generation.since = batch.ts end
end

--- @return table look { rows, starts = the generations after the first { at = its
---   first batch, base = what its ids gain, since = its first instant }, kept =
---   { [batch] = base of a batch that follows no generation } }
local function new_look(device_id)
	return setmetatable({ each = follow, device_id = device_id, offset = 0, rest = "", at = 0, rows = 0, base = 0,
		high = 0, starts = {}, kept = {}, seen = {} }, Look)
end

--- Why a ledger read to its end cannot be written again, or nil.
local function refusal(look)
	if look.unreadable then return UNREADABLE end
	local _, code = Statements.split(look.rest)
	if look.batch or code ~= "" or not (look.rest == "" or look.rest:sub(-1) == "\n") then
		return "its last batch is cut"
	end
	return nil
end





-- ===========================
-- ===========================
-- ======= 3/ Copy ===========
-- ===========================
-- ===========================

local Copy = {}
Copy.__index = Copy

function Copy:open()
	self.at = self.at + 1
	local starts, following = self.look.starts, math.max(self.generation, 1)
	while starts[following] and starts[following].at <= self.at do following = following + 1 end
	if following ~= self.generation then
		-- What the generation that ends holds is there for the next ones only
		for _, one in ipairs(self.fresh) do
			self.pool[one.key] = self.pool[one.key] or {}
			table.insert(self.pool[one.key], one)
		end
		self.fresh, self.generation, self.since = {}, following, nil
		for later = following, #starts do
			if self.since == nil or starts[later].since < self.since then self.since = starts[later].since end
		end
	end
	local kept = self.look.kept[self.at]
	self.batch = { base = kept or following > 1 and starts[following - 1].base or 0, is_kept = kept ~= nil }
end

function Copy:commit() self.batch = nil end

--- The text a stored value holds, nil when no key opens it here.
function Copy:opened(value)
	local plain = value == "" and value or self.cipher.decrypt(value, true)
	if plain ~= "" or value == "" then return canonical(plain) end
	if self.cipher.is_locked() then self.locked = true end
	return nil
end

--- Whether an earlier generation holds this row, once for each time it is asked.
function Copy:is_repeated(key, texts)
	for _, one in ipairs(self.pool[key] or {}) do
		local same = one.matched ~= self.generation
		for index, text in ipairs(texts) do
			local left, right = text, one.texts[index]
			if same and left ~= right then
				left, right = self:opened(left), self:opened(right)
				same = left ~= nil and left == right
			end
		end
		if same then
			one.matched = self.generation
			return true
		end
	end
	return false
end

function Copy:row(row, code)
	local batch = self.batch
	-- A statement of several rows names the first one only
	if not is_whole(code, row) then
		self.unreadable = true
		return nil
	end
	-- A copy of a batch loses the rows the batch lost
	local id = row.name .. " " .. row.id + batch.base
	local is_repeated = self.gone[id]
	local is_awaited = self.since ~= nil and row.ts >= self.since
	if not batch.is_kept and (self.generation > 1 or is_awaited) then
		local key, texts = identity(code, row)
		is_repeated = self:is_repeated(key, texts)
		if is_awaited and not is_repeated then self.fresh[#self.fresh + 1] = { key = key, texts = texts } end
	end
	if is_repeated then
		self.gone[id], self.dropped = true, self.dropped + 1
		return nil
	end
	if batch.base == 0 then return code end
	self.renumbered = self.renumbered + 1
	return numbered(code, row, row.id + batch.base)
end

local function new_copy(job)
	return setmetatable({ each = follow, device_id = job.look.device_id, cipher = job.cipher, look = job.look,
		offset = 0, rest = "", at = 0, generation = 0, gone = {}, out = {}, pool = {}, fresh = {},
		dropped = 0, renumbered = 0 }, Copy)
end





-- ============================
-- ============================
-- ======= 4/ Steps ===========
-- ============================
-- ============================

--- Reads the ledger, first alone, then for what was appended since.
local function look_step(job)
	local status = Statements.read(job, job.look)
	if status == "failed" then return "failed", "the ledger could not be read" end
	if status == "more" then return "more" end
	if #job.look.starts == 0 and not job.copy then return "healthy" end
	local reason = refusal(job.look)
	if reason then return "failed", reason end
	job.copy = job.copy or new_copy(job)
	-- A row judged as one of its generation cannot change it afterwards
	job.found = job.found or #job.look.starts
	if job.found ~= #job.look.starts then return "failed", "the numbers restarted meanwhile" end
	job.read_to = job.look.offset + #job.look.rest
	return "more"
end

local function write_out(job)
	local text = table.concat(job.copy.out)
	job.copy.out = {}
	if text == "" then return true end
	if job.files.write(job.written, text) ~= true then return false end
	job.written = job.written + #text
	return true
end

--- Copies what was read, then its last markers.
local function copy_step(job)
	local copy = job.copy
	local status = Statements.read(job, copy, job.read_to)
	if status == "failed" then return "failed", "the ledger could not be read" end
	if copy.unreadable then return "failed", UNREADABLE end
	if copy.locked then return "failed", "the vault is locked" end
	if status == "end" then
		copy.out[#copy.out + 1] = copy.rest
		copy.offset, copy.rest = job.read_to, ""
		job.copied_to = job.read_to
	end
	if not write_out(job) then return "failed", "the stage could not be written" end
	return "more"
end

--- Reads the stage back: one generation, and every row that stays.
local function check_step(job)
	job.check = job.check or new_look(job.look.device_id)
	local status = Statements.read({ files = { read = job.files.read_stage }, now_ms = job.now_ms, deadline = job.deadline },
		job.check)
	if status == "failed" then return "failed", "the stage could not be read" end
	if status == "more" then return "more" end
	if refusal(job.check) or #job.check.starts > 0 or job.check.rows ~= job.look.rows - job.copy.dropped
		or job.check.offset + #job.check.rest ~= job.written then
		return "failed", "the stage does not hold every row"
	end
	job.checked_to = job.written
	return "more"
end

--- One slice.
local function step(job)
	job.deadline = job.now_ms() + job.budget_ms
	if not job.read_to then return look_step(job) end
	if job.copied_to ~= job.read_to then return copy_step(job) end
	if job.checked_to ~= job.written then return check_step(job) end
	if not job.is_idle() then return "wait" end
	-- Appended since it was read
	local more = job.files.read(job.read_to, 1)
	if more == nil then return "failed", "the ledger could not be read" end
	if more ~= "" then
		job.read_to = nil
		return "more"
	end
	return job.files.publish(job.read_to, job.written, job.check.high)
end

--- Starts the repair of one ledger.
--- @param options table { device_id = string,
---   files = { read(offset, count), read_stage(offset, count), write(offset, text),
---     publish(source_size, stage_size, highest_id) -> "done"|"wait"|"failed", reason },
---   cipher = { decrypt = function, is_locked = function },
---   is_idle = function, now_ms = function, budget_ms = number }
--- @return table repair { step() -> "more"|"wait"|"healthy"|"done"|"failed", reason;
---   counts() -> renumbered, dropped }
function M.new(options)
	local job = { files = options.files, cipher = options.cipher, is_idle = options.is_idle, now_ms = options.now_ms,
		budget_ms = options.budget_ms, look = new_look(options.device_id), written = 0 }
	return { step = function() return step(job) end,
		has_started = function() return job.copy ~= nil end,
		counts = function() return job.copy.renumbered, job.copy.dropped end }
end

return M
