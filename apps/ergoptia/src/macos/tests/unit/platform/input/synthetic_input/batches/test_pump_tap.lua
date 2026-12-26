--- tests/unit/platform/input/synthetic_input/batches/test_pump_tap.lua

--- ==============================================================================
--- MODULE: Synthetic Pump Tap Ownership
--- DESCRIPTION:
--- Drives the native event tap that hands deferred output to Quartz through every
--- refusal of its creation, start, probe and stop. A refused tap fails the batch
--- visibly, and no second tap is ever opened while the first one may still run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local CAUSE = "tap boundary refused"


--- Runs a world whose native taps are shaped before the adapter sees them.
--- @param shape function function(tap, index).
--- @param callback function function(world).
local function with_taps(shape, callback)
	Batches.run(callback, nil, function(fixture)
		Batches.shape_constructor(fixture.eventtap, "new", shape)
	end)
end


--- Sends one stroke and returns how its transaction ended.
--- @param world table Batches world.
--- @return string|nil status
local function send(world)
	local record = world.queue("x")
	world.settle()
	return record.completions[1]
end


local REFUSED_CREATIONS = {
	{ name = "raises", make = function() error(CAUSE, 0) end, cause = CAUSE },
	{ name = "returns nothing", make = function() return nil end, cause = "no usable tap" },
	{ name = "returns a tap that cannot start", make = function() return { stop = function() end } end,
		cause = "table:" },
}

local REFUSED_STARTS = {
	{ name = "raises", start = function() error(CAUSE, 0) end, cause = CAUSE },
	{ name = "returns false", start = function() return false end, cause = "false" },
	{ name = "returns nothing", start = function() return nil end, cause = "nil" },
}

local REFUSED_PROBES = {
	{ name = "reads disabled", probe = function() return false end, cause = "CGEventTapCreate failed" },
	{ name = "answers something else than true", probe = function() return 1 end, cause = "CGEventTapCreate failed" },
}

local REFUSED_STOPS = {
	{ name = "stop raises", field = "stop", refuse = function() error(CAUSE, 0) end, cause = CAUSE },
	{ name = "stop returns false", field = "stop", refuse = function() return false end, cause = "stop returned false" },
	{ name = "stop returns nothing", field = "stop", refuse = function() return nil end, cause = "stop returned nil" },
	{ name = "the state cannot be read", field = "isEnabled", refuse = function() error(CAUSE, 0) end, cause = CAUSE },
	{ name = "the tap still runs", field = "isEnabled", refuse = function() return true end, cause = "remains enabled" },
	{ name = "the state reads nothing", field = "isEnabled", refuse = function() return nil end, cause = "remains enabled" },
}


