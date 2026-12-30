--- tests/unit/updater/engine/archive/test_output_reservation.lua

--- ==============================================================================
--- MODULE: Archive Output Reservation Tests
--- DESCRIPTION:
--- A lease is handed out only for exact arguments, a live owner inside its
--- deadline, a real descriptor and an armed timer. Every refusal leaves no open
--- descriptor behind, and nothing uncertain is ever reported as settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Output = require("updater.engine.archive_output")
local World = require("tests.unit.updater.engine.archive.output_world")

local NAN, HUGE = 0 / 0, math.huge

helpers.describe("Archive output reservation arguments", function()
	helpers.it("requires a port table and a function observer, naming what is wrong", function()
		local ok, err = pcall(Output.new, nil)
		helpers.assert_true(not ok and tostring(err):find("archive output ports required", 1, true) ~= nil)
		ok, err = pcall(Output.new, "ports")
		helpers.assert_true(not ok and tostring(err):find("archive output ports required", 1, true) ~= nil)
		ok, err = pcall(Output.new, { retain_owner = true })
		helpers.assert_true(not ok
			and tostring(err):find("archive owner observer must be a function", 1, true) ~= nil)
		helpers.assert_type(Output.new({}).reserve, "function")
	end)

	helpers.it("refuses each invalid argument before asking any port anything", function()
		local world = World.new()
		local current = world.current_fn
		local calls, opens = world.current_calls, world.opens
		local refused = {
			{ 5, world.owner, current, 100 }, { "", world.owner, current, 100 },
			{ "/a\0b", world.owner, current, 100 }, { "\0/a", world.owner, current, 100 },
			{ "/owned", nil, current, 100 }, { "/owned", world.owner, nil, 100 },
			{ "/owned", world.owner, true, 100 }, { "/owned", world.owner, current, nil },
			{ "/owned", world.owner, current, "100" }, { "/owned", world.owner, current, NAN },
			{ "/owned", world.owner, current, HUGE }, { "/owned", world.owner, current, -HUGE },
		}
		for index, arguments in ipairs(refused) do
			local lease, receipt = world.factory.reserve(arguments[1], arguments[2], arguments[3], arguments[4])
			helpers.assert_nil(lease, "case " .. index)
			helpers.assert_nil(receipt, "case " .. index)
		end
		helpers.assert_eq(world.opens, opens)
		helpers.assert_eq(world.current_calls, calls)
	end)

	helpers.it("opens exactly the captured directory and arms exactly the captured deadline", function()
		local world = World.new()
		helpers.assert_eq(world.opened, "/owned")
		helpers.assert_eq(world.armed, 100)
		helpers.assert_eq(world.lease:is_settled(), false)
	end)
end)

helpers.describe("Archive output allocation", function()
	helpers.it("accepts descriptor zero", function()
		local world = World.new(function(w) w.open = function() return 0 end end)
		helpers.assert_not_nil(world.lease)
		world:begin()
		helpers.assert_eq(world.truncated[1].fd, 0)
	end)

	helpers.it("reports a refused open with its verified errno and settles with no close", function()
		local world = World.new(function(w)
			w.open = function() return nil, { errno = "ENOSPC" } end
		end, true)
		helpers.assert_nil(world.lease)
		helpers.assert_eq(world.refusal.stage, "file_create")
		helpers.assert_eq(world.refusal.backend, "native_fs")
		helpers.assert_eq(world.refusal.native_errno_domain, "posix")
		helpers.assert_eq(world.refusal.failure_provenance, "verified")
		helpers.assert_eq(world.refusal.native_errno, "ENOSPC")
		helpers.assert_eq(world.observed:is_settled(), true)
		helpers.assert_eq(world.closes, 0)
		helpers.assert_nil(world.armed)
	end)

	helpers.it("calls a failure without a named errno unknown", function()
		for _, answer in ipairs({ { errno = 28 }, {}, "EIO" }) do
			local world = World.new(function(w) w.open = function() return nil, answer end end)
			helpers.assert_eq(world.refusal.failure_provenance, "unknown")
		end
	end)

	helpers.it("tells the registry that a refused open holds nothing", function()
		local fired = 0
		local world = World.new(function(w)
			w.open = function() return nil end
			w.retain = function(_, lease) return lease:on_settled(function() fired = fired + 1 end) end
		end)
		helpers.assert_eq(world.refusal.stage, "file_create")
		helpers.assert_eq(fired, 1)
	end)

	helpers.it("accepts no other value as a descriptor", function()
		for _, value in ipairs({ -1, 1.5, "7" }) do
			local world = World.new(function(w) w.open = function() return value end end, true)
			helpers.assert_nil(world.lease, tostring(value))
			helpers.assert_eq(world.refusal.stage, "file_create")
			helpers.assert_eq(world.closes, 0)
			helpers.assert_eq(world.observed:is_settled(), true)
		end
	end)

	helpers.it("never reports a lease settled after an open that threw", function()
		local world = World.new(function(w) w.open = function() error("allocated, then threw") end end, true)
		helpers.assert_nil(world.lease)
		helpers.assert_eq(world.refusal.failure_provenance, "unknown")
		local fired = 0
		helpers.assert_true(world.observed:on_settled(function() fired = fired + 1 end))
		world.observed:cancel()
		helpers.assert_eq(world.observed:is_settled(), false)
		helpers.assert_eq(fired, 0)
		helpers.assert_eq(world.closes, 0)
	end)
end)

