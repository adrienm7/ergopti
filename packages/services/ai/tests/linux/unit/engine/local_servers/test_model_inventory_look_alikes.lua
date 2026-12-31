--- tests/unit/ai/engine/local_servers/test_model_inventory_look_alikes.lua

--- ==============================================================================
--- MODULE: Model Inventory Withdrawn Sources
--- DESCRIPTION:
--- A source lost before the request sends nothing, a refused cancellation is let
--- go once the request ended, and an unrecognizable operation keeps its place.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.inventory_ports_world")

local eq = helpers.assert_eq

local function case(name, body, change)
	helpers.it(name, function() World.run(body, change) end)
end

helpers.describe("model inventory: a withdrawn source", function()
	case("retires the timer at once when the source is lost as it starts", function(world)
		world.alter_deferred = function(op)
			world.source_answer = false
			return op
		end
		world.inventory.get()
		eq(world.deferred[1].cancels, 1)
		eq(world.inventory.pending(), false, "no expired timer is waited for")
	end)

	case("sends no request when the source is lost between the two checks before it", function(world)
		local closed_at
		world.alter_deferred = function(op)
			function op.is_settled(self)
				if self.closed and not closed_at then closed_at = world.checks end
				return self.closed
			end
			return op
		end
		world.on_check = function(number)
			if closed_at and number == closed_at + 2 then world.source_answer = false end
		end
		world.inventory.get()
		world.deferred[1]:finish()
		eq(world.source_answer, false, "the source was lost")
		eq(#world.http, 0)
		eq(world.inventory.pending(), false)
	end)

	case("follows no installation for a request whose own source has expired", function(world)
		world.inventory.get()
		world.deferred[1]:finish()
		world.http[1].result = World.answer({ { name = "model" } })
		world.inventory.refresh_after_mutation()
		-- The first receipt expires; those read since then stay current.
		world.on_capture = function() world.expired = 1 end
		world.http[1]:finish()
		eq(#world.deferred, 1)
		eq(world.inventory.pending(), false)
	end)

	helpers.it("lets a refused cancellation go at the late answer, and reads the list again", function()
		World.run(function(world)
			world.inventory.get()
			world.deferred[1]:finish()
			local request = world.http[1]
			request.result = World.answer({ { name = "model" } })
			world.inventory.refresh_after_mutation()
			-- The source is lost as the installation is followed, and the ended
			-- transport refuses to be canceled.
			world.on_capture = function() world.source_answer = false end
			request.on_cancel = function() return false end
			request:finish()
			eq(world.inventory.pending(), true, "the refused cancellation is retained")
			request.fire()
			eq(world.inventory.pending(), false)
			world.on_capture, world.source_answer = nil, true
			world.inventory.refresh()
			eq(#world.deferred, 2)
			world.acquire({ { name = "next" } })
			eq(world.inventory.peek(), { "next" })
		end)
	end)
end)

helpers.describe("model inventory: an operation it cannot recognize", function()
	for _, kind in ipairs({ "deferred", "http" }) do
		case("keeps the place of a malformed " .. kind .. " that may still run", function(world)
			world["alter_" .. kind] = function(op)
				op.on_settled = nil
				return op
			end
			world.inventory.get()
			if kind == "http" then world.deferred[1]:finish() end
			eq(world.inventory.pending(), true)
			eq(world.inventory.cancel(), false)
			world.inventory.refresh()
			eq(#world[kind], 1, "nothing starts beside it")
		end)
	end
end)
