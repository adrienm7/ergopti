--- tests/support/metrics/mutation/ledger_world.lua

--- ==============================================================================
--- MODULE: In-Memory Ledger World
--- DESCRIPTION:
--- The exporter over a disk and a store held in tables, so a test can refuse
--- any single write, flush or commit and then read what is left on the disk.
--- ==============================================================================

local Isolated = require("tests.support.metrics.mutation.isolated")

local M = {}

M.DEVICE = "linux-memory"
M.FOLDER = "/m/by_device/" .. M.DEVICE
M.FILE = M.FOLDER .. "/data.sql"
M.REBUILD = M.FILE .. ".rebuild"

--- The disk: `fail[operation]` refuses it; `hold_sync` keeps a flush pending.
local function disk_of(world)
	local files, fail = world.files, world.fail
	return {
		mkdir = function(path)
			world.made = path
			return not fail.mkdir
		end,
		size = function(path) return files[path] and #files[path] or nil end,
		read_range = function(path, offset, length)
			if fail.read or not files[path] then return nil end
			world.ranges[#world.ranges + 1] = { path, offset, length }
			return files[path]:sub(offset + 1, offset + length)
		end,
		read_with_status = function(path)
			if world.status[path] then return nil, world.status[path] end
			if files[path] then return files[path], "ok" end
			return nil, "absent"
		end,
		write = function(path, text)
			-- true refuses every write, a path refuses that file alone
			if fail.write == true or fail.write == path then return false end
			files[path] = text
			return true
		end,
		write_new = function(path, text)
			if fail.write_new == path or files[path] then return false end
			files[path] = text
			return true
		end,
		append = function(path, text)
			if fail.append then return false end
			files[path] = (files[path] or "") .. (fail.short and text:sub(1, 4) or text)
			return true
		end,
		rename = function(source, destination)
			if fail.rename then return false end
			files[destination], files[source] = files[source], nil
			return true
		end,
		sync = function(path, done)
			if world.hold_sync then world.flushes[#world.flushes + 1] = { path, done } return end
			done(not fail.sync)
		end,
	}
end

--- The store: rows waiting to be exported and the meta keys. `purge_rows` counts the
--- purges it holds; `first_row(name, id, ts)` answers how many rows match the first
--- one of the file, or nil when the store refuses.
local function store_of(world, Ledger)
	local pending = {}
	local hex = function(text)
		return (text:gsub(".", function(byte) return string.format("%02x", byte:byte()) end))
	end
	return {
		query_rows = function(sql)
			if sql == Ledger.meta_query() then
				local lines = {}
				for key, value in pairs(world.meta) do
					lines[#lines + 1] = string.format('"%s"\t"%s"', key, value)
				end
				if world.purge_rows then
					lines[#lines + 1] = string.format('"%s"\t"%d"', Ledger.META.purge_rows, world.purge_rows)
				end
				return world.meta_lines or lines
			end
			local name, id, ts = sql:match("^SELECT count%(%*%) FROM ([%w_]+) WHERE id=(%d+) AND ts='([^']*)';$")
			if name then
				world.asked = { name, id, ts }
				return world.first_row and { tostring(world.first_row) } or nil
			end
			world.exports = world.exports + 1
			if world.fail.query then return nil end
			if world.malformed then return { "not a row" } end
			local after, limit = tonumber(sql:match("id>(%d+)")), tonumber(sql:match("LIMIT (%d+);$"))
			local lines = {}
			for _, row in ipairs(world.rows) do
				if row.id > after and #lines < limit then
					lines[#lines + 1] = row.id .. " " .. hex(row.date) .. " " .. hex(row.sql)
				end
			end
			return lines
		end,
		exec_sql = function(sql)
			assert(sql:match("^BEGIN IMMEDIATE;") and sql:match("\nCOMMIT;$"), "the position is written as a whole: " .. sql)
			if world.fail.commit then return false end
			for key, value in sql:gmatch("SET ([%w_]+)=([^;]*);") do pending[key] = value end
			for key, value in pairs(pending) do world.meta[key] = value end
			local covered = sql:match("INSERT OR REPLACE INTO meta %(key, value%) SELECT '([%w_]+)', count%(%*%) FROM "
				.. "events_system WHERE action='metrics_purge';")
			if covered then world.meta[covered] = tostring(world.purge_rows or 0) end
			return true
		end,
		get_meta = function() end,
	}
end

local function digests(world)
	return function()
		world.streams = world.streams + 1
		if world.fail.digest == world.streams then return nil, "no digest here" end
		local parts = {}
		return {
			update = function(text)
				if world.fail.update then return false end
				parts[#parts + 1] = text
				return true
			end,
			digest = function() return table.concat(parts) end,
		}
	end
end

--- A new exporter of the same disk and store, as a restarted daemon makes.
function M.ledger(world)
	return world.Ledger.new({ metrics_dir = "/m", identity = world.identity, store = world.store,
		fs = world.fs, digest_stream = digests(world), now_ts = function() return "NOW" end, logger = world.logger,
		after_purge = function()
			world.told = (world.told or 0) + 1
			return world.copy_answer == nil or world.copy_answer
		end })
end

--- Adds rows waiting in the store.
function M.add(world, count, date)
	for _ = 1, count do
		local id = #world.rows + 1
		world.rows[id] = { id = id, date = date or "2026-11-05", sql = "ROW " .. id .. ";" }
	end
end

--- Loads the exporter over a new world.
--- @param body function (world, exporter, log_lines)
function M.with(body)
	local render = require("metrics.engine.queries").render
	Isolated.with("metrics.engine.ledger", {
		["metrics.engine.queries"] = {
			params = function() return { "device_id", "id" } end,
			render = function(name, format, row)
				if name == "ledger.count_row" then return render(name, format, row) end
				assert(name == "meta.set" and format == "cli_json", "only meta keys are written")
				return "SET " .. row.key .. "=" .. row.value .. ";"
			end,
		},
	}, function(Ledger, lines)
		local world = { files = {}, fail = {}, status = {}, meta = {}, rows = {}, flushes = {}, ranges = {},
			exports = 0, streams = 0, Ledger = Ledger,
			identity = { device_id = M.DEVICE, name = "n" } }
		world.fs, world.store = disk_of(world), store_of(world, Ledger)
		world.logger = {
			info = function(tag, message, ...) lines[#lines + 1] = "info " .. message:format(...) .. " [" .. tag .. "]" end,
			warn = function(tag, message, ...) lines[#lines + 1] = "warn " .. message:format(...) .. " [" .. tag .. "]" end,
		}
		body(world, M.ledger(world), lines)
	end)
end

--- Steps until the export is over; answers the last status.
function M.run(exporter)
	for _ = 1, 30 do
		local status, reason = exporter:step()
		if status ~= "more" then return status, reason end
	end
	error("the export never ended")
end

return M
