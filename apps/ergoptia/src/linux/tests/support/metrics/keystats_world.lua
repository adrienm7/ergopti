--- tests/support/metrics/keystats_world.lua

--- ==============================================================================
--- MODULE: Keystats World Fixture
--- DESCRIPTION:
--- One fresh Linux collector per case, with its own home, a frozen clock and a
--- writer that keeps every flush exactly as the collector handed it over. A case
--- reads what would have reached the database (raw event rows and counter
--- upserts) and decides how each flush settles.
---
--- FEATURES & RATIONALE:
--- 1. The collector and its aggregate collector are loaded anew for each case,
---    so no count of an earlier case can satisfy a later one.
--- 2. The wall clock and the monotonic clock move together and are set by the
---    case, so a day boundary or an interval is chosen, never awaited.
--- 3. What the database already holds is what the case says it holds, so a
---    merged read is checked against known persisted counts.
--- 4. A flush settles as the case says: committed, refused, still running or
---    refused before it was taken, which are the four answers the real writer
---    gives.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Fakes = helpers.load_module("tests.fakes")
local Home = require("tests.support.metrics.home_fixture")
local Json = require("core.text.engine.json")
local TableUtil = require("core.text.engine.table_util")

local WRITER, KEYSTATS = "metrics.engine.journal.sqlite_writer", "metrics.engine.keystats"
local COLLECTOR, STORAGE = "metrics.engine.collector", "core.fs.adapters.storage"
local READER = "metrics.engine.reader.sqlite_reader"
local SYSTEM = "metrics.engine.system.metrics"

--- Noon of an ordinary local day, the instant every case starts at.
M.NOON = os.time({ year = 2026, month = 3, day = 10, hour = 12, min = 0, sec = 0 })
--- The monotonic instant that matches it.
M.START = 100000

