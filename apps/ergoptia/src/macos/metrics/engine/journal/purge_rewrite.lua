--- metrics/engine/journal/purge_rewrite.lua

--- ==============================================================================
--- MODULE: Purge Rewrite of data.sql (macOS)
--- DESCRIPTION:
--- Copies this device's ledger into a stage without what a purge erases, then
--- puts the stage in its place. A first pass reads the file into the items of
--- the shared rule, a second one copies what the rule keeps; both work in
--- bounded slices.
---
--- FEATURES & RATIONALE:
--- 1. The shared rule alone decides which batches, rows, day rollover markers
---    and consumed position stay (metrics.engine.maintenance, ledger_survivors).
--- 2. A batch keeps its header and complete framing around its surviving rows,
---    also when it stays empty for its position.
--- 3. Appends go on meanwhile: what was appended is read and judged with the
---    rest, and the stage replaces the file only in the turn that found nothing
---    left to read.
--- 4. Pure: files and clock are ports.
--- ==============================================================================

local M = {}

local Maintenance = require("metrics.engine.maintenance")
local Entries = require("metrics.engine.journal.purge_entries")
local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")

local PURGE_BLOCK_BYTES = require("core.timing.engine.timings").count("limits", "ledger_rewrite_block_bytes")

local BATCH_HEADER = "^%-%- === ingest batch "
local ROLLOVER_HEADER = "^%-%- === day rollover "





-- ===============================
-- ===============================
-- ======= 1/ Reading ============
-- ===============================
-- ===============================

