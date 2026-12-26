--- _shared/tests/lua/metrics/transfer/text_migration_surface_contract.lua

--- ==============================================================================
--- MODULE: Typed-Text Migration Surface Edge Contract
--- DESCRIPTION:
--- Which ports the sealing surface refuses and why, what it cancels and when,
--- which device a pass runs for, and the work a finished pass leaves to be done.
--- ==============================================================================

local M = {}

local Driver = require("metrics.engine.privacy.text_migration_driver")

local DEVICE = "local-device"

--- An empty ledger, a scripted scheduler and a recording logger.
local function world(extra)
	local w = { logged = {}, fetched = {}, queue = {}, cancelled = {}, available = true, rows = {} }
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "debug", "warn", "error" }) do
		logger[level] = function(tag, message) w.logged[#w.logged + 1] = level .. " " .. tag .. " " .. message end
	end
	local backend = {
		available = function() return w.available end,
		count = function() return #w.rows end,
		clear_rich_text = function() return true end,
		get_cursor = function() return w.cursor end,
		set_cursor = function(value) w.cursor = value return true end,
		fetch = function(device) w.fetched[#w.fetched + 1] = device return {} end,
		apply = function() return true end,
	}
	w.scheduler = { gap_sec = 1 }
	w.scheduler.after = function(_, fn)
		if w.refuse then return nil, false end
		w.queue[#w.queue + 1] = fn
		return { fn = fn }, true
	end
	w.scheduler.cancel = function(handle) w.cancelled[#w.cancelled + 1] = handle end
	local ports = { logger = logger, log_tag = "TEST", backend = backend,
		cipher = { vault_state = function() return "unlocked" end } }
	for name, value in pairs(extra or {}) do ports[name] = value == true and w[name] or value end
	w.ports = ports
	w.module = assert(Driver.new(ports))
	--- Runs the armed slices until none is left.
	function w.run()
		local ran = 0
		while #w.queue > 0 and ran < 40 do
			ran = ran + 1
			table.remove(w.queue, 1)()
		end
		return ran
	end
	return w
end

local function count(w, needle)
	local found = 0
	for _, line in ipairs(w.logged) do
		if line:find(needle, 1, true) then found = found + 1 end
	end
	return found
end

--- A refused timer.
local function refused_timer_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_driver: a refused timer", function()
		helpers.it("cancels nothing when the refusal gave no handle", function()
			local w = world({ scheduler = true })
			local asked = 0
			w.scheduler.cancel = function() asked = asked + 1 end
			w.refuse = true
			helpers.assert_eq({ w.module.start(DEVICE), asked }, { false, 0 })
		end)
	end)
end

--- What the constructor refuses.
local function port_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_driver: its ports", function()
		helpers.it("says which port it refuses", function()
			local function refused(why, ports)
				local module, reason = Driver.new(ports)
				helpers.assert_nil(module, why)
				helpers.assert_eq(reason, why)
			end
			refused("ports are required", nil)
			refused("ports are required", "ports")
			local function nothing() end
			local scheduler = "scheduler needs after, cancel and gap_sec"
			for _, given in ipairs({ "timers", { cancel = nothing, gap_sec = 1 }, { after = nothing, gap_sec = 1 },
				{ after = nothing, cancel = nothing }, { after = nothing, cancel = nothing, gap_sec = "1" } }) do
				refused(scheduler, { scheduler = given })
			end
			refused("device_id must be a function", { device_id = "dev" })
			refused("the runner needs a logger, a log tag, a cipher and a backend", {})
		end)
	end)
end

--- Devices, cancellation and the slices.
local function pass_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_driver: a pass", function()
		helpers.it("runs for the device asked for, and for the port's without one", function()
			local w = world({ device_id = function() return "writer" end })
			helpers.assert_eq(w.module.start(DEVICE), true)
			w.module.pump()
			helpers.assert_eq(w.fetched, { DEVICE })
			local plain = world()
			helpers.assert_eq(plain.module.start(), false, "no device and no port to ask")
		end)

		helpers.it("is not in flight when the ledger is closed", function()
			local w = world({ scheduler = true })
			w.available = false
			helpers.assert_eq(w.module.start(DEVICE), false)
			helpers.assert_eq(#w.queue, 0)
		end)

		helpers.it("cancels no timer that already fired, and an armed one once", function()
			local w = world({ scheduler = true })
			w.module.start(DEVICE)
			w.run()
			w.module.cancel()
			helpers.assert_eq(#w.cancelled, 0)
			w = world({ scheduler = true })
			w.module.start(DEVICE)
			w.module.cancel()
			w.module.cancel()
			helpers.assert_eq(#w.cancelled, 1)
		end)

		helpers.it("cancels nothing for a timer refused without a handle, and says it paused", function()
			local w = world({ scheduler = true })
			w.refuse = true
			helpers.assert_eq(w.module.start(DEVICE), false)
			helpers.assert_eq(#w.cancelled, 0)
			helpers.assert_eq(count(w, "error TEST At-rest migration paused"), 1)
		end)

		helpers.it("is only restarted, never canceled, without a scheduler", function()
			local w = world()
			w.module.start(DEVICE)
			w.module.start(DEVICE)
			helpers.assert_eq(count(w, "cancelled"), 0)
		end)
	end)
end

--- The work a finished pass leaves.
local function follow_up_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_migration_driver: what a finished pass leaves", function()
		helpers.it("is done in slices of its own until none is left", function()
			local left, done = 3, 0
			local w
			w = world({ scheduler = true, follow_up = function()
				helpers.assert_true(w.module.get_progress().completed)
				done, left = done + 1, left - 1
				return left > 0
			end })
			w.module.start(DEVICE)
			local slices = w.run()
			helpers.assert_eq(done, 3)
			helpers.assert_true(slices > 3)
			helpers.assert_eq(#w.queue, 0)
		end)

		helpers.it("is not begun by a pass that stopped", function()
			local done = 0
			local w = world({ scheduler = true, follow_up = function() done = done + 1 return false end })
			w.module._set_backend({
				available = function() return true end, count = function() return 0 end,
				clear_rich_text = function() return true end, get_cursor = function() return nil end,
				set_cursor = function() return true end, fetch = function() return nil end,
			})
			w.module.start(DEVICE)
			w.run()
			helpers.assert_eq(done, 0)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	port_cases(helpers)
	refused_timer_cases(helpers)
	pass_cases(helpers)
	follow_up_cases(helpers)
end

return M
