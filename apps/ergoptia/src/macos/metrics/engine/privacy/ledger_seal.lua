--- metrics/engine/privacy/ledger_seal.lua

--- ==============================================================================
--- MODULE: Is data.sql Sealed (macOS)
--- DESCRIPTION:
--- Reads this Mac's data.sql to say whether every typed text in it is sealed. The
--- cache records it, but with the metrics off a cache that is gone or broken says
--- nothing, and nothing repairs it.
---
--- FEATURES & RATIONALE:
--- 1. Only a whole envelope in every sealed column counts. A row of another
---    device, a statement of another form or one cut short is not sealed: the
---    answer decides whether the file may enter a folder a cloud service reads.
--- 2. Read in bounded slices, so the first question starts the reading and is
---    answered no. The answer stands while the file stays the same.
--- 3. Nothing it reads reaches a message.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Scheduler = require("core.events.timer_scheduler")
local LedgerScrub = require("core.fs.adapters.ledger_scrub")
local SqliteLiteral = require("core.fs.engine.sqlite.literal")
local Timings = require("core.timing.engine.timings")
local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")
local Plan = require("metrics.engine.privacy.text_migration_core")
local VaultCodec = require("metrics.engine.privacy.vault_codec")

local LOG = "metrics.engine.privacy.ledger_seal"

local SEAL_BLOCK_BYTES = Timings.count("limits", "ledger_rewrite_block_bytes")
local SEAL_SLICE_GAP_SEC = Timings.sec("keystats", "purge_rewrite_slice_gap_ms")
local SEAL_BUDGET_MS = require("metrics.engine.privacy.vault_data").migration.slice_budget_ms

-- The last answer { path, signature, sealed }, and the reading in flight
-- { path, signature, device_id, read, offset, rest, wanted }
local _answer, _reading = nil, nil

local function now_ms() return Scheduler.now_ns() / 1e6 end

--- Whether a column holds no text, or a whole envelope of a vault.
--- @param literal string|nil Its SQL literal, nil when the row does not name it.
local function is_covered(literal)
	if literal == nil or literal == "NULL" then return true end
	local value = SqliteLiteral.decode(literal)
	return value == "" or VaultCodec.fields(value) ~= nil
end

--- @param sql string One complete statement.
--- @param device_id string This Mac's device.
--- @return boolean
local function is_sealed_statement(sql, device_id)
	local name, literal = LedgerRewrite.insert_row(sql)
	-- The converter refuses what writes to a sealed table in another form
	if not name then return LedgerRewrite.convert(sql, device_id, {}) ~= nil end
	local spec = Plan.SEALED_TABLES[name]
	if not spec then return true end
	if SqliteLiteral.decode(literal("device_id")) ~= device_id then return false end
	for _, column in ipairs(spec.columns) do
		if not is_covered(literal(column.name)) then return false end
	end
	for _, column in ipairs(spec.cleared) do
		if (literal(column) or "NULL") ~= "NULL" then return false end
	end
	return true
end

--- Reads statements until the end of the file or of the slice.
--- @return boolean|nil sealed Nil while there is more to read.
local function read_slice(reading)
	local deadline = now_ms() + SEAL_BUDGET_MS
	repeat
		local block = reading.read(reading.offset + #reading.rest, SEAL_BLOCK_BYTES)
		if type(block) ~= "string" then error("the ledger could not be read", 0) end
		local text, at = reading.rest .. block, 0
		local finish = LedgerRewrite.statement_end(text, 1)
		while finish do
			if not is_sealed_statement(text:sub(at + 1, finish), reading.device_id) then return false end
			at = finish
			finish = LedgerRewrite.statement_end(text, at + 1)
		end
		reading.offset, reading.rest = reading.offset + at, text:sub(at + 1)
		-- What follows the last statement may only be comments and blanks
		if block == "" then return reading.rest:gsub("%-%-[^\n]*", ""):find("%S") == nil end
	until now_ms() >= deadline
	return nil
end

local run_slice

--- Arms the next slice; without a timer, the next question starts again.
local function arm()
	local handle, committed = Scheduler.after(SEAL_SLICE_GAP_SEC, run_slice)
	if committed ~= true then
		Scheduler.cancel(handle)
		_reading = nil
	end
end

run_slice = function()
	local reading = _reading
	if not reading then return end
	if not reading.wanted() then _reading = nil return end
	local ran, sealed = pcall(read_slice, reading)
	if ran and sealed == nil then return arm() end
	_reading = nil
	if not ran then return Logger.error(LOG, "The history file could not be read to tell whether it is sealed.") end
	-- A file that changed meanwhile was not read whole
	if LedgerScrub.signature(reading.path) ~= reading.signature then return end
	_answer = { path = reading.path, signature = reading.signature, sealed = sealed }
end

--- Whether every typed text of a ledger is sealed. False until it was read.
--- @param path string Absolute path of this Mac's data.sql, in its device folder.
--- @param wanted function () -> boolean: false once nobody needs the answer.
--- @return boolean
function M.is_sealed(path, wanted)
	local signature = LedgerScrub.signature(path)
	if not signature then return false end
	if _answer and _answer.path == path and _answer.signature == signature then return _answer.sealed end
	if _reading and _reading.path == path and _reading.signature == signature then return false end
	local idle = _reading == nil
	_reading = { path = path, signature = signature, device_id = path:match("([^/]+)/[^/]+$"), offset = 0, rest = "",
		wanted = wanted, read = require("core.fs.adapters.ledger_rewrite_files").new(path, wanted).read }
	if idle then arm() end
	return false
end

return M
