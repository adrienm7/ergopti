--- tests/unit/ai/engine/runtime/test_runtime_repair_retired_mutation.lua

--- ==============================================================================
--- MODULE: Runtime Repair Retired Applications
--- DESCRIPTION:
--- What is still asked, and still authorized, once an application or a writer
--- candidate has been given up.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.support.ai.engine.runtime.repair_world")

local world = World.world

--- @param hold boolean Whether the service stays open when canceled.
--- @return number asked Runtime and service checks made after a settlement listener stopped the app.
--- @return table w
local function stopped_at_settlement(hold)
	local w = world()
	w.hold.service = hold
	local asked, counting = 0, false
	w.runtime.current = function()
		if counting then asked = asked + 1 end
		return true
	end
	w.on_is_running = function()
		if counting then asked = asked + 1 end
	end
	w:start()
	w.request:on_settled(function()
		w.controller:stop_app()
		counting = true
	end)
	w:ready()
	return asked, w
end

helpers.describe("runtime repair retired applications", function()
	for label, hold in pairs({ gone = false, stopping = true }) do
		helpers.it("asks nothing of an application " .. label .. " before its completion is told", function()
			local asked, w = stopped_at_settlement(hold)
			helpers.assert_eq(asked, 0)
			helpers.assert_eq(w.completed, 0)
		end)
	end

	helpers.it("no longer authorizes the service of a refused writer", function()
		local w = world()
		w.hold.service = true
		w.restored = true
		w.publish = function(accept) accept(w.proof) return false end
		w:start()
		w:ready()
		helpers.assert_eq(w.request.result.ok, false)
		helpers.assert_eq(w.seen.service[3].authorized(), false)
	end)

	helpers.it("asks no application proof for a candidate whose service had exited", function()
		local w = world()
		w.restored = true
		local asked
		w.publish = function(accept)
			w.on_capture = function() w:last("service").exited = true end
			helpers.assert_eq(accept(w.proof), false)
			local before = 0
			w.on_app_current = function() before = before + 1 end
			w.seen.service[3].authorized()
			asked = before
			return true
		end
		w:start()
		w:ready()
		helpers.assert_eq(asked, 0)
	end)
end)

helpers.describe("runtime repair applications stopped by their own identity check", function()
	helpers.it("no longer asks whether the service runs once that check stopped the application", function()
		local w = world()
		w.hold.service = true
		w:running()
		local receipt = w.controller:capture_response()
		local asked = 0
		w.on_is_current = function() w.controller:stop_app() end
		w.on_is_running = function() asked = asked + 1 end
		helpers.assert_eq(w.controller:response_current(receipt, World.ORIGIN), false)
		helpers.assert_eq(asked, 0)
	end)
end)

helpers.describe("runtime repair verdict told during a cancellation", function()
	-- The observer hears the verdict before the budget is revoked
	helpers.it("asks no source for a repair whose cancellation is being told", function()
		local w = world()
		w.hold.probe = true
		w:start()
		local current = w.seen.probe[3]
		local answer, asked = nil, 0
		w.request:on_result(function()
			w.on_current = function() asked = asked + 1 end
			answer = current()
			w.on_current = nil
		end)
		w.request:cancel()
		helpers.assert_eq(answer, false)
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("captures no proof for a writer whose repair is being canceled", function()
		local w = world()
		w.restored = true
		local answer, captures = nil, 0
		w.on_capture = function() captures = captures + 1 end
		w.publish = function(accept)
			w.request:on_result(function() answer = accept(w.proof) end)
			w.request:cancel()
			return true
		end
		w:start()
		w:ready()
		helpers.assert_eq(answer, false)
		helpers.assert_eq(captures, 0)
	end)
end)
