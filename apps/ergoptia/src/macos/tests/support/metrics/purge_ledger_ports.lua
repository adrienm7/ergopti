--- tests/support/metrics/purge_ledger_ports.lua

--- ==============================================================================
--- MODULE: Purge Ledger Over Scripted Ports
--- DESCRIPTION:
--- Loads purge_ledger.lua over a cache in memory, recorded timers and a scripted
--- copy of data.sql, so each answer and each refusal is one line of a case.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local LEDGER = "metrics.engine.journal.purge_ledger"
local OWNED = { LEDGER, "core.logger.engine.logger", "core.events.timer_scheduler", "metrics.engine.journal.purge_copy",
	"metrics.engine.journal.purge_rewrite", "metrics.engine.journal.purge_sources", "core.fs.adapters.ledger_rewrite_files",
	"core.fs.adapters.ledger_scrub", "metrics.engine.privacy.text_migration", "metrics.adapters.cache_meta",
	"hs.sqlite3" }

M.PATHS = { data_sql_path = "/m/data.sql", today_log_path = "/m/today.log" }

--- The cache: its purge rows and its meta table. An exec named by
--- world.refuse_sql answers world.refuse_code, a busy database by default.
local function cache(world)
	local db = {}
	function db:nrows(sql)
		local rows = {}
		if sql:find("sqlite_master", 1, true) then rows[1] = { tables = world.no_meta and 0 or 1 }
		elseif sql:find("COUNT(*)", 1, true) then rows[1] = { mark = world.mark }
		elseif sql:find("json_extract", 1, true) then rows = world.purges
		else
			for key, value in pairs(world.meta) do
				if sql:find("'" .. key .. "'", 1, true) then rows[1] = { value = value } end
			end
		end
		local index = 0
		return function() index = index + 1 return rows[index] end
	end
	function db:exec(sql)
		if world.refuse_sql and sql:find(world.refuse_sql, 1, true) then return world.refuse_code or 5 end
		if sql:find("^SELECT ") then return world.unreadable and 11 or 0 end
		local value, key = sql:match("^UPDATE meta SET value='(.-)' WHERE key='([^']+)';$")
		if key then
			if world.meta[key] then world.meta[key] = value end
			return 0
		end
		key, value = sql:match("^INSERT OR REPLACE INTO meta%(key, value%) VALUES%('([^']+)', '([^']*)'%);$")
		world.meta[assert(key, "unexpected statement " .. sql)] = value
		return 0
	end
	return db
end

--- Records what the module asks of its files, sources, safety copy and timers.
local function install(world)
	local function note(act) world.acts[#world.acts + 1] = act end
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "start", "success", "warn", "error" }) do
		logger[level] = function(source, template, ...)
			world.logs[#world.logs + 1] = level .. " " .. source .. ": " .. string.format(template, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.events.timer_scheduler"] = {
		now_ns = function() return world.now_ns end,
		after = function(delay, fire)
			world.timers[#world.timers + 1] = { delay = delay, fire = fire }
			return world.timers[#world.timers], not world.refuse_timer
		end,
		cancel = function(handle) handle.canceled = true return true end,
	}
	package.loaded["metrics.engine.journal.purge_copy"] = {
		tell = function(paths) note("tell " .. paths.data_sql_path) return not world.refuse_tell end }
	package.loaded["metrics.engine.journal.purge_sources"] = {
		clean = function(_, purges)
			note("clean")
			if world.raise_clean then error("typed text", 0) end
			world.cleaned_of = purges
			return not world.refuse_clean
		end }
	package.loaded["core.fs.adapters.ledger_rewrite_files"] = {
		identity = function() return not world.no_ledger and "1:1" or nil end,
		new = function(path, is_idle, suffix)
			world.stage, world.files_idle = path .. suffix, is_idle
			return { read = function() return "bytes" end, write = function() return true end,
				discard = function() note("discard") end,
				publish = function(source_size, stage_size)
					note("publish " .. source_size .. " " .. stage_size)
					return "done"
				end }
		end,
	}
	package.loaded["core.fs.adapters.ledger_scrub"] = { remove = function(path) note("remove " .. path) return true end }
	package.loaded["metrics.engine.privacy.text_migration"] = { forget_rewrite = function() note("forget rewrite") end }
	package.loaded["hs.sqlite3"] = { OK = 0, ERROR = 1, CORRUPT = 11, NOTADB = 26 }
	package.loaded["metrics.engine.journal.purge_rewrite"] = { new = function(options)
		world.copy = options
		return { step = function()
			local answer = table.remove(world.steps, 1) or { "more" }
			if answer.raise then error("typed text", 0) end
			return answer[1], answer[2]
		end }
	end }
end

--- @param body function fn(ledger, world); world = { mark, purges, meta, steps, acts, logs, timers,
---   settled, writer }, with refuse_* switches
function M.with(body)
	helpers.with_fresh_modules(OWNED, function()
		local world = { mark = "1:7", purges = { { ts = "2026-12-26 11:00:00", utc = "2026-12-26 10:00:00", utc_offset_min = 60 } },
			meta = {}, steps = {}, acts = {}, logs = {}, timers = {}, settled = 0, now_ns = 0 }
		install(world)
		world.db = cache(world)
		world.writer = { db = world.db, paths = M.PATHS, is_idle = function() return not world.busy end,
			settled = function() world.settled = world.settled + 1 end }
		--- Fires the newest timer.
		function world.fire() return world.timers[#world.timers].fire() end
		--- @return integer count How many times one thing was asked.
		function world.count(act)
			local count = 0
			for _, done in ipairs(world.acts) do if done == act then count = count + 1 end end
			return count
		end
		body(require(LEDGER), world)
	end)
end

return M
