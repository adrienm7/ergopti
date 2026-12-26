--- tests/unit/metrics/engine/storage/test_ledger_refused_write.lua

--- ==============================================================================
--- MODULE: A Refused Ledger Write Is Tried Again
--- DESCRIPTION:
--- A full disk or an unreachable share refuses the export of this device's
--- ledger. The exporter kept that refusal until the daemon restarted, so the
--- other computers saw none of the later statistics, even once the disk had
--- room again.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Ledger = require("metrics.engine.ledger")
local Store = require("tests.support.metrics.ledger_store")

local TICK_MS = 250

--- The native ports of a disk that can be full: an append keeps the bytes that
--- still fitted, a new file is refused.
local function fillable(ports, disk)
	local append, write = ports.append, ports.write
	ports.append = function(path, text)
		if not disk.full then return append(path, text) end
		append(path, text:sub(1, 8))
		return false
	end
	ports.write = function(path, text)
		if disk.full then return false end
		return write(path, text)
	end
	return ports
end

--- Ticks the export until `done()` or the time is spent.
local function tick(DeviceLedger, clock, duration_ms, done)
	local until_ms = clock.now + duration_ms
	while clock.now < until_ms and not (done and done()) do
		clock.now = clock.now + TICK_MS
		DeviceLedger.pump()
		require("luv").run("once")
	end
end

helpers.describe("Linux metrics ledger after a refused write", function()
	if not Store.available then return end

	it("linux-ledger-retry: the export resumes once the disk takes writes again", function()
		local restore = helpers.keep_loaded({ "metrics.engine.journal.device_ledger" })
		package.loaded["metrics.engine.journal.device_ledger"] = nil
		local Monotonic = require("core.logger.engine.monotonic")
		local Activity = require("core.events.input_activity")
		local real_now, real_ports = Monotonic.now_ms, Ledger.native_ports
		local clock, disk = { now = 1000000 }, { full = false }
		Monotonic.now_ms = function() return clock.now end
		Activity._reset()
		local ok, failure = pcall(function()
			local dir = Store.temp_dir()
			local db = dir .. "/metrics.sqlite"
			local store = Store.new_store(db)
			local last = Store.insert_rows(db, 1, "2026-11-05")
			local DeviceLedger = require("metrics.engine.journal.device_ledger")
			Ledger.native_ports = function() return fillable(real_ports(), disk) end
			DeviceLedger.reset(store)
			DeviceLedger.start({ device_id = Store.DEVICE, name = "host", os = "linux", os_version = "",
				host_signature = "machine", created_at = Store.TS, schema_version = 1 }, dir .. "/metrics")
			Ledger.native_ports = real_ports
			local function exported(id)
				return function() return store.get_meta(Ledger.META.cursor) == tostring(id) end
			end
			tick(DeviceLedger, clock, 30000, exported(last))
			helpers.assert_true(exported(last)(), "the first rows are exported")

			last = Store.insert_rows(db, last + 1, "2026-11-06")
			disk.full = true
			DeviceLedger.request_export()
			tick(DeviceLedger, clock, 5000)
			helpers.assert_true(DeviceLedger.status(Store.DEVICE).refusal ~= nil, "the refusal is reported")

			disk.full = false
			local interval = require("core.timing.engine.timings").ms("keystats", "ledger_import_interval_ms")
			tick(DeviceLedger, clock, 2 * interval, exported(last))
			helpers.assert_true(exported(last)(), "the later rows reach the ledger without a restart")
			local text = Store.read(DeviceLedger.status(Store.DEVICE).path)
			helpers.assert_eq(Store.dump(Store.replay(text)), Store.dump(db))
		end)
		Monotonic.now_ms, Ledger.native_ports = real_now, real_ports
		Activity._reset()
		restore()
		if not ok then error(failure, 0) end
	end)
end)
