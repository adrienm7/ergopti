--- tests/support/metrics/id_repair_ports.lua

--- ==============================================================================
--- MODULE: Row Number Repair Over Scripted Ports
--- DESCRIPTION:
--- Loads id_repair.lua over a cache in memory, recorded timers and a scripted
--- pass over data.sql, so each answer and each refusal is one line of a case.
--- The files are a table of path -> identity: what stays on the disk is read there.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local REPAIR = "metrics.engine.journal.id_repair"
local OWNED = { REPAIR, "core.logger.engine.logger", "core.events.timer_scheduler", "metrics.engine.journal.id_restarts",
	"metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.text_cipher", "metrics.engine.privacy.text_migration",
	"metrics.adapters.cache_meta", "metrics.adapters.kept_ledger", "core.fs.adapters.ledger_rewrite_files",
	"core.fs.adapters.ledger_scrub", "hs.sqlite3" }

M.LEDGER, M.CACHE = "/m/data.sql", "/c/db.sqlite"
M.PATHS = { data_sql_path = M.LEDGER, sqlite_path = M.CACHE }
M.DEVICE = "mac-a"

--- A cache whose meta table is `meta`. An exec that holds world.refuse_sql is refused.
local function cache(world, meta)
	local db = { meta = meta }
	function db:nrows(sql)
		local key, given = sql:match("key%s*=%s*'([^']+)'"), false
		return function()
			if given or meta[key] == nil then return nil end
			given = true
			return { value = meta[key] }
		end
	end
	function db:exec(sql)
		if db.closed then error("closed: typed text", 0) end
		if world.refuse_sql and sql:find(world.refuse_sql, 1, true) then return 5 end
		local value, key = sql:match("UPDATE meta SET value='(.-)' WHERE key='([^']+)'")
		if key then
			if meta[key] then meta[key] = value end
			return 0
		end
		key, value = sql:match("VALUES%s*%('([^']+)',%s*'([^']*)'")
		meta[assert(key, "unexpected statement " .. sql)] = value
		return 0
	end
	return db
end

local function install_host(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
		logger[level] = function(source, template, ...)
			if source ~= "keystats.id_repair" then return end
			world.logs[#world.logs + 1] = level .. " " .. source .. ": " .. string.format(template, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.events.timer_scheduler"] = {
		now_ns = function() return world.now_ns end,
		after = function(delay, fire)
			if world.no_timer then return nil end
			world.timers[#world.timers + 1] = { delay = delay, fire = fire }
			return world.timers[#world.timers], not world.refuse_timer
		end,
		cancel = function(handle) handle.canceled = true return true end,
	}
	package.loaded["hs.sqlite3"] = { OK = 0, ERROR = 1, CORRUPT = 11, NOTADB = 26 }
	package.loaded["metrics.engine.privacy.text_cipher"] = { vault_state = function() return world.vault end,
		decrypt = function(value) return "open " .. value end }
	package.loaded["metrics.engine.privacy.text_migration"] = { forget_rewrite = function() world.note("forget rewrite") end }
end

local function install_files(world)
	local note, files = world.note, world.files
	package.loaded["core.fs.adapters.ledger_scrub"] = {
		exists = function(path) return files[path] ~= nil end,
		remove = function(path)
			if world.refuse_remove == path then return false end
			files[path] = nil
			note("remove " .. path)
			return true
		end }
	hs.fs.link = function(from, to)
		if world.refuse_link then return nil, "refused" end
		files[to] = files[from]
		note("keep " .. to)
		return true
	end
	package.loaded["core.fs.adapters.ledger_rewrite_files"] = {
		identity = function(path) return files[path] end,
		new = function(path, is_idle, suffix)
			world.stage, world.files_idle = path .. suffix, is_idle
			return { read = function() return "ledger" end, read_stage = function() return "stage" end,
				write = function() files[world.stage] = "9:9" return true end,
				discard = function() files[world.stage] = nil note("discard") end,
				publish = function(source_size, stage_size)
					note("publish " .. source_size .. " " .. stage_size)
					local answer = table.remove(world.published, 1) or { "done" }
					if answer[1] == "done" then files[path], files[world.stage] = "1:2", nil end
					if world.after_publish then world.after_publish() end
					return answer[1], answer[2]
				end }
		end,
	}
end

--- The writer, and a pass whose steps answer what world.steps lists: a status, a
--- status and its reason, { publish = { sizes } } or { raise = true }.
local function install_owners(world)
	local writer = { get_next_event_id = function() return world.next_id end,
		set_next_event_id = function(id) world.next_id = id end,
		persist_next_event_id = function()
			if world.refuse_persist then return false end
			world.db.meta.next_event_id = tostring(world.next_id)
			return true
		end,
		get_db = function() return world.db end,
		close_db = function() world.note("close") return not world.refuse_close end,
		open_db = function()
			world.note("open")
			if world.refuse_open then return false end
			world.db = cache(world, {})
			return true
		end }
	package.loaded["metrics.engine.journal.sqlite_writer"] = writer
	package.loaded["metrics.engine.journal.id_restarts"] = { new = function(options)
		world.pass, world.passes = options, world.passes + 1
		return { counts = function() return 4, 2 end, has_started = function() return world.is_damaged == true end,
			step = function()
				local answer = table.remove(world.steps, 1) or { "more" }
				if answer.raise then error("typed text", 0) end
				if answer.publish then return options.files.publish(table.unpack(answer.publish)) end
				return answer[1], answer[2]
			end }
	end }
end

--- @param body function fn(repair, world); world = { db, files, steps, published, acts, logs, timers, passes,
---   next_id, vault }, with refuse_* switches
function M.with(body)
	local saved_link = hs.fs.link
	helpers.with_fresh_modules(OWNED, function()
		local world = { files = { [M.LEDGER] = "1:1" }, steps = {}, published = {}, acts = {}, logs = {}, timers = {},
			passes = 0, next_id = 5, vault = "unlocked", now_ns = 0 }
		function world.note(act) world.acts[#world.acts + 1] = act end
		world.db = cache(world, { ledger_vault_rewrite = "old offsets" })
		install_host(world)
		install_files(world)
		install_owners(world)
		local repair = require(REPAIR)
		--- One ingest that read today.log to its end.
		function world.advance()
			return repair.advance(world.db, M.PATHS, M.DEVICE, function() return not world.busy end)
		end
		--- Fires the newest timer.
		function world.fire() return world.timers[#world.timers].fire() end
		--- @return integer count How many times one thing was asked.
		function world.count(act)
			local count = 0
			for _, done in ipairs(world.acts) do if done == act then count = count + 1 end end
			return count
		end
		body(repair, world)
	end)
	hs.fs.link = saved_link
end

return M
