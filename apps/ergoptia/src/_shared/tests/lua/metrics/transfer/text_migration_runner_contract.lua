--- _shared/tests/lua/metrics/transfer/text_migration_runner_contract.lua

--- ==============================================================================
--- MODULE: Typed-Text Migration Runner Contract
--- DESCRIPTION:
--- Where a pass resumes, what it counts and says, and why it stops: a resume
--- point it cannot read, a batch out of order or a write not acknowledged leaves
--- every remaining row as it was, with the reason logged.
--- ==============================================================================

local M = {}

local Runner = require("metrics.engine.privacy.text_migration_runner")
local Plan = require("metrics.engine.privacy.text_migration_core")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")

local ENVELOPE = VaultCodec.MARKER .. ":sealed:"
local FOREIGN = TextCrypto.wrap(string.rep("0", 32), "elsewhere")

--- A runner over per-table row lists, recording every call and log line.
local function world(deps)
	local w = { log = {}, rows = {}, fetched = {}, written = {}, batch = 1000, refuse = {} }
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "debug", "warn", "error" }) do
		logger[level] = function(_, format, ...) w.log[#w.log + 1] = level .. ": " .. format:format(...) end
	end
	local cipher = {
		legacy_available = function() return true end,
		encrypt = function(_, _, value) return ENVELOPE .. value end,
		decrypt = function(value)
			if value == FOREIGN then return "" end
			if VaultCodec.is_envelope(value) then return value:sub(#ENVELOPE + 1) end
			return value
		end,
	}
	w.backend = {
		available = function() return true end,
		count = function(_, name) return #(w.rows[name] or {}) end,
		clear_rich_text = function() return not w.refuse.clear end,
		get_cursor = function() return w.cursor end,
		set_cursor = function(value)
			if w.refuse.cursor and w.refuse.cursor(value) then return false end
			w.written[#w.written + 1] = value
			w.cursor = value
			return true
		end,
		fetch = function(_, after, limit, name)
			w.fetched[#w.fetched + 1] = { name, after, limit }
			if w.refuse.fetch then return nil end
			local out = {}
			for _, row in ipairs(w.rows[name] or {}) do
				if row.id > after and #out < w.batch then out[#out + 1] = row end
			end
			return out
		end,
		apply = function() return not w.refuse.apply end,
	}
	local given = { logger = logger, log_tag = "TEST", cipher = cipher, backend = w.backend }
	for name, value in pairs(deps or {}) do given[name] = value end
	w.runner = Runner.new(given)
	--- Fills one table with `count` rows of clear text.
	function w.fill(name, count, text)
		w.rows[name] = w.rows[name] or {}
		for _ = 1, count do
			local id = #w.rows[name] + 1
			w.rows[name][id] = { id = id, values = { text = text or "typed", trigger = text or "typed" } }
		end
	end
	function w.drain()
		local pumps = 0
		while w.runner.pump() do
			pumps = pumps + 1
			assert(pumps < 100, "the pass never ends")
		end
	end
	function w.lines(level)
		local found = {}
		for _, line in ipairs(w.log) do
			if line:sub(1, #level) == level then found[#found + 1] = line end
		end
		return found
	end
	return w
end

local function stopped(helpers, w, reason)
	helpers.assert_eq(w.runner.is_running(), false, reason)
	local errors = w.lines("error")
	helpers.assert_eq(#errors, 1, reason)
	helpers.assert_contains(errors[1], reason)
end

local TYPED = Plan.TABLES[1]
local LAST = Plan.TABLES[#Plan.TABLES]

--- Where a pass resumes.
local function resume_cases(helpers)
	local unreadable = "the stored resume point is not an exact supported integer"

	helpers.describe("metrics.engine.privacy.text_migration_runner: the resume point", function()
		helpers.it("reads each table from the id a finished pass left for it", function()
			local w = world()
			w.cursor = "vault:finished:5:6:7:8"
			helpers.assert_true(w.runner.start("dev"))
			w.drain()
			local after = {}
			for index, call in ipairs(w.fetched) do after[index] = { call[1], call[2] } end
			helpers.assert_eq(after, { { Plan.TABLES[1], 5 }, { Plan.TABLES[2], 6 }, { Plan.TABLES[3], 7 },
				{ Plan.TABLES[4], 8 } })
			helpers.assert_eq(w.cursor, "vault:finished:5:6:7:8")
		end)

		helpers.it("records nothing read of the tables a resumed pass had passed", function()
			local w = world()
			w.cursor = "vault:" .. LAST .. ":7"
			w.runner.start("dev")
			w.drain()
			helpers.assert_eq(w.cursor, "vault:finished:0:0:0:7")
		end)

		helpers.it("refuses a resume point of any other shape, and writes nothing", function()
			for _, stored in ipairs({ "other:5", "vault:finished:1:2:3:4:5", "vault:other:1:2:3:4", "vault:other:5",
				"vault:finished:1:x:3:4", "vault:x", "vault", {}, true }) do
				local w = world()
				w.cursor = stored
				helpers.assert_eq(w.runner.start("dev"), false, tostring(stored))
				stopped(helpers, w, unreadable)
				helpers.assert_eq(#w.written, 0)
			end
		end)
	end)
end

--- What a pass counts and says.
local function progress_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_runner: progress", function()
		helpers.it("is at nothing before a pass", function()
			helpers.assert_eq(world().runner.get_progress(),
				{ running = false, scanned = 0, converted = 0, kept = 0, completed = false, total = 0, cursor = 0 })
		end)

		helpers.it("says where it starts and how it ends", function()
			local w = world()
			w.fill(TYPED, 2)
			w.runner.start("dev")
			w.drain()
			helpers.assert_eq(w.lines("start"), { "start: At-rest migration over 2 row(s), resuming after id 0…" })
			helpers.assert_eq(w.lines("success"), { "success: At-rest migration finished: 2 row(s) converted, 2 scanned." })
			helpers.assert_eq(w.lines("warn"), {})
		end)

		helpers.it("counts a second pass from nothing", function()
			local w = world()
			w.fill(TYPED, 1, FOREIGN)
			w.fill(TYPED, 500)
			w.runner.start("dev")
			w.drain()
			helpers.assert_eq(w.runner.get_progress().kept, 1)
			helpers.assert_eq(#w.lines("warn"), 1)
			w.cursor, w.log = nil, {}
			w.runner.start("dev")
			local progress = w.runner.get_progress()
			helpers.assert_eq({ progress.scanned, progress.converted, progress.kept, progress.completed, progress.total },
				{ 0, 0, 0, false, 501 })
			w.drain()
			helpers.assert_eq(#w.lines("info"), 1, "the progress line comes again")
			helpers.assert_eq(w.runner.get_progress().kept, 1)
		end)

		helpers.it("logs its progress once every 500 converted rows", function()
			local function told(...)
				local w = world()
				w.fill(TYPED, 1200)
				w.runner.start("dev")
				for _, size in ipairs({ ... }) do
					w.batch = size
					w.runner.pump()
				end
				return w.lines("info")
			end
			helpers.assert_eq(told(499), {})
			local first = "info: At-rest migration: 500/1200 row(s) scanned, 500 converted."
			helpers.assert_eq(told(500), { first })
			helpers.assert_eq(told(500, 200, 299), { first })
			helpers.assert_eq(told(500, 200, 300),
				{ first, "info: At-rest migration: 1000/1200 row(s) scanned, 1000 converted." })
		end)

		helpers.it("says a cancel only of a pass in flight", function()
			local w = world()
			w.runner.cancel()
			helpers.assert_eq(w.log, {})
			w.runner.start("dev")
			w.log = {}
			w.runner.cancel()
			-- The logged verb keeps its older spelling, so only its stem is named here.
			helpers.assert_eq(#w.log, 1)
			helpers.assert_contains(w.log[1], "info: At-rest migration cancel")
			helpers.assert_contains(w.log[1], " after 0 converted row(s).")
		end)
	end)
end

--- Why a pass stops.
local function stop_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_runner: stopping", function()
		helpers.it("stops at the start on a write it does not get", function()
			for reason, refuse in pairs({
				["the formatted copy of the typed text could not be cleared"] = { clear = true },
				["the initial resume point could not be written"] = { cursor = function() return true end },
			}) do
				local w = world()
				w.refuse = refuse
				helpers.assert_eq(w.runner.start("dev"), false, reason)
				stopped(helpers, w, reason)
			end
		end)

		helpers.it("stops mid-pass on a read or a write it does not get", function()
			for reason, refuse in pairs({
				["the batch could not be read"] = { fetch = true },
				["the batch could not be written"] = { apply = true },
				["the batch resume point could not be written"] = { cursor = function() return true end },
			}) do
				local w = world()
				w.fill(TYPED, 1)
				w.runner.start("dev")
				w.refuse = refuse
				helpers.assert_eq(w.runner.pump(), false, reason)
				stopped(helpers, w, reason)
			end
		end)

		helpers.it("stops when a table's or the pass's end cannot be recorded", function()
			for reason, refused_value in pairs({
				["the resume point of the next table could not be written"] = "^vault:events_",
				["the final resume point could not be written"] = "^vault:finished:",
			}) do
				local w = world()
				w.runner.start("dev")
				w.refuse = { cursor = function(value) return value:match(refused_value) ~= nil end }
				w.drain()
				stopped(helpers, w, reason)
				helpers.assert_eq(w.runner.get_progress().completed, false)
			end
		end)
	end)
end

local function stop_more_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_runner: stopping", function()
		helpers.it("answers false, not nothing, where it stops", function()
			local w = world()
			w.runner.start("dev")
			w.refuse = { cursor = function() return true end }
			helpers.assert_eq(w.runner.pump(), false)
			w = world()
			w.cursor = "vault:" .. LAST .. ":0"
			w.runner.start("dev")
			w.refuse = { cursor = function() return true end }
			helpers.assert_eq(w.runner.pump(), false)
		end)

		helpers.it("stops on a batch whose ids do not rise", function()
			local row = { id = 2, values = { text = "typed" } }
			for _, rows in ipairs({ { row, row }, { row, { id = 1, values = {} } }, { { id = "x", values = {} } }, { 4 } }) do
				local w = world()
				w.backend.fetch = function() return rows end
				w.runner.start("dev")
				helpers.assert_eq(w.runner.pump(), false)
				stopped(helpers, w, "the batch contains an unsupported or unordered row id")
			end
		end)

		helpers.it("names the row it could not convert", function()
			local w = world({ cipher = { legacy_available = function() return true end,
				encrypt = function() return nil end, decrypt = function() return "" end } })
			w.fill(TYPED, 1)
			w.runner.start("dev")
			helpers.assert_eq(w.runner.pump(), false)
			stopped(helpers, w, "row 1 could not be converted")
		end)

		helpers.it("takes a time slice only with its clock and its budget", function()
			local function now() return 0 end
			for _, slice in ipairs({ "slice", { now_ms = now }, { budget_ms = 1 }, { now_ms = now, budget_ms = "1" },
				{ now_ms = 0, budget_ms = 1 } }) do
				local ok, failure = pcall(world, { slice = slice })
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(failure), "a migration slice needs now_ms and budget_ms")
			end
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	resume_cases(helpers)
	progress_cases(helpers)
	stop_cases(helpers)
	stop_more_cases(helpers)
end

return M
