--- tests/unit/metrics/engine/journal/manager_fixture.lua

--- ==============================================================================
--- MODULE: Log Manager Ingest Fixture
--- DESCRIPTION:
--- Loads the real log manager over scripted journal, database, ledger and timer
--- ports, so a case chooses which step refuses and reads what was kept.
---
--- FEATURES & RATIONALE:
--- 1. Every port records its calls; none of them decides what the manager does.
--- 2. A case may replace the clock, the file attributes, the file contents or a
---    Hammerspoon module through the world it receives.
--- ==============================================================================

local helpers = require("tests.helpers")

local SLOTS = {
	"metrics.engine.journal.log_manager", "metrics.engine.journal.rotation",
	"metrics.engine.journal.sqlite_writer", "metrics.engine.aggregator.aggregator",
	"metrics.engine.reader.export", "metrics.engine.studio_snapshot", "metrics.adapters.private_copies",
	"metrics.engine.capture.physical_accounting_mode", "metrics.engine.privacy.text_cipher",
	"core.fs.adapters.file_system", "core.fs.adapters.ledger_append", "core.events.timer_scheduler",
	"core.logger.engine.logger", "metrics.engine.journal.purge_ledger", "metrics.engine.journal.id_repair",
}

--- A database recording statements; `refuse` names a fragment it rejects.
local function database(world)
	local db = { sql = {} }
	function db:exec(sql)
		self.sql[#self.sql + 1] = sql
		if world.refuse and sql:find(world.refuse, 1, true) then return 1 end
		-- The outbox row is the one value the manager reads back from what it wrote.
		local batch = sql:match("^UPDATE meta SET value='(.*)' WHERE key='local_data_sql_outbox';$")
		if batch then self.staged = batch end
		if sql == "ROLLBACK;" then self.staged = nil end
		if sql == "COMMIT;" then
			world.order[#world.order + 1] = "commit"
			if self.staged then world.rows.local_data_sql_outbox = { { value = (self.staged:gsub("''", "'")) } } end
			self.staged = nil
		end
		return 0
	end
	function db:nrows(sql)
		local found = {}
		for needle, rows in pairs(world.rows) do
			if sql:find(needle, 1, true) then found = rows end
		end
		local index = 0
		return function() index = index + 1; return found[index] end
	end
	function db:errmsg() return "refused" end
	return db
end

local function journal(world)
	return {
		init = function(options) world.rotation_init = options end,
		is_initialized = function() return true end,
		append_batch = function(entries)
			if world.disk_full then return false end
			if world.on_append then world.on_append() end
			for _, entry in ipairs(entries) do world.appended[#world.appended + 1] = entry end
			return true
		end,
		pending_entries = function() return nil end,
		read_new_entries = function()
			world.reads = world.reads + 1
			local turn = table.remove(world.turns, 1) or { {}, world.offset, "eof" }
			return turn[1], turn[2], turn[3]
		end,
		get_offset = function() return world.offset end,
		get_date = function() return "2026-03-04" end,
		set_offset = function(offset) world.offset = offset end,
		rollover = function(_, status, reset, origin)
			world.reset, world.origin = reset, origin
			world.rollovers[#world.rollovers + 1] = status or "resume"
			return world.rollover_accepts
		end,
	}
end

local function writer(world, db)
	local next_id = 10
	return {
		init = function() end,
		open_db = function()
			world.opened, world.closed = world.opened + 1, false
			-- As the real writer, which creates an absent file and numbers its rows from one
			if world.attributes and world.attributes("/cache/db.sqlite") == nil then next_id = 1 end
			return true
		end,
		close_db = function() world.closed = true; return true end,
		get_db = function() if not world.closed then return db end end,
		build_inserts = function(entry)
			if entry.poison then error("cannot build") end
			if entry.mute then return {} end
			next_id = next_id + 1
			return { "INSERT " .. entry.type .. " " .. next_id }
		end,
		get_next_event_id = function() return next_id end,
		set_next_event_id = function(value) next_id = value end,
		persist_next_event_id = function() return not world.counter_refused end,
	}
end

local function aggregator(world)
	local stub = {
		init = function() end, set_device_id = function() end,
		flush = function() return not world.aggregate_pending end,
		reset_batch = function() world.batch_resets = world.batch_resets + 1 end,
		get_ngram_ctx = function() return world.ctx end,
		set_ngram_ctx = function(ctx) world.ctx = ctx end,
		reset_ngram_ctx = function() world.ctx = {}; world.ctx_resets = world.ctx_resets + 1 end,
		has_pending_batch = function() return world.pending_aggregate end,
		settle_contexts = function() world.settled = world.settled + 1; return not world.settle_refused end,
	}
	for _, name in ipairs({ "walk_typing", "walk_app_switch", "walk_window_switch", "walk_system_event" }) do
		stub[name] = function(entry)
			world.walked[#world.walked + 1] = name .. ":" .. tostring(entry.type)
			world.ctx = { walked = true }
		end
	end
	return stub
end

local function ledger(world)
	return {
		FLUSH_STAGES = { "lock" },
		recover = function() return true end,
		cleanup = function() return true end,
		flush = function(_, batch, clear)
			if batch == "" then return true end
			if world.ledger_refused then return false end
			world.order[#world.order + 1] = "ledger"
			world.published[#world.published + 1] = batch
			world.rows["local_data_sql_outbox"] = {}
			return clear() == true
		end,
	}
end

local function scheduler(world)
	return {
		now = function() return world.now end,
		after = function(delay, callback)
			local handle = { timer = {}, committed = true, delay = delay, callback = callback }
			world.timers[#world.timers + 1] = handle
			return handle, true
		end,
		cancel = function(handle) handle.timer = nil; return true end,
	}
end

--- The rewrite of the history file, which this world has no file for.
local function history(world)
	return {
		advance = function() return world.history_rewrite or "done" end,
		clean_pending_sources = function() end, sweep = function() end, cancel = function() end,
		is_running = function() return world.history_rewrite == "running" end,
	}
end

local function new_state()
	return {
		LOG_DIR = "/virtual/metrics", CACHE_DIR = "/virtual/cache",
		buffer_events = {}, buffer_text = "", rich_chunks = {}, pending_keyup = {},
		session_mouse_clicks = 0, session_mouse_scrolls = 0, mouse_distance_px = 0,
		last_time = 0, last_flush_time = 0, today_idx = {}, manifest = {},
		session_app_name = "Editor",
	}
end

local function ports(world, db)
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.logger.engine.logger"].callback = function(_, _, fn, ...) return pcall(fn, ...) end
	package.loaded["core.fs.adapters.file_system"] = {
		create_if_absent = function(path, body)
			world.created[#world.created + 1] = { path = path, body = body }
			if world.create then return world.create(path, body) end
			return true, "created"
		end,
		path_status = function() return "present" end,
		read_with_status = function(path)
			local file = world.files[path]
			if file == false then return nil, "error" end
			if file == nil then return nil, "absent" end
			return file, "ok"
		end,
		read = function(path) if world.read then return world.read(path) end end,
		exists = function() return true end,
	}
	package.loaded["metrics.engine.journal.rotation"] = journal(world)
	package.loaded["metrics.engine.journal.sqlite_writer"] = writer(world, db)
	package.loaded["metrics.engine.aggregator.aggregator"] = aggregator(world)
	package.loaded["core.fs.adapters.ledger_append"] = ledger(world)
	package.loaded["metrics.engine.journal.purge_ledger"] = history(world)
	package.loaded["metrics.engine.journal.id_repair"] = { sweep = function() end, cancel = function() end,
		advance = function() return "done" end, is_running = function() return false end,
		renewed_cache = function(db) return db end }
	package.loaded["core.events.timer_scheduler"] = scheduler(world)
	package.loaded["metrics.engine.studio_snapshot"] = { retire = function() return true end }
	package.loaded["metrics.engine.capture.physical_accounting_mode"] =
		{ admitted_capture = function() return world.capture end }
	package.loaded["metrics.engine.privacy.text_cipher"] = {
		is_waiting = function() return world.vault_waiting end,
		is_enabled = function() return false end, is_sealing = function() return false end,
		readable_keys = function() return "" end,
	}
	package.loaded["metrics.engine.reader.export"] = {
		init = function() end, cleanup = function() return true end,
		sync_foreign_data_sql = function() return world.foreign end,
		_last_complete_batch_offset = function() return 0 end,
	}
end

--- Runs body with an initialized manager.
--- @param body function Receives (manager, world, state).
--- @param before_init function|nil Changes the world before M.init().
return function(body, before_init)
	helpers.with_stub_scope(SLOTS, function()
		local world = {
			appended = {}, created = {}, files = {}, devices = {}, settled = 0, pending_aggregate = false, turns = {}, rollovers = {}, published = {}, order = {}, timers = {},
			walked = {}, foreign = {}, rows = { aggregate_cache_revision = { { value = "6" } } },
			offset = 0, clock = 5000000000, reads = 0, opened = 0, batch_resets = 0, ctx_resets = 0, ctx = {},
			rollover_accepts = true, vault_waiting = false, now = 1700000000.25, native = { running = false },
		}
		local db = database(world)
		world.db = db
		helpers.load_with_stubs("core.logger.engine.logger")
		ports(world, db)
		local native = world.native
		function native:start() self.running = not world.start_refused; return self end
		function native:stop()
			if world.stop_refused then return false end
			self.running = false
			return self
		end
		local state = new_state()
		if before_init then before_init(world, state) end
		local overrides = {
			fs = {
				attributes = function(path)
					if world.attributes then return world.attributes(path) end
					return { mode = "file", size = 1 }
				end,
				dir = function()
					local index = 0
					return function() index = index + 1; return world.devices[index] end
				end,
			},
			execute = function() return "HOST-UUID-1234\n" end,
			timer = {
				absoluteTime = function() return world.clock end,
				new = function(_, callback) native.callback = callback; return native end,
			},
		}
		for name, module in pairs(world.hs or {}) do overrides[name] = module end
		local manager = helpers.load_with_stubs("metrics.engine.journal.log_manager", overrides)
		world.initialised = manager.init(state)
		db.sql = {}
		body(manager, world, state)
	end)
end