--- Reserves with an owner that stops being acceptable in the given way.
local function refused_before_open(configure)
	local fired = 0
	local world = World.new(function(w)
		configure(w)
		w.retain = function(_, lease) return lease:on_settled(function() fired = fired + 1 end) end
	end)
	helpers.assert_nil(world.lease)
	helpers.assert_nil(world.refusal)
	helpers.assert_eq(world.opens, 0)
	helpers.assert_eq(world.observed:is_settled(), true)
	helpers.assert_eq(fired, 1)
end

helpers.describe("Archive output admission at reservation", function()
	helpers.it("opens nothing unless the owner answers true and the clock is before the deadline", function()
		refused_before_open(function(w) w.on_current = function() error("gone") end end)
		refused_before_open(function(w) w.current = "true" end)
		refused_before_open(function(w) w.now = 100 end)
		refused_before_open(function(w) w.now = NAN end)
		refused_before_open(function(w) w.now = "0" end)
		refused_before_open(function(w) w.on_clock = function() error("no clock") end end)
		refused_before_open(function(w)
			w.on_current = function() w.observed:cancel() end
		end)
	end)

	helpers.it("closes a descriptor whose owner retired during the open, arming no timer", function()
		local world = World.new(function(w)
			w.open = function() w.current = false; return 7 end
		end, true)
		helpers.assert_nil(world.lease)
		helpers.assert_eq(world.closes, 1)
		helpers.assert_eq(world.closed_fd, 7)
		helpers.assert_nil(world.armed)
		helpers.assert_eq(world.observed:is_settled(), true)
	end)

	helpers.it("hands out no lease when the owner cancels at the last admission", function()
		local world = World.new(function(w)
			w.on_current = function()
				if w.current_calls == 3 then w.observed:cancel() end
			end
		end, true)
		helpers.assert_eq(world.current_calls, 3)
		helpers.assert_nil(world.lease)
		helpers.assert_eq(world.closes, 1)
	end)

	helpers.it("hands out no lease when the owner answers false at the last admission", function()
		local world = World.new(function(w)
			w.on_current = function() if w.current_calls == 3 then return false end end
		end)
		helpers.assert_nil(world.lease)
		helpers.assert_eq(world.closes, 1)
		helpers.assert_true(world.timer_cancels > 0)
	end)
end)

helpers.describe("Archive output deadline timer", function()
	local function refuses(arm, settles)
		local world = World.new(function(w) w.arm = arm end, true)
		helpers.assert_nil(world.lease)
		helpers.assert_eq(world.closes, 1)
		helpers.assert_eq(world.observed:is_settled(), settles)
	end

	helpers.it("retains forever a lease whose timer allocation is ambiguous", function()
		refuses(function() error("armed, then threw") end, false)
		refuses(function() return nil end, false)
		refuses(function() return true end, false)
		for _, method in ipairs({ "is_settled", "cancel", "on_settled" }) do
			refuses(function(w)
				w.timer[method] = nil
				w.timer.settled = true
				return w.timer
			end, false)
		end
	end)

	helpers.it("refuses a timer that did not start or refused its listener", function()
		refuses(function(w) w.timer.started = false; return w.timer end, false)
		refuses(function(w) w.timer.started = "true"; return w.timer end, false)
		refuses(function(w) w.timer.on_settled = function() return "yes" end; return w.timer end, false)
		refuses(function(w)
			w.timer.on_settled = function() error("no listener") end
			return w.timer
		end, false)
	end)

	helpers.it("retires the lease when the timer expires", function()
		local world = World.new()
		world.expire()
		helpers.assert_eq(world.closes, 1)
		helpers.assert_eq(world.lease:is_settled(), false)
		world.timer:ack()
		helpers.assert_eq(world.lease:is_settled(), true)
		helpers.assert_nil(world.lease:begin())
	end)
end)

