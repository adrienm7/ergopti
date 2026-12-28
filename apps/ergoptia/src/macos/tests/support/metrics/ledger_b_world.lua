--- tests/support/metrics/ledger_b_world.lua

--- ==============================================================================
--- MODULE: Ledger Outcome World
--- DESCRIPTION:
--- The recovery world with what the outcome cases add to it: a recorded start
--- level, scripted journal turns, statement refusals that leave the other
--- statements alone, and queries answered by a real SQLite.
---
--- FEATURES & RATIONALE:
--- 1. Every verdict stays the manager's own; the helpers only script its ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local M = {}

M.logged = World.logged

--- Runs body with a recovery world that also records the start level.
--- @param before function|nil Changes the world before M.init().
--- @param body function Receives (manager, world, state).
function M.with(before, body)
	World.with(function(world, state)
		local logger = package.loaded["core.logger.engine.logger"]
		logger.start = function(_, message, ...)
			world.logs[#world.logs + 1] = "start " .. string.format(message, ...)
		end
		if before then before(world, state) end
	end, body)
end

--- @return number count Recorded lines holding the fragment.
function M.count(world, fragment)
	local total = 0
	for _, line in ipairs(world.logs) do
		if line:find(fragment, 1, true) then total = total + 1 end
	end
	return total
end

--- Fails unless one recorded line holds the fragment.
function M.says(world, fragment)
	helpers.assert_true(World.logged(world, fragment) ~= nil,
		fragment .. " missing from:\n" .. table.concat(world.logs, "\n"))
end

--- One journal read holding the given entries.
function M.turn(offset, status, ...)
	local items = {}
	for index, entry in ipairs({ ... }) do items[index] = { entry = entry, raw = "row" } end
	return { items, offset, status or "eof" }
end

--- @return string sql Every statement the cache received, in order.
function M.sql(world)
	return table.concat(world.db.sql, "\n")
end

--- @return boolean sent Whether one statement holds the fragment.
function M.sent(world, fragment)
	return M.sql(world):find(fragment, 1, true) ~= nil
end

--- Makes the cache refuse every statement holding one of the fragments.
--- @param reason string|nil What SQLite says about the refusal.
function M.refuse(world, fragments, reason)
	local exec = world.db.exec
	function world.db:exec(sql)
		local code = exec(self, sql)
		for _, fragment in ipairs(fragments) do
			if sql:find(fragment, 1, true) then return 1 end
		end
		return code
	end
	if reason then world.db.errmsg = function() return reason end end
end

--- @return table heard { count = number of listener calls }
function M.listening(manager)
	local heard = { count = 0 }
	manager.on_ingest_done(function() heard.count = heard.count + 1 end)
	return heard
end

--- Answers the queries holding `needle` by running them in the sqlite3 command
--- line tool over the rows `setup` creates, so the query's meaning is judged.
--- @param setup function Returns the SQL creating the tables as they are now.
function M.answer_with_sqlite(world, needle, setup)
	local nrows = world.db.nrows
	function world.db:nrows(sql)
		if not sql:find(needle, 1, true) then return nrows(self, sql) end
		local script = os.tmpname()
		local handle = assert(io.open(script, "wb"))
		handle:write(setup(), "\n", sql, ";\n")
		handle:close()
		local pipe = assert(io.popen("sqlite3 -bail :memory: < '" .. script .. "'"))
		local rows = {}
		for line in pipe:lines() do rows[#rows + 1] = { value = line } end
		local ran = pipe:close()
		os.remove(script)
		assert(ran == true, "sqlite3 refused the query")
		local index = 0
		return function() index = index + 1; return rows[index] end
	end
end

return M
