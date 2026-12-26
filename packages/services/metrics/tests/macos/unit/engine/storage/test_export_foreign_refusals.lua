--- tests/unit/metrics/engine/storage/test_export_foreign_refusals.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Import Refusals
--- DESCRIPTION:
--- A sibling device's folder is imported only when its own identity file names
--- it and its committed offset is a byte count. Everything else leaves the
--- database untouched and the reader released.
--- ==============================================================================

local helpers = require("tests.helpers")

local BATCH = "BEGIN TRANSACTION;\nINSERT INTO t VALUES(1);\nCOMMIT;\n"

--- Runs one import of a scripted metrics tree.
--- @param world table { entries, json = { id = text }, watermark, size, poll }
--- @return table|nil synced, string|nil reason, table world
local function import(world)
	world.executed, world.opened, world.closed, world.inserted = {}, {}, 0, {}
	local synced, reason
	helpers.with_stub_scope({ "core.fs.engine.dir", "diagnostics.adapters.foreign_ledger_snapshot",
		"metrics.engine.reader.export", "core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.fs.engine.dir"] = { try_entries = function()
			return world.entries, world.list_error == nil, world.list_error
		end }
		local snapshot = {
			open = function(path, size, watermark)
				table.insert(world.opened, { path, size, watermark })
				return { handle = {}, expected_offset = watermark }
			end,
			start = function() return true end,
			poll = function()
				if world.poll then return world.poll() end
				return "done", { chunk = BATCH, offset = 0, applied_to = #BATCH, digest = "d" }
			end,
			close = function() world.closed = world.closed + 1 return true end,
		}
		local db = {
			prepare = function()
				return { bind_values = function(_, ...) table.insert(world.inserted, { ... }) end,
					step = function() end, finalize = function() end }
			end,
			nrows = function()
				local served = false
				return function()
					if not served and world.watermark ~= false then
						served = true
						return { imported_data_sql_size = world.watermark or 0 }
					end
				end
			end,
			exec = function(_, sql) table.insert(world.executed, sql) return 0 end,
			errmsg = function() return "?" end,
		}
		local Export = helpers.load_with_stubs("metrics.engine.reader.export", {
			fs = { attributes = function(path)
				if world.missing and path:find(world.missing) then return nil end
				return { size = world.size or #BATCH }
			end },
		})
		-- load_with_stubs drops the snapshot port before loading its owner
		local function replace(fn, wanted, value)
			for index = 1, math.huge do
				local name, current = debug.getupvalue(fn, index)
				if not name then return nil end
				if name == wanted then
					if value then debug.setupvalue(fn, index, value) end
					return current
				end
			end
		end
		local read_tail = replace(Export.sync_foreign_data_sql, "_read_foreign_sql_tail")
		replace(read_tail, "ForeignLedgerSnapshot", snapshot)
		Export.init({ paths = { metrics_dir = "/m/" }, device_id = "local", get_db = function() return db end })
		local original = io.open
		io.open = function(path)
			local id = path:match("/by_device/([^/]+)/device%.json$")
			local text = id and (world.json or {})[id]
			if not text then return nil end
			return { read = function() return text end, close = function() end }
		end
		local ok, first, second = pcall(Export.sync_foreign_data_sql)
		io.open = original
		assert(ok, tostring(first))
		synced, reason = first, second
	end)
	return synced, reason, world
end

local function identity(id, extra) return '{"device_id":"' .. id .. '"' .. (extra or "") .. "}" end

helpers.describe("foreign ledger import", function()
	helpers.it("imports a sibling once and never this device's own folder", function()
		local synced, reason, world = import({ entries = { ".", "..", "local", "peer" },
			json = { ["local"] = identity("local"), peer = identity("peer", ',"name":"Studio","os":"linux"') } })
		helpers.assert_nil(reason)
		helpers.assert_eq(synced, { "peer" })
		helpers.assert_eq(#world.opened, 1)
		helpers.assert_eq(world.opened[1], { "/m/by_device/peer/data.sql", #BATCH, 0 })
		helpers.assert_eq(world.executed[1], BATCH)
		local row = world.inserted[1]
		helpers.assert_eq({ row[1], row[2], row[3], row[4], row[5] }, { "peer", "Studio", "linux", "", "" })
	end)

	helpers.it("names a device that says nothing about itself with placeholders", function()
		local _, _, world = import({ entries = { "peer" },
			json = { peer = identity("peer", ',"created_at":"2026-01-01"') } })
		local row = world.inserted[1]
		helpers.assert_eq({ row[2], row[3], row[6] }, { "?", "?", "2026-01-01" })
	end)

	for name, text in pairs({ ["another device"] = identity("other"), ["no identity"] = "{}",
		["a number"] = '{"device_id":3}', ["cut JSON"] = '{"device_id":"pe' }) do
		helpers.it("refuses a folder whose identity file names " .. name, function()
			local synced, _, world = import({ entries = { "peer" }, json = { peer = text } })
			helpers.assert_eq(synced, {})
			helpers.assert_eq({ #world.opened, #world.executed, #world.inserted }, { 0, 0, 0 })
		end)
	end

	helpers.it("refuses a folder without a readable identity, ledger or device row", function()
		for _, case in ipairs({
			{ entries = { "peer" }, json = {} },
			{ entries = { "peer" }, json = { peer = identity("peer") }, missing = "data%.sql" },
			{ entries = { "peer" }, json = { peer = identity("peer") }, missing = "device%.json" },
			{ entries = { "peer" }, json = { peer = identity("peer") }, watermark = false },
			{ entries = { "peer" }, json = { peer = identity("peer") }, size = 0 },
		}) do
			local synced, _, world = import(case)
			helpers.assert_eq(synced, {})
			helpers.assert_eq({ #world.opened, #world.executed }, { 0, 0 })
		end
	end)

	helpers.it("refuses a committed offset that is not a byte count", function()
		for _, watermark in ipairs({ -1, 1.5, math.huge, "x" }) do
			local synced, _, world = import({ entries = { "peer" }, json = { peer = identity("peer") },
				watermark = watermark })
			helpers.assert_eq(synced, {}, tostring(watermark))
			helpers.assert_eq({ #world.opened, #world.executed }, { 0, 0 }, tostring(watermark))
		end
	end)

	helpers.it("applies nothing when the verified bytes do not end on a batch", function()
		for _, receipt in ipairs({
			{ chunk = BATCH .. "BEGIN", offset = 0, applied_to = #BATCH + 5, digest = "d" },
			{ chunk = BATCH, offset = 0, applied_to = #BATCH + 1, digest = "d" },
			{ chunk = "", offset = 0, applied_to = 0, digest = "d" },
		}) do
			local synced, _, world = import({ entries = { "peer" }, json = { peer = identity("peer") },
				poll = function() return "done", receipt end })
			helpers.assert_eq(synced, {})
			helpers.assert_eq(#world.executed, 0)
		end
	end)

	helpers.it("reports a folder it cannot list instead of claiming an empty import", function()
		local synced, reason = import({ entries = {}, list_error = "denied" })
		helpers.assert_nil(synced)
		helpers.assert_true(reason:find("denied", 1, true) ~= nil)
	end)
end)
