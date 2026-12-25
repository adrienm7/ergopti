--- tests/unit/ai/engine/warmup/test_controller_ownership.lua

--- ==============================================================================
--- MODULE: Warmup Controller Timer Ownership
--- DESCRIPTION:
--- One native timer at a time. A timer that did not start is rolled back, one that
--- refuses to stop blocks its successor, and a fired timer whose native stop is
--- late continues its chain exactly once, when that stop is proven.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.warmup_world_fixture")

--- Fires the first timer while the native stop refuses.
local function fired(callback, observe_answer)
	World.run(function(controller, world)
		controller.schedule_warmup_with_retry("test")
		world.cancel_answer = function() return false end
		world.observe_answer = observe_answer
		world.fire(1)
		helpers.assert_eq(world.warmed, {})
		helpers.assert_eq(#world.delays, 1)
		callback(controller, world)
	end)
end

helpers.describe("warmup timer acquisition", function()
	helpers.it("refuses a timer that did not commit and rolls its handle back", function()
		for label, script in pairs({
			["uncommitted"] = function(handle) return handle, false end,
			["truthy commit"] = function(handle) return handle, 1 end,
			["delivered while starting"] = function(handle) handle.callback(); return handle, true end,
		}) do
			World.run(function(controller, world)
				world.after = script
				helpers.assert_eq(controller.schedule_warmup_with_retry("test"), false, label)
				helpers.assert_eq(world.cancels, { world.handles[1] }, label)
				helpers.assert_eq(World.errors(world), 1, label)
				world.fire(1)
				helpers.assert_eq(world.warmed, {}, label)
				helpers.assert_eq(controller.schedule_warmup_with_retry("again"), true, label)
			end)
		end
	end)

	helpers.it("refuses an acquisition that returned no handle", function()
		for label, script in pairs({
			["throw"] = function() error("no timer") end,
			["thrown handle"] = function(handle) error(handle, 0) end,
			["nil"] = function() return nil, true end,
			["a number"] = function() return 7, true end,
		}) do
			World.run(function(controller, world)
				world.after = script
				helpers.assert_eq(controller.schedule_warmup_with_retry("test"), false, label)
				helpers.assert_eq(World.errors(world), 1, label)
				helpers.assert_eq(controller.stop(), true, label)
				helpers.assert_eq(controller.schedule_warmup_with_retry("again"), true, label)
			end)
		end
	end)

	helpers.it("keeps an uncommitted timer whose rollback is refused as the only debt", function()
		World.run(function(controller, world)
			world.after = function(handle) return handle, false end
			world.cancel_answer = function() return false end
			helpers.assert_eq(controller.schedule_warmup_with_retry("test"), false)
			helpers.assert_eq(controller.schedule_warmup_with_retry("again"), false)
			helpers.assert_eq(#world.delays, 1, "no sibling over an unsettled timer")
			world.cancel_answer = nil
			helpers.assert_eq(controller.schedule_warmup_with_retry("again"), true)
			helpers.assert_eq(#world.delays, 2)
		end)
	end)

	helpers.it("refuses a second chain asked for while the first acquires its timer", function()
		World.run(function(controller, world)
			-- An earlier acquisition must not wear the in-flight fence out.
			controller.schedule_warmup_with_retry("earlier")
			controller.stop()
			local nested
			world.after = function(handle)
				nested = controller.schedule_warmup_with_retry("nested")
				return handle, true
			end
			helpers.assert_eq(controller.schedule_warmup_with_retry("outer"), false)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#world.delays, 2)
			helpers.assert_eq(world.handles[2].timer, nil)
			-- The refused nested call and the superseded acquisition.
			helpers.assert_eq(World.errors(world), 2)
			helpers.assert_eq(controller.stop(), true, "a finished acquisition must not stay in flight")
		end)
	end)
end)

helpers.describe("warmup timer cancellation", function()
	helpers.it("reads only the literal true as a stopped timer", function()
		for label, answer in pairs({
			["false"] = function() return false end, ["nil"] = function() end, ["truthy"] = function() return 1 end,
			["throw"] = function() error("busy") end, ["thrown true"] = function() error(true, 0) end,
		}) do
			World.run(function(controller, world)
				controller.schedule_warmup_with_retry("test")
				world.cancel_answer = answer
				helpers.assert_eq(controller.stop(), false, label)
				helpers.assert_eq(World.errors(world), 1, label)
				helpers.assert_eq(controller.schedule_warmup_with_retry("again"), false, label)
				helpers.assert_eq(#world.delays, 1, label)
				world.cancel_answer = nil
				helpers.assert_eq(controller.stop(), true, label)
				helpers.assert_eq(controller.stop(), true, label)
				helpers.assert_eq(#world.cancels, 3, "a stopped timer is not cancelled again")
			end)
		end
	end)

	helpers.it("does not call the old chain settled when a new one started meanwhile", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("first")
			world.on_cancel = function()
				helpers.assert_eq(controller.schedule_warmup_with_retry("nested"), true)
			end
			helpers.assert_eq(controller.stop(), false)
			helpers.assert_eq(#world.delays, 2)
			world.fire(2)
			helpers.assert_eq(#world.warmed, 1, "the new chain must stay armed")
		end)
	end)

	helpers.it("arms nothing when the stop of the old timer ended the new request", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("first")
			world.on_cancel = function() controller.stop() end
			helpers.assert_eq(controller.schedule_warmup_with_retry("second"), false)
			helpers.assert_eq(#world.delays, 1)
			helpers.assert_eq(World.errors(world), 0, "a superseded request is no failure")
		end)
	end)

	helpers.it("ignores a delivery of a timer it no longer owns", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("test")
			world.fire(1)
			helpers.assert_eq(#world.warmed, 1)
			world.fire(1)
			helpers.assert_eq(#world.warmed, 1, "a one-shot delivers one attempt")
			helpers.assert_eq(#world.delays, 2)
		end)
	end)
end)

helpers.describe("warmup timer that fires before its stop is proven", function()
	helpers.it("continues the chain once, when the stop is proven", function()
		fired(function(_, world)
			world.fire(1)
			helpers.assert_eq(world.observed, 1, "a second delivery must not add a continuation")
			world.cancel_answer = nil
			world.settle(world.handles[1])
			helpers.assert_eq(#world.warmed, 1)
			helpers.assert_eq(world.delays, { 0.5, 4 })
			world.fire(2)
			helpers.assert_eq(#world.warmed, 2, "the continued chain must own its next timer")
		end)
	end)

	helpers.it("frees the timer but does not continue a stopped chain", function()
		fired(function(controller, world)
			helpers.assert_eq(controller.stop(), false)
			world.settle(world.handles[1])
			helpers.assert_eq(world.warmed, {})
			local asked = #world.cancels
			helpers.assert_eq(controller.stop(), true)
			helpers.assert_eq(#world.cancels, asked, "a settled timer is no longer owned")
		end)
	end)

	helpers.it("keeps the continuation visible to a pause until it returns", function()
		fired(function(controller, world)
			world.cancel_answer = nil
			world.core.is_backend_ready = function()
				world.paused = controller.pause_warmup()
				return false
			end
			world.settle(world.handles[1])
			helpers.assert_eq(world.paused, false)
			helpers.assert_eq(controller.stop(), true)
		end)
	end)

	helpers.it("reports a refused observer and lets a later delivery register again", function()
		for label, answer in pairs({
			["false"] = function() return false end, ["truthy"] = function() return 1 end,
			["throw"] = function() error("no observer") end, ["thrown true"] = function() error(true, 0) end,
		}) do
			fired(function(_, world)
				-- One line for the refused stop and one for the refused observer.
				helpers.assert_eq(World.errors(world), 2, label)
				world.observe_answer = nil
				world.fire(1)
				helpers.assert_eq(world.observed, 2, label)
				world.cancel_answer = nil
				world.settle(world.handles[1])
				helpers.assert_eq(#world.warmed, 1, label)
			end, answer)
		end
	end)
end)

helpers.describe("warmup timer whose stop is proven too late", function()
	helpers.it("leaves a successor's timer owned when an older one settles late", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("first")
			local late
			world.cancel_answer = function() return false end
			world.observe_answer = function(_, observer) late = observer; return true end
			world.fire(1)
			world.cancel_answer = nil
			helpers.assert_eq(controller.schedule_warmup_with_retry("second"), true)
			late()
			helpers.assert_eq(world.warmed, {}, "the replaced chain must not continue")
			world.fire(2)
			helpers.assert_eq(#world.warmed, 1)
		end)
	end)

	helpers.it("never revives a chain that was ended before its late stop", function()
		for _, ending in ipairs({ "stop", "disable" }) do
			World.run(function(controller, world)
				controller.schedule_warmup_with_retry("first")
				local late
				world.cancel_answer = function() return false end
				world.observe_answer = function(_, observer) late = observer; return true end
				world.fire(1)
				if ending == "stop" then controller.stop() else
					world.enabled = false
					controller.schedule_warmup_with_retry("disabled")
					world.enabled = true
				end
				world.fire(1)
				helpers.assert_eq(world.observed, 1, ending .. " must fence the old delivery")
				world.cancel_answer = nil
				helpers.assert_eq(controller.schedule_warmup_with_retry("second"), true)
				late()
				helpers.assert_eq(world.warmed, {}, ending)
			end)
		end
	end)

	helpers.it("does not continue a chain that was disabled while its stop was pending", function()
		fired(function(controller, world)
			world.enabled = false
			helpers.assert_eq(controller.schedule_warmup_with_retry("disabled"), false)
			-- Enabled again before the stop is proven: only a new request may warm up.
			world.enabled = true
			world.settle(world.handles[1])
			helpers.assert_eq(world.warmed, {})
			helpers.assert_eq(#world.delays, 1)
		end)
	end)

	helpers.it("does not keep a settled timer in memory", function()
		for _, refused in ipairs({ false, true }) do
			World.run(function(controller, world)
				controller.schedule_warmup_with_retry("test")
				world.cancel_answer = function() return false end
				if refused then world.observe_answer = function() return false end end
				world.fire(1)
				world.cancel_answer = nil
				controller.stop()
				local dropped = setmetatable({ world.handles[1] }, { __mode = "v" })
				world.handles, world.cancels = {}, {}
				collectgarbage()
				collectgarbage()
				helpers.assert_nil(dropped[1])
			end)
		end
	end)
end)
