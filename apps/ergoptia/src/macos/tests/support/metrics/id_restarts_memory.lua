--- tests/support/metrics/id_restarts_memory.lua

--- ==============================================================================
--- MODULE: Row Number Repair Over A Ledger In Memory
--- DESCRIPTION:
--- Writes small ledgers, runs id_restarts.lua over them to its end one slice at a
--- time, and answers what a cache built from a ledger would show: the first row
--- written under an id hides the later ones, as INSERT OR IGNORE does.
--- ==============================================================================

local M = {}

local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")
local Literal = require("core.fs.engine.sqlite.literal")
local Restarts = require("metrics.engine.journal.id_restarts")

M.DEVICE = "mac-a"
M.HEADING = "-- ergopti metrics data.sql schema_version 1\nPRAGMA foreign_keys = OFF;\n"

--- Longest a case may last, in slices.
local MAX_STEPS = 5000

--- One typed row. `more` replaces or adds columns, already written as literals.
--- @param second integer Seconds of its instant.
--- @return string statement
function M.typed(id, second, text, more)
	more = more or {}
	return string.format("INSERT OR IGNORE INTO events_typing (device_id, id, ts, app, text, events_json, rich_text) "
		.. "VALUES (%s, %s, '%s', %s, %s, %s, %s);", more.device or "'" .. M.DEVICE .. "'", id, M.at(second),
		more.app or "'Editor'", more.text or "'" .. Literal.escape(text) .. "'", more.events or "'[]'", more.rich or "NULL")
end

--- One row of a table whose text no vault seals.
function M.switched(id, second, app)
	return string.format("INSERT OR IGNORE INTO events_app_switch (device_id, id, ts, next_app) VALUES ('%s', %d, '%s', '%s');",
		M.DEVICE, id, M.at(second), app)
end

--- @return string ts An instant of the one day the ledgers hold.
function M.at(second) return string.format("2026-03-04 10:%02d:%02d.000", second // 60, second % 60) end

--- One batch as the driver appends it.
function M.batch(...)
	return "\n-- === ingest batch 2026-03-04 10:00:00 (offset 0 -> 9, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
		.. table.concat({ ... }, "\n") .. "\nCOMMIT;\n"
end

--- @return string ledger The heading and these batches.
function M.ledger(...) return M.HEADING .. table.concat({ ... }) end

--- What a cache built from a ledger shows, sorted: the text or the app of each row.
function M.shown(ledger)
	local taken, shown, at = {}, {}, 1
	while true do
		local finish = LedgerRewrite.statement_end(ledger, at)
		if not finish then break end
		local name, literal = LedgerRewrite.insert_row(ledger:sub(at, finish))
		if name then
			local key = name .. " " .. literal("device_id") .. " " .. literal("id")
			if not taken[key] then
				taken[key] = true
				local value = literal("text") or literal("next_app")
				shown[#shown + 1] = Literal.decode(value) or value
			end
		end
		at = finish + 1
	end
	table.sort(shown)
	return shown
end

--- A vault whose envelopes are "sealed:<key>:<text>": key "gone" opens nothing here.
function M.vault(is_locked)
	local vault = { opened = 0, loud = 0 }
	function vault.is_locked() return is_locked == true end
	function vault.decrypt(value, quiet)
		vault.opened = vault.opened + 1
		-- Not quiet, the real one writes a log line for each text it cannot open
		if not quiet then vault.loud = vault.loud + 1 end
		local key, text = value:match("^sealed:(%w+):(.*)$")
		if not key then return value end
		return (is_locked or key == "gone") and "" or text
	end
	return vault
end

--- @param ledger string
--- @param options table|nil { cipher, budget_ms, before = fn(world, step number),
---   refuse = { read, write, read_stage = true }, is_idle = fn(world), publish = fn(world, source_size, stage_size) }
--- @return table world { status, reason, source, stage, published, highest, steps, statuses, reads, repair }
function M.run(ledger, options)
	options = options or {}
	local world = { source = ledger, stage = "", steps = 0, statuses = {}, reads = {}, refuse = options.refuse or {} }
	local clock, files = 0, {}
	function files.read(offset, count)
		if world.refuse.read then return nil end
		world.reads[#world.reads + 1] = { offset = offset, count = count }
		return world.source:sub(offset + 1, offset + count)
	end
	function files.read_stage(offset, count)
		if world.refuse.read_stage then return nil end
		return (world.staged or world.stage):sub(offset + 1, offset + count)
	end
	function files.write(offset, text)
		if world.refuse.write then return false end
		assert(offset == #world.stage and text ~= "", "the stage only grows")
		world.stage = world.stage .. text
		return true
	end
	function files.publish(source_size, stage_size, highest)
		if options.publish then
			local status, reason = options.publish(world, source_size, stage_size)
			if status then return status, reason end
		end
		assert(source_size == #world.source and stage_size == #world.stage, "published with sizes that are not its own")
		world.published, world.highest = world.stage, highest
		return "done"
	end
	world.repair = Restarts.new({ device_id = M.DEVICE, files = files, cipher = options.cipher or M.vault(),
		is_idle = function() return options.is_idle == nil or options.is_idle(world) end,
		budget_ms = options.budget_ms or math.huge, now_ms = function() clock = clock + 1 return clock end })
	repeat
		world.steps = world.steps + 1
		assert(world.steps <= MAX_STEPS, "the repair never ends")
		if options.before then options.before(world, world.steps) end
		world.status, world.reason = world.repair.step()
		world.statuses[world.status] = (world.statuses[world.status] or 0) + 1
	until world.status ~= "more" and world.status ~= "wait"
	return world
end

return M