helpers.describe("synthetic input batches: a pump that cannot open", function()
	helpers.it("fails the batch, names the cause and opens a fresh tap for the next one", function()
		for _, case in ipairs(REFUSED_CREATIONS) do
			Batches.run(function(world)
				helpers.assert_eq(send(world), "failed", "creation " .. case.name .. ": the batch must fail")
				world.assert_one_line("error", "Cannot create", "creation " .. case.name .. " is reported")
				world.assert_one_line("error", case.cause, "creation " .. case.name .. " names its cause")
				helpers.assert_eq(world.input.stats().pump_started, false, "no pump may be announced")
				helpers.assert_eq(world.fixture.trigger_posts, 0, "nothing may be posted without a pump")
				world.fixture.healthy = true
				helpers.assert_eq(send(world), "complete", "creation " .. case.name .. ": the next batch must recover")
			end, nil, function(fixture)
				local native_new = fixture.eventtap.new
				fixture.eventtap.new = function(...)
					if fixture.healthy then return native_new(...) end
					return case.make()
				end
			end)
		end
	end)

	helpers.it("retires a tap whose start is refused before opening another", function()
		for _, case in ipairs(REFUSED_STARTS) do
			with_taps(function(tap, index)
				if index == 1 then
					local native_start = tap.start
					tap.start = function(self) native_start(self); return case.start() end
				end
			end, function(world)
				helpers.assert_eq(send(world), "failed", "start " .. case.name .. ": the batch must fail")
				world.assert_one_line("error", "Cannot start synthetic batch pump - " .. case.cause,
					"start " .. case.name .. " names its cause")
				local refused = world.fixture.taps[1]
				helpers.assert_eq(refused.stop_count, 1, "the refused tap must be stopped once")
				helpers.assert_eq(refused.enabled, false, "the refused tap may not keep running")
				helpers.assert_eq(world.fixture.trigger_posts, 0, "nothing may be posted through it")
				helpers.assert_eq(send(world), "complete", "start " .. case.name .. ": the next batch must recover")
				helpers.assert_eq(#world.fixture.taps, 2, "exactly one successor may be opened")
			end)
		end
	end)
end)


helpers.describe("synthetic input batches: a pump that does not prove it runs", function()
	helpers.it("retires a tap that does not prove it is enabled", function()
		for _, case in ipairs(REFUSED_PROBES) do
			with_taps(function(tap, index)
				if index ~= 1 then return end
				local native_probe = tap.isEnabled
				tap.isEnabled = function(self)
					if self.stop_count > 0 then return native_probe(self) end
					return case.probe()
				end
			end, function(world)
				helpers.assert_eq(send(world), "failed", "a tap that " .. case.name .. " must fail the batch")
				world.assert_one_line("error", "did not enable - " .. case.cause, "a tap that " .. case.name .. " is reported")
				helpers.assert_eq(world.fixture.taps[1].stop_count, 1, "the unproven tap must be stopped")
				helpers.assert_eq(send(world), "complete", "the next batch must recover")
				helpers.assert_eq(#world.fixture.taps, 2, "exactly one successor may be opened")
			end)
		end
	end)

	helpers.it("names the native error of a state that cannot be read", function()
		with_taps(function(tap, index)
			if index ~= 1 then return end
			local native_probe = tap.isEnabled
			tap.isEnabled = function(self)
				if self.stop_count > 0 then return native_probe(self) end
				error(CAUSE, 0)
			end
		end, function(world)
			helpers.assert_eq(send(world), "failed", "an unreadable state must fail the batch")
			world.assert_one_line("error", "did not enable - " .. CAUSE, "the native error is named")
			helpers.assert_eq(send(world), "complete", "the next batch must recover")
		end)
	end)

	helpers.it("keeps owning a tap that has no state to read", function()
		with_taps(function(tap, index)
			if index == 1 then tap.isEnabled = nil end
		end, function(world)
			helpers.assert_eq(send(world), "failed", "a tap without a state must fail the batch")
			world.assert_one_line("error", "Cannot verify", "the missing state is reported")
			helpers.assert_eq(world.fixture.trigger_posts, 0, "nothing may be posted through an unverified tap")
			helpers.assert_eq(send(world), "failed", "a tap that may still run blocks its successor")
			helpers.assert_eq(#world.fixture.taps, 1, "no second tap may be opened beside it")
			world.fixture.taps[1].isEnabled = function(self) return self.enabled end
			helpers.assert_eq(send(world), "complete", "the batch after its proven stop must pass")
			helpers.assert_eq(#world.fixture.taps, 2, "one successor may be opened after the proven stop")
		end)
	end)
end)


helpers.describe("synthetic input batches: a pump without the Accessibility permission", function()
	helpers.it("fails the batch at once, and sends the next one after the grant", function()
		Batches.run(function(world)
			local gate = require("keyboard.adapters.event_tap_gate")
			gate.close("test")
			local withheld = send(world)
			local posted = world.fixture.trigger_posts
			gate.open("test")
			helpers.assert_eq({ withheld, posted }, { "failed", 0 }, "macOS runs no tap to receive the trigger")
			helpers.assert_eq(send(world), "complete")
		end)
	end)
end)


helpers.describe("synthetic input batches: a pump that dies between two batches", function()
	helpers.it("opens one tap for many batches", function()
		Batches.run(function(world)
			helpers.assert_eq(world.input.stats().pump_started, false, "the pump must be lazy")
			for _ = 1, 3 do helpers.assert_eq(send(world), "complete", "a healthy pump must deliver") end
			helpers.assert_eq(#world.fixture.taps, 1, "a healthy pump must be reused")
			helpers.assert_eq(world.fixture.taps[1].start_count, 1, "a healthy pump is started once")
			helpers.assert_eq(world.input.stats().pump_started, true, "the running pump must be announced")
			helpers.assert_eq(#world.logged("success"), 1, "one opening is one success line")
			helpers.assert_eq(#world.logged("error"), 0, "a healthy pump reports no error")
			helpers.assert_eq(#world.logged("warn"), 0, "a healthy pump raises no warning")
		end)
	end)

	helpers.it("replaces a tap that no longer proves it runs, whatever hides its state", function()
		local losses = {
			disabled = function(tap) tap.enabled = false end,
			raising = function(tap)
				tap.isEnabled = function(self)
					if self.stop_count > 0 then return false end
					error(CAUSE, 0)
				end
			end,
			ambiguous = function(tap)
				tap.isEnabled = function(self) return self.stop_count == 0 and 1 end
			end,
		}
		for name, lose in pairs(losses) do
			Batches.run(function(world)
				helpers.assert_eq(send(world), "complete", "the first batch must pass")
				lose(world.fixture.taps[1])
				helpers.assert_eq(send(world), "complete", name .. ": the batch after the loss must still pass")
				helpers.assert_eq(#world.fixture.taps, 2, name .. ": the lost tap must be replaced once")
				helpers.assert_eq(world.fixture.taps[1].stop_count, 1, name .. ": the lost tap must be stopped")
				helpers.assert_eq(#world.logged("warn"), 1, name .. ": the replacement must be visible in the log")
			end)
		end
	end)

	helpers.it("treats a tap whose state method vanished as cleanup debt", function()
		Batches.run(function(world)
			helpers.assert_eq(send(world), "complete", "the first batch must pass")
			world.fixture.taps[1].isEnabled = nil
			helpers.assert_eq(send(world), "failed", "an unprovable tap must not carry output")
			helpers.assert_eq(#world.fixture.taps, 1, "no second tap may be opened beside it")
			helpers.assert_eq(#world.logged("warn"), 1, "the loss must be visible in the log")
		end)
	end)

	helpers.it("never opens a second tap while the first one may still run", function()
		for _, case in ipairs(REFUSED_STOPS) do
			Batches.run(function(world)
				helpers.assert_eq(send(world), "complete", "the first batch must pass")
				local tap = world.fixture.taps[1]
				tap.enabled = false
				local native = tap[case.field]
				local first_probe = case.field == "isEnabled"
				tap[case.field] = function(self)
					-- The routine probe finds the pump lost; only its cleanup probe is refused.
					if first_probe then first_probe = false; return native(self) end
					return case.refuse()
				end
				local posted = world.fixture.trigger_posts
				helpers.assert_eq(send(world), "failed", case.name .. ": the batch must fail")
				helpers.assert_eq(world.fixture.trigger_posts, posted, case.name .. ": nothing is sent to a pump that is closing")
				helpers.assert_true(#world.logged("error", case.cause) >= 1, case.name .. " must name its cause")
				helpers.assert_eq(#world.fixture.taps, 1, case.name .. ": no second tap may be opened")
				helpers.assert_eq(world.input.stats().pump_started, false,
					case.name .. ": a tap under cleanup is not a running pump")
				tap[case.field] = native
				tap.enabled = true
				helpers.assert_eq(send(world), "complete", case.name .. ": the proven stop must unblock output")
				helpers.assert_eq(tap.enabled, false, case.name .. ": the old tap must be stopped for good")
				helpers.assert_eq(#world.fixture.taps, 2, case.name .. ": exactly one successor may be opened")
			end)
		end
	end)
end)
