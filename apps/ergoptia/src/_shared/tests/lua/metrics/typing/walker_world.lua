--- _shared/tests/lua/metrics/typing/walker_world.lua

--- ==============================================================================
--- MODULE: Keystats Walker Test World
--- DESCRIPTION:
--- One walker over one batch and one application context, with round timings and
--- a finger port that reads the finger a test names, for the walker contracts.
--- ==============================================================================

local M = {}

M.DATE = "2026-03-04"
M.APP = "Editor"
M.STAMP = M.DATE .. " 14:27:09"

M.TIMINGS = {
	max_keystroke_delay_ms = 1000,
	think_pause_ms = 300,
	burst_gap_ms = 500,
	session_gap_ms = 5000,
	auto_repeat_max_delay_ms = 50,
}

--- A walker whose finger is the keystroke's own `meta.f`.
--- @param timings table|nil
function M.walker(timings)
	return require("metrics.engine.walker.walker").new({
		timings = timings or M.TIMINGS,
		finger_of = function(_, meta) return meta.f end,
	})
end

--- The row key of a batch: its parts joined by the writers' separator.
function M.key(...)
	local parts = { M.DATE, M.APP, ... }
	return table.concat(parts, "\1")
end

--- The keystrokes of a text, each `delay` after the one before it.
--- @param text string ASCII characters.
function M.typed(text, delay, meta)
	local events = {}
	for char in text:gmatch(".") do events[#events + 1] = { char, delay or 100, meta } end
	return events
end

--- A world to walk entries into.
--- @return table world { walk(events, fields, ...), batch, ctx, walker }
function M.new(timings)
	local Helpers = require("metrics.engine.aggregator.helpers")
	local world = { walker = M.walker(timings), batch = Helpers.new_batch(), contexts = {} }
	world.ctx = Helpers.get_app_ctx(world.contexts, M.APP)

	--- Walks one entry of this world's application.
	function world.walk(events, fields, slot_of, gap_of)
		local entry = { app = M.APP, date = M.DATE, timestamp = M.STAMP, events = events }
		for name, value in pairs(fields or {}) do entry[name] = value end
		world.walker.walk_typing(world.batch, world.ctx, entry, slot_of, gap_of)
	end

	--- The tokens of an n-gram family, sorted.
	function world.tokens(family)
		local out = {}
		for key in pairs(world.batch.ngram[family]) do out[#out + 1] = key:match("^[^\1]*\1[^\1]*\1(.*)$") end
		table.sort(out)
		return out
	end

	function world.gram(family, token) return world.batch.ngram[family][M.key(token)] end
	function world.row(table_name, ...) return world.batch[table_name][M.key(...)] end
	function world.day() return world.batch.app_day[M.key()] end

	return world
end

return M