--- @return string comments The blanks and comments before the statement.
--- @return string code The statement from its first word.
local function split(statement)
	local at = 1
	while true do
		at = statement:find("%S", at) or #statement + 1
		if statement:sub(at, at + 1) ~= "--" then break end
		at = (statement:find("\n", at, true) or #statement) + 1
	end
	return statement:sub(1, at - 1), statement:sub(at)
end

--- Names what one statement, with its comments, is for a pass.
--- @param pass table { rollover, comment, pragma, open, close, row }
local function walk(pass, statement)
	local comments, code = split(statement)
	for line in comments:gmatch("[^\n]+") do
		if line:find(BATCH_HEADER) then pass.header = line
		elseif line:find(ROLLOVER_HEADER) then
			-- A batch never committed ends here: the day changed after it
			pass:close()
			pass:rollover(line)
		elseif line:sub(1, 2) == "--" then pass:comment(line) end
	end
	if code:find("^PRAGMA%s") then
		pass:pragma(code)
	elseif code:find("^BEGIN[%s;]") then
		-- A batch never committed is judged and framed like any other
		pass:close()
		pass:open(pass.header)
		pass.header = nil
	elseif code:find("^COMMIT%s*;") then
		pass:close()
	else
		pass:row(code)
	end
end

--- Hands the statements between the pass's position and `limit` to it.
--- @return string status "more", "end" (nothing left but pass.rest) or "failed".
local function read_statements(job, pass, limit)
	while true do
		local from = pass.offset + #pass.rest
		local wanted = limit and math.min(PURGE_BLOCK_BYTES, limit - from) or PURGE_BLOCK_BYTES
		-- A refused read answers nil: it is not the end of the file
		local block = ""
		if wanted > 0 then block = job.files.read(from, wanted) end
		if type(block) ~= "string" then return "failed" end
		local text, at = pass.rest .. block, 0
		while true do
			local finish = LedgerRewrite.statement_end(text, at + 1)
			if not finish then break end
			walk(pass, text:sub(at + 1, finish))
			at = finish
			if job.now_ms() >= job.deadline then break end
		end
		pass.offset, pass.rest = pass.offset + at, text:sub(at + 1)
		if block == "" and at == 0 then return "end" end
		if job.now_ms() >= job.deadline then return "more" end
	end
end





-- ===============================
-- ===============================
-- ======= 2/ First pass =========
-- ===============================
-- ===============================

local Scan = {}
Scan.__index = Scan

function Scan:rollover() self.items[#self.items + 1] = { rollover = true } end
function Scan:comment() end
function Scan:pragma() end
function Scan:close() self.batch = nil end

function Scan:open()
	self.batch = { batch = true, entries = {} }
	self.items[#self.items + 1] = self.batch
end

function Scan:row(code)
	local entry, purge = Entries.statement(code)
	if purge then self.purges[#self.purges + 1] = purge end
	local list = self.batch and self.batch.entries or self.items
	list[#list + 1] = entry
end





-- ===============================
-- ===============================
-- ======= 3/ Second pass ========
-- ===============================
-- ===============================

local Copy = {}
Copy.__index = Copy

--- @return any answer The rule's answer for the next item.
function Copy:answer()
	self.index = self.index + 1
	self.used[self.index] = self.stays[self.index]
	return self.stays[self.index]
end

function Copy:rollover(line)
	if self:answer() then self.out[#self.out + 1] = "\n" .. line .. "\n" end
end

function Copy:comment(line) self.out[#self.out + 1] = line .. "\n" end
function Copy:pragma(code) self.out[#self.out + 1] = code .. "\n" end

function Copy:open(header)
	local stays = self:answer()
	self.batch = { header = header, index = self.index, stays = stays, count = 0, kept = {} }
end

--- @return string text What the open batch becomes. Changes nothing.
function Copy:framed()
	local batch = self.batch
	if not batch or not batch.stays.batch then return "" end
	local lines = { batch.header and "\n" .. batch.header or "", "BEGIN TRANSACTION;" }
	for _, code in ipairs(batch.kept) do lines[#lines + 1] = code end
	lines[#lines + 1] = "COMMIT;\n"
	return table.concat(lines, "\n")
end

function Copy:close()
	self.out[#self.out + 1] = self:framed()
	self.batch = nil
end

function Copy:row(code)
	local batch = self.batch
	if batch then
		batch.count = batch.count + 1
		if batch.stays.entries[batch.count] then batch.kept[#batch.kept + 1] = code end
	elseif self:answer() then
		self.out[#self.out + 1] = "\n" .. code .. "\n"
	end
end

local function new_copy()
	return setmetatable({ offset = 0, rest = "", index = 0, out = {}, used = {} }, Copy)
end





-- ===============================
-- ===============================
-- ======= 4/ Publishing =========
-- ===============================
-- ===============================

--- Whether two answers of the rule are the same.
local function same(a, b)
	if type(a) ~= "table" then return a == b end
	if a.batch ~= b.batch or #a.entries > #b.entries then return false end
	for index, stays in ipairs(a.entries) do
		if b.entries[index] ~= stays then return false end
	end
	return true
end

--- Whether the rule's answers drop anything.
local function drops(stays)
	for _, answer in ipairs(stays) do
		if answer == false then return true end
		if type(answer) == "table" then
			if not answer.batch then return true end
			for _, kept in ipairs(answer.entries) do
				if not kept then return true end
			end
		end
	end
	return false
end

--- Asks the shared rule about everything read, what follows the last complete
--- statement included. A copy made with other answers starts again.
local function judge(job)
	local scan = job.scan
	local items, walked = scan.items, #scan.items
	local comments, unfinished = split(scan.rest)
	for line in comments:gmatch("[^\n]+") do
		if line:find(ROLLOVER_HEADER) then scan:rollover() end
	end
	if unfinished ~= "" then items[#items + 1] = { unparsable = true } end
	job.stays = Maintenance.ledger_survivors(items, scan.purges, false)
	job.changed = drops(job.stays)
	-- Read again as items once the statement they precede is complete
	for index = #items, walked + 1, -1 do items[index] = nil end
	job.judged = scan.offset + #scan.rest
	for index, answer in ipairs(job.copy.used) do
		if not same(answer, job.stays[index]) then
			job.files.discard()
			job.copy, job.written, job.high = new_copy(), 0, 0
			break
		end
	end
	job.copy.stays = job.stays
	-- The batch still open may have more rows than when its copy began
	local batch = job.copy.batch
	if batch then batch.stays = job.stays[batch.index] end
end

--- Writes what the slice copied at the stage's end.
local function write_out(job)
	local text = table.concat(job.copy.out)
	job.copy.out = {}
	if text == "" then return true end
	if job.files.write(job.written, text) ~= true then return false end
	job.written = job.written + #text
	job.high = math.max(job.high, job.written)
	job.tail = nil
	return true
end

--- What follows the last statement copied: the open batch, then the markers and
--- the unfinished statement the rule keeps.
local function ending(job)
	local text = job.copy:framed()
	local comments, code = split(job.copy.rest)
	local index = job.copy.index
	for line in comments:gmatch("[^\n]+") do
		if line:find(ROLLOVER_HEADER) then
			index = index + 1
			if job.stays[index] then text = text .. "\n" .. line .. "\n" end
		end
	end
	if job.stays[index + 1] then text = text .. code end
	return text
end

--- @return string status "wait", "done" or "failed"
--- @return string|nil reason
local function publish(job)
	if not job.tail then
		local text = ending(job)
		-- The stage cannot be shortened: a shorter ending is padded with blank lines
		text = text .. string.rep("\n", math.max(0, job.high - job.written - #text))
		if text ~= "" and job.files.write(job.written, text) ~= true then return "failed", "the stage could not be written" end
		job.tail = { size = job.written + #text }
		job.high = math.max(job.high, job.tail.size)
	end
	local published, reason = job.files.publish(job.judged, job.tail.size)
	if published == "done" then return "done" end
	if published == "wait" then return "wait" end
	return "failed", reason
end

--- One slice of the first pass.
local function scan_step(job)
	local before = job.scan.offset + #job.scan.rest
	local status = read_statements(job, job.scan)
	if status == "failed" then return "failed", "the ledger could not be read" end
	if status == "more" then return "more" end
	if job.scan.offset + #job.scan.rest ~= before then job.tail = nil end
	judge(job)
	return "more"
end

--- One slice of the second pass, then of the publication.
local function copy_step(job)
	-- Nothing to drop: nothing is copied, unless more was appended since
	if not job.changed and job.copy.index == 0 and job.files.read(job.judged, 1) == "" then
		return job.is_idle() and "unchanged" or "wait"
	end
	local status = read_statements(job, job.copy, job.judged)
	if status == "failed" then return "failed", "the ledger could not be read" end
	if not write_out(job) then return "failed", "the stage could not be written" end
	if status == "more" then return "more" end
	if not job.is_idle() then return "wait" end
	-- Appended since it was judged: read it and judge again
	if job.files.read(job.judged, 1) ~= "" then
		job.judged, job.tail = nil, nil
		return "more"
	end
	if not job.changed then return "unchanged" end
	return publish(job)
end

--- One slice.
local function step(job)
	job.deadline = job.now_ms() + job.budget_ms
	if not job.judged then return scan_step(job) end
	return copy_step(job)
end

--- Reads only the tombstones a ledger holds, in bounded slices.
--- @param options table { files = { read }, now_ms = function, budget_ms = number }
--- @return table reader { step() -> "more"|"done"|"failed", purges }
function M.tombstones(options)
	local job = { files = options.files, now_ms = options.now_ms }
	local pass = { offset = 0, rest = "", purges = {} }
	local function skip() end
	pass.rollover, pass.comment, pass.pragma, pass.open, pass.close = skip, skip, skip, skip, skip
	function pass:row(code)
		if not code:find("'" .. Maintenance.TOMBSTONE_ACTION .. "'", 1, true) then return end
		local _, purge = Entries.statement(code)
		if purge then self.purges[#self.purges + 1] = purge end
	end
	return { step = function()
		job.deadline = job.now_ms() + options.budget_ms
		local status = read_statements(job, pass)
		if status == "end" then return "done", pass.purges end
		return status
	end }
end

--- Starts the rewrite of one ledger.
--- @param options table {
---   files = { read(offset, count), write(offset, text), publish(source_size,
---     stage_size), discard() },
---   purges = table: every known tombstone { ts, utc, utc_offset_min },
---   is_idle = function, now_ms = function, budget_ms = number }
--- @return table rewrite { step() -> "more"|"wait"|"done"|"unchanged"|"failed", reason }
function M.new(options)
	local scan = setmetatable({ offset = 0, rest = "", items = {}, purges = {} }, Scan)
	for _, purge in ipairs(options.purges) do scan.purges[#scan.purges + 1] = purge end
	local job = { files = options.files, is_idle = options.is_idle, now_ms = options.now_ms,
		budget_ms = options.budget_ms, scan = scan, copy = new_copy(), written = 0, high = 0 }
	return { step = function() return step(job) end }
end

return M
