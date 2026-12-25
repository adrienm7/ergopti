--- tests/unit/ai/engine/runtime/serving/test_serversc_inventory_ownership.lua

--- ==============================================================================
--- MODULE: Model Inventory Ownership
--- DESCRIPTION:
--- A source lost at any check publishes nothing, and an operation the inventory
--- cannot prove closed stays pending: it is never replaced by a second one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.inventory_ports_world")

local eq = helpers.assert_eq
local MODELS = { { name = "model" } }

local function case(name, body, change)
	helpers.it(name, function() World.run(body, change) end)
end

--- Runs a whole acquisition as far as its owner lets it go.
local function attempt(world)
	world.inventory.get()
	if not world.deferred[1] then return end
	world.deferred[1]:finish()
	if not world.http[1] then return end
	world.http[1].result = World.answer(MODELS)
	world.http[1]:finish()
end

helpers.describe("model inventory: a lost source", function()
	helpers.it("announces nothing when any single check of it fails", function()
		local checks
		World.run(function(world) attempt(world); checks = world.checks; eq(world.changes, 1) end)
		for at = 1, checks do
			World.run(function(world)
				world.lost_at = at
				attempt(world)
				eq(world.changes, 0, "lost at check " .. at)
				eq(world.inventory.pending(), false, "lost at check " .. at)
			end)
		end
	end)
	case("loses the list with it, whichever check of a read fails", function(world)
		attempt(world)
		local before = world.checks
		eq(world.inventory.peek(), { "model" })
		local reads = world.checks - before
		for at = 1, reads do
			world.lost_at = world.checks + at
			eq(world.inventory.peek(), {}, "lost at check " .. at)
			world.lost_at = nil
			eq(world.inventory.peek(), { "model" }, "the source came back")
		end
	end)
	for name, lose in pairs({
		retention = function(world) world.retained = false end,
		engine = function() package.loaded[World.ENGINE] = {} end,
		capture = function(world) world.engine.capture_runtime_response = function() end end,
		check = function(world) world.engine.runtime_response_current = function() end end,
	}) do
		case("loses the list when its last check loses the " .. name, function(world)
			attempt(world)
			local before = world.checks
			world.inventory.peek()
			local last = world.checks + world.checks - before
			world.on_check = function(count) if count == last then lose(world) end end
			eq(world.inventory.peek(), {})
		end)
	end
	case("leaves the request to the next read when lost before it", function(world)
		world.lost_at = 2
		eq(world.inventory.get(), {})
		eq(#world.deferred, 0)
		world.inventory.get()
		eq(#world.deferred, 1)
	end)
	case("asks again for a fresh source after a failed one", function(world)
		world.inventory.get()
		world.deferred[1]:finish()
		world.http[1]:finish()
		world.inventory.get()
		eq(#world.deferred, 1)
		world.expired = 1
		world.inventory.get()
		eq(#world.deferred, 2)
	end)
	case("authorizes its request neither after a refused cancel nor after its end", function(world)
		world.inventory.get()
		world.deferred[1]:finish()
		local request = world.http[1]
		local authorized = request.call.options.authorized
		request.result = World.answer(MODELS)
		request:finish()
		local checks = world.checks
		eq(authorized(), false)
		world.inventory.refresh()
		world.deferred[2]:finish()
		world.http[2].on_cancel = function() return false end
		checks = world.checks
		world.inventory.cancel()
		eq(world.http[2].call.options.authorized(), false)
		eq(authorized(), false)
		eq(world.checks, checks, "a revoked request asks the engine nothing")
	end)
end)

helpers.describe("model inventory: an owner replaced under it", function()
	local losses = {
		{ "is no longer retained", function(world) world.retained = false end },
		{ "answers only truthy", function(world) world.source_answer = "yes" end, asked = true },
		{ "raises", function(world) world.on_check = function() error("fixture source") end end, asked = true },
		{ "has another engine", function() package.loaded[World.ENGINE] = {} end },
		{ "has another capture", function(world) world.engine.capture_runtime_response = function() end end },
		{ "has another check", function(world) world.engine.runtime_response_current = function() return true end end },
	}
	local transports = {
		{ "has another HTTP client", function() package.loaded[World.HTTP] = {} end },
		{ "has another request function", function(world) world.client.get_owned = function() end end },
		{ "has another timer owner", function() package.loaded[World.DEFERRED] = {} end },
		{ "has another timer function", function(world) world.deadline.start = function() end end },
		{ "has another clock", function(world) world.monotonic.now_ms = function() return 1 end end },
	}
	for _, loss in ipairs(losses) do
		case("starts nothing when it " .. loss[1], function(world)
			loss[2](world)
			eq(world.inventory.get(), {})
			eq(#world.deferred, 0)
			eq(world.inventory.pending(), false)
			eq(world.checks, loss.asked and 1 or 0, "the engine is asked only about its own source")
		end)
		transports[#transports + 1] = loss
	end
	for _, loss in ipairs(transports) do
		case("asks no server when, before the timer fires, it " .. loss[1], function(world)
			world.inventory.get()
			loss[2](world)
			world.deferred[1]:finish()
			eq(#world.http, 0)
			eq(world.changes, 0)
			eq(world.inventory.pending(), false)
		end)
		case("drops the answer when, before it comes, it " .. loss[1], function(world)
			world.inventory.get()
			world.deferred[1]:finish()
			loss[2](world)
			eq(world.http[1].call.options.authorized(), false)
			world.http[1].result = World.answer(MODELS)
			world.http[1]:finish()
			eq(world.changes, 0)
			eq(world.logged("info", "Fetched"), 0)
			eq(world.inventory.pending(), false)
		end)
	end
end)

helpers.describe("model inventory: a source it cannot use", function()
	case("asks nothing when the capture raises", function(world)
		world.on_capture = function() error("fixture capture") end
		local asked
		world.on_check = function() asked = world.asked end
		world.source_answer = false
		eq(world.inventory.get(), {})
		eq(asked, { origin = World.ORIGIN }, "no receipt is made up")
		eq(#world.deferred, 0)
	end)
	case("asks nothing when the clock raises", function(world)
		world.clock = function() error("fixture clock") end
		eq(world.inventory.get(), {})
		eq(#world.deferred, 0)
		eq(world.inventory.pending(), false)
	end)
	case("asks nothing of an origin without an endpoint", function(world)
		world.inventory.get()
		world.deferred[1]:finish()
		eq(#world.http, 0)
		eq(world.inventory.pending(), false)
	end, function(world) world.context.origin = "not an origin" end)
end)

helpers.describe("model inventory: cancellation", function()
	case("has nothing to cancel when idle", function(world)
		eq(world.inventory.cancel(), true)
		world.inventory.get()
		world.acquire(MODELS)
		eq(world.inventory.cancel(), true)
		eq(world.inventory.peek(), {}, "the list goes with the owner's publication")
	end)
	case("cancels the timer, then the request", function(world)
		world.inventory.get()
		eq(world.inventory.cancel(), true)
		eq(world.deferred[1].cancels, 1)
		eq(world.inventory.pending(), false)
		world.inventory.refresh()
		world.deferred[2]:finish()
		eq(world.inventory.cancel(), true)
		eq(world.http[1].cancels, 1)
		eq(world.changes, 0)
	end)
	case("ends a cold read made during one", function(world)
		world.on_check = function() world.on_check = nil; world.inventory.cancel() end
		eq(world.inventory.get(), {})
		eq(#world.deferred, 0)
	end)
	case("does not acknowledge an operation that ended while refusing", function(world)
		world.inventory.get()
		world.deferred[1].on_cancel = function(op) op:close(); return false end
		eq(world.inventory.cancel(), false)
		eq(world.inventory.pending(), false)
	end)
	case("cancels the reads made during one", function(world)
		world.inventory.get()
		world.acquire(MODELS)
		world.on_check = function() world.on_check = nil; world.inventory.cancel() end
		eq(world.inventory.peek(), {})
	end)
	for name, on_cancel in pairs({
		refused = function() return false end, unclear = function(op) op.closed = true; return "yes" end,
		["accepted without closing"] = function() return true end, raising = function() error("fixture cancel") end,
	}) do
		for _, kind in ipairs({ "deferred", "http" }) do
			case("keeps a " .. kind .. " whose cancel was " .. name, function(world)
				world.inventory.get()
				if kind == "http" then world.deferred[1]:finish() end
				local op = world[kind][1]
				op.on_cancel = on_cancel
				eq(world.inventory.cancel(), false)
				eq(world.inventory.pending(), true)
				world.inventory.refresh()
				eq(#world.deferred, 1, "no second one beside it")
				op.on_cancel = nil
				op:close()
				eq(world.inventory.pending(), false)
				eq(#world.http, kind == "http" and 1 or 0)
				eq(world.changes, 0)
			end)
		end
	end
end)

helpers.describe("model inventory: an operation it cannot own", function()
	local function without(field, value)
		return function(op) op[field] = value; return op end
	end
	local malformed = {
		["that raised after firing"] = function(op) op.fire(); error("fixture start") end, ["not a table"] = function() return "operation" end,
		["without a cancel"] = without("cancel"), ["without a settled check"] = without("is_settled"),
		["without a settlement"] = without("on_settled"), ["without a started flag"] = without("started"),
	}
	local function kept(kind, name, alter)
		case("keeps the debt of a " .. kind .. " " .. name, function(world)
			world["alter_" .. kind] = alter
			world.inventory.get()
			if kind == "http" then world.deferred[1]:finish() end
			eq(#world.http, kind == "http" and 1 or 0)
			local asked, op = #world.http, world[kind][1]
			op.result = World.answer(MODELS)
			op:finish()
			eq(#world.http, asked, "its callback leads nowhere")
			eq(world.inventory.pending(), true)
			eq(world.inventory.cancel(), false)
			world.inventory.refresh()
			eq(#world.deferred, 1)
			eq(world.changes, 0)
		end)
	end
	for name, alter in pairs(malformed) do
		kept("deferred", name, alter)
		kept("http", name, alter)
	end
	kept("http", "without a result", without("settled_result"))
	-- The operation is altered by its own settled check, which answers true.
	for _, field in ipairs({ "cancel", "is_settled", "on_settled", "settled_result" }) do
		kept("http", "that replaces its " .. field .. " when asked", function(op)
			op.is_settled = function(self)
				self[field] = function() return true end
				return true
			end
			return op
		end)
	end

	for _, kind in ipairs({ "deferred", "http" }) do
		for name, alter in pairs({
			["that did not start"] = without("started", false),
			["that refuses its settlement"] = without("on_settled", function() return false end),
			["whose settlement is unclear"] = without("on_settled", function() return "yes" end),
			["whose settlement raises"] = without("on_settled", function() error("fixture settlement") end),
		}) do
			case("cancels a " .. kind .. " " .. name, function(world)
				world["alter_" .. kind] = alter
				world.inventory.get()
				if kind == "http" then world.deferred[1]:finish() end
				eq(world[kind][1].cancels, 1)
				eq(world.inventory.pending(), false)
				eq(world.changes, 0)
			end)
		end
		for _, field in ipairs({ "cancel", "is_settled", "on_settled", "settled_result" }) do
			if kind == "http" or field ~= "settled_result" then
				case("trusts no " .. kind .. " whose " .. field .. " was replaced", function(world)
					world.inventory.get()
					if kind == "http" then world.deferred[1]:finish() end
					local op = world[kind][1]
					op[field] = function() return true end
					op.result = World.answer(MODELS)
					local asked = op.asked
					op:finish()
					eq(op.asked, asked, "it is not asked whether it ended")
					eq(world.changes, 0)
					eq(#world.http, kind == "http" and 1 or 0)
					eq(world.inventory.pending(), true)
				end)
			end
		end
	end
end)