helpers.describe("Archive output owner observer", function()
	local function refused(retain)
		local fired = 0
		local world = World.new(function(w)
			w.retain = function(self, lease)
				lease:on_settled(function() fired = fired + 1 end)
				return retain(self, lease)
			end
		end)
		helpers.assert_nil(world.lease)
		helpers.assert_eq(world.opens, 0)
		helpers.assert_eq(fired, 1)
		helpers.assert_eq(world.observed:is_settled(), true)
	end

	helpers.it("allocates nothing unless the observer retains the lease", function()
		refused(function() return false end)
		refused(function() return "yes" end)
		refused(function() error("registry refused") end)
		refused(function(_, lease) lease:cancel(); return true end)
	end)

	helpers.it("reports nothing settled while the reservation is still running", function()
		local fired, inside = 0, nil
		local world = World.new(function(w)
			w.retain = function(_, lease)
				lease:on_settled(function() fired = fired + 1 end)
				lease:cancel()
				inside = { fired, lease:is_settled(), lease:begin() }
				return true
			end
		end)
		helpers.assert_nil(world.lease)
		helpers.assert_eq(inside, { 0, false })
		helpers.assert_eq(fired, 1)
		helpers.assert_eq(#world.truncated, 0)
	end)
end)

helpers.describe("Archive output settlement listeners", function()
	helpers.it("accepts only functions", function()
		local world = World.new()
		helpers.assert_eq(world.lease:on_settled(5), false)
		helpers.assert_eq(world.lease:on_settled(nil), false)
		world.lease:cancel()
		world.timer:ack()
		helpers.assert_eq(world.lease:on_settled("late"), false)
	end)

	helpers.it("fires each listener once, after both the descriptor and the timer", function()
		local world = World.new()
		local fired = 0
		helpers.assert_true(world.lease:on_settled(function() fired = fired + 1 end))
		world.lease:cancel()
		helpers.assert_eq(world.closes, 1)
		helpers.assert_eq(fired, 0)
		world.timer:ack()
		helpers.assert_eq(fired, 1)
		world.lease:cancel()
		world.timer:ack()
		helpers.assert_eq(fired, 1)
		helpers.assert_true(world.lease:on_settled(function() fired = fired + 10 end))
		helpers.assert_eq(fired, 11)
	end)

	helpers.it("fires when the descriptor closes after the timer already answered", function()
		local world = World.new()
		world:begin()
		local fired = 0
		world.lease:on_settled(function() fired = fired + 1 end)
		world.lease:cancel()
		world.timer:ack()
		helpers.assert_eq(fired, 0)
		world:finish_stream()
		helpers.assert_eq(fired, 1)
	end)

	helpers.it("retains an unsettled lease its caller dropped", function()
		local weak = setmetatable({}, { __mode = "k" })
		local timers = {}
		do
			local world = World.new()
			weak[world.lease] = true
			timers[1] = world.timer
			world.lease = nil
		end
		timers[1] = nil
		collectgarbage("collect")
		collectgarbage("collect")
		local lease = next(weak)
		helpers.assert_not_nil(lease, "an unsettled lease still owns its descriptor")
		lease:cancel()
		lease = nil
		collectgarbage("collect")
		helpers.assert_not_nil(next(weak), "the timer has not answered yet")
	end)

	helpers.it("releases a fully settled lease for collection", function()
		local weak = setmetatable({}, { __mode = "k" })
		do
			local world = World.new()
			weak[world.lease] = true
			world.lease:cancel()
			world.timer:ack()
			helpers.assert_eq(world.lease:is_settled(), true)
		end
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(next(weak))
	end)
end)

helpers.describe("Archive output deadline during the reservation", function()
	helpers.it("closes the file and the timer when the deadline fires while it is armed", function()
		local world = World.new(function(w)
			w.arm = function() w.expire(); return w.timer end
		end, true)
		helpers.assert_nil(world.lease)
		helpers.assert_eq({ world.closes, world.closed_fd, world.timer_cancels }, { 1, World.FD, 1 })
		world.timer:ack()
		helpers.assert_eq(world.observed:is_settled(), true)
	end)
end)