--- The writer of one case. `world.mode` is read at each dispatch.
local function build_writer(world)
	local members = {}
	for _, name in ipairs({ "open_db", "ensure_token_encoding", "ensure_awake_definition",
		"is_available", "bump_rev" }) do
		members[name] = function() return true end
	end
	members.register_device = function(...)
		if world.on_register then world.on_register(...) end
		return true
	end
	members.read_open_walk = function() return world.open_walk, true end
	members.media_available = function() return world.media_store end
	members.has_private_file_debt = function() return world.private_debt == true end
	members.flush_transport_available = function() return world.transport end
	members.release_flush_transport = function() return true end
	members.get_revision = function() return world.revision end
	members.get_db_path = function() return world.db_path end
	members.close_db = function() return true end
	members.exec_sql = function(sql)
		world.statements[#world.statements + 1] = sql
		return world.sql_succeeds ~= false
	end
	members.start_flush = function(device, payload)
		world.device = device
		if world.on_start then world.on_start() end
		if world.mode == "refuse" then return nil end
		if world.mode == "raise" then error("the writer raised") end
		local operation = { mode = world.mode, payload = payload, retries = 0, canceled = false, settled = false }
		local function settle()
			if operation.settled or operation.mode == "hold" then return operation.settled end
			operation.settled = true
			local committed = operation.mode == "commit"
			operation.result = { committed = committed, error = not committed and "disk full" or nil }
			if committed then
				world.committed[#world.committed + 1] = payload
				world.revision = world.revision + 1
			end
			return true
		end
		function operation:pump() return settle() end
		function operation:is_settled() return self.settled end
		function operation:phase() return self.settled and "done" or "running" end
		function operation:is_read_safe() return self.settled end
		function operation:is_retryable() return self.settled and self.result.committed ~= true end
		function operation:retry()
			self.retries, self.settled, self.result, self.mode = self.retries + 1, false, nil, world.mode
		end
		function operation:cancel() self.canceled = true; return true end
		world.operations[#world.operations + 1] = operation
		return operation
	end
	for name, replacement in pairs(world.writer or {}) do members[name] = replacement end
	return setmetatable(members, { __index = Fakes.sqlite_writer() })
end

--- The reader of one case: the real date rules, and answers the case sets for
--- what the database already holds.
local function build_reader(world)
	package.loaded[READER] = nil
	local real = require(READER)
	local members = {}
	members.read_manifest = function()
		world.reads.manifest = world.reads.manifest + 1
		return TableUtil.deep_copy(world.stored_manifest), world.read_complete
	end
	members.read_range_split_today = function(_, start_date, end_date, apps, today)
		world.reads.range = world.reads.range + 1
		world.last_range = { start_date = start_date, end_date = end_date, apps = apps, today = today }
		return TableUtil.deep_copy(world.stored_ngrams), world.read_complete
	end
	for name, replacement in pairs(world.reader or {}) do members[name] = replacement end
	return setmetatable(members, { __index = real })
end

--- Builds the helpers a case reads the collector's writes with.
local function readers(world)
	--- Every row of one raw family among the committed flushes.
	function world.raw(family)
		local rows = {}
		for _, payload in ipairs(world.committed) do
			for _, row in ipairs(payload.raw[family] or {}) do rows[#rows + 1] = row end
		end
		return rows
	end

	--- The arguments of every committed upsert of one kind.
	function world.upserts(kind)
		local list = {}
		for _, payload in ipairs(world.committed) do
			for _, entry in ipairs(payload.upserts) do
				if entry.kind == kind then list[#list + 1] = entry.args end
			end
		end
		return list
	end

	--- The committed daily totals of one application, added up as SQLite adds them.
	--- @return table totals Field to sum.
	function world.app_day(app, date)
		local totals = {}
		for _, args in ipairs(world.upserts("app_day")) do
			if args[2] == app and (date == nil or args[1] == date) then
				for field, value in pairs(args[3]) do totals[field] = (totals[field] or 0) + value end
			end
		end
		return totals
	end

	--- The committed count of one n-gram table for one application.
	--- @return table tokens Token to { c, hotstring?, llm?, ... }: the count and
	---   how much of it each generator typed.
	function world.ngrams(app, table_name, date)
		local tokens = {}
		for _, args in ipairs(world.upserts("ngrams")) do
			if args[2] == app and args[4] == table_name and (date == nil or args[1] == date) then
				for token, row in pairs(args[3]) do
					local sum = tokens[token] or {}
					sum.c = (sum.c or 0) + row.c
					for source, count in pairs(row.sources or {}) do sum[source] = (sum[source] or 0) + count end
					tokens[token] = sum
				end
			end
		end
		return tokens
	end

end

--- What was typed, read back from the committed rows.
--- @param world table
local function text_readers(world)
	--- The typed text of every committed typing row, in row order.
	function world.texts()
		local texts = {}
		for _, row in ipairs(world.raw("typing")) do texts[#texts + 1] = row.text end
		return texts
	end

	--- The event tokens of one typing row.
	function world.tokens(row)
		local tokens = {}
		for _, event in ipairs(Json.decode(row.events_json)) do tokens[#tokens + 1] = event[1] end
		return table.concat(tokens, " ")
	end

	--- Everything the committed flushes carry, as one searchable string.
	function world.everything()
		local parts, seen = {}, {}
		local function walk(value)
			if type(value) == "table" then
				if seen[value] then return end
				seen[value] = true
				for key, inner in pairs(value) do walk(key); walk(inner) end
			else
				parts[#parts + 1] = tostring(value)
			end
		end
		walk(world.committed)
		return table.concat(parts, "\n")
	end
end

--- Moves both clocks forward.
local function advance(world, ms)
	world.now = world.now + ms
	return world.now
end

--- Types a string one byte at a time, 100 ms apart, into one application.
local function type_text(world, app, text)
	for index = 1, #text do
		world.kl.on_keydown(text:sub(index, index), advance(world, 100), app)
	end
end

--- Runs a case on a fresh collector with consent given.
--- @param body function Receives the world.
--- @param options table|nil { init = extra init options, open_walk, consent = false,
---   writer = members replacing the writer's, reader = the reader's,
---   system = function(world) returning the machine-state sampler }
function M.run(body, options)
	options = options or {}
	local Monotonic = require("core.logger.engine.monotonic")
	local Calendar = require("metrics.engine.calendar")
	local restore = helpers.keep_loaded({ WRITER, READER, KEYSTATS, COLLECTOR, STORAGE, SYSTEM })
	local previous_now, previous_capture = Monotonic.now_ms, Calendar.capture
	local world = { now = M.START, shift = 0, mode = "commit", committed = {}, operations = {}, statements = {},
		revision = 1, transport = true, media_store = true, open_walk = options.open_walk,
		writer = options.writer, reader = options.reader, reads = { manifest = 0, range = 0 }, stored_manifest = {}, stored_ngrams = {}, read_complete = true }
	readers(world)
	text_readers(world)
	world.advance = function(ms) return advance(world, ms) end
	world.type = function(app, text) return type_text(world, app, text) end
	--- Sets the wall clock to a local instant, leaving the monotonic clock alone.
	world.set_wall = function(epoch) world.shift = (epoch - M.NOON) * 1000 - (world.now - M.START) end
	package.loaded[WRITER] = build_writer(world)
	package.loaded[READER] = build_reader(world)
	package.loaded[STORAGE] = Fakes.storage()
	if options.system then package.loaded[SYSTEM] = options.system(world) end
	package.loaded[KEYSTATS], package.loaded[COLLECTOR] = nil, nil
	Monotonic.now_ms = function() return world.now end
	Calendar.capture = function()
		local wall = M.NOON * 1000 + (world.now - M.START) + world.shift
		local seconds = math.floor(wall / 1000)
		return { wall_ms = wall, mono_ms = world.now,
			date = os.date("%Y-%m-%d", seconds), ts = os.date("!%Y-%m-%d %H:%M:%S", seconds) }
	end
	local ok, failure = xpcall(function()
		local keystats = require(KEYSTATS)
		world.kl = keystats
		world.db_path = Home.fresh_db()
		-- The cases share one home: no category of an earlier case may remain.
		os.remove(require("metrics.engine.apps.category_file").path())
		keystats.init(Home.options(options.init))
		if options.consent ~= false then require("tests.support.metrics.consent_fixture").enable(keystats) end
		body(world)
	end, debug.traceback)
	Monotonic.now_ms, Calendar.capture = previous_now, previous_capture
	restore()
	if not ok then error(failure, 0) end
end

--- Turns the event loop until a purge is answered: it waits for data.sql to be
--- flushed to disk and replaced.
--- @param world table
--- @param answered function True once the answer is in.
function M.await(world, answered)
	for _ = 1, 500 do
		if answered() then return end
		require("luv").run("once")
		world.kl.pump_flush()
	end
end

--- Registers one case.
--- @param name string
--- @param body function Receives the world.
--- @param options table|nil Options of M.run.
function M.it(name, body, options)
	Home.it(name, function() M.run(body, options) end)
end

return M
