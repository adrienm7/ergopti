--- tests/unit/ai/engine/local_servers/test_inventory_proof_mutation.lua

--- ==============================================================================
--- MODULE: Model Inventory Proofs And Faults
--- DESCRIPTION:
--- Nothing follows an operation that cannot be proven closed, nothing raised or
--- unreadable is trusted, and a settled request is left alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.inventory_ports_world")
local Steps = require("tests.support.ai.local_owner_steps")

local eq = helpers.assert_eq
local MODELS = { { name = "model" } }

local function case(name, body, change)
	helpers.it(name, function() World.run(body, change) end)
end

--- Brings a request to the point where only its own end is missing.
local function answered(world)
	world.inventory.get()
	world.deferred[1]:finish()
	world.http[1].result = World.answer(MODELS)
	return world.http[1]
end





-- =====================================
-- =====================================
-- ======= 1/ Physical proofs ==========
-- =====================================
-- =====================================

--- Lets the case stop proving the settlement from a chosen read on.
local function vetoable(world)
	world.asks = 0
	local function alter(op)
		function op.is_settled(self)
			if self.watched and self.closed then
				world.asks = world.asks + 1
				if world.veto and world.asks >= world.veto then return false end
			end
			return self.closed
		end
		return op
	end
	world.alter_deferred, world.alter_http = alter, alter
end

--- Ends a request an installation waits for, refusing every proof from `veto` on.
local function end_followed(world, veto)
	vetoable(world)
	local request = answered(world)
	world.inventory.refresh_after_mutation()
	world.deferred[1].watched, request.watched, world.veto = true, true, veto
	request:finish()
end

helpers.describe("model inventory: an unproven end", function()
	helpers.it("is never followed, from whichever proof it is refused", function()
		local total
		World.run(function(world)
			end_followed(world)
			total = world.asks
			eq(#world.deferred, 2)
		end)
		helpers.assert_true(total > 0)
		for veto = 1, total do
			World.run(function(world)
				end_followed(world, veto)
				eq(#world.deferred, 1, "refused proof " .. veto)
				eq(world.changes, 0, "refused proof " .. veto)
			end)
		end
	end)

	case("still dispatches a timer that closed before it fired", function(world)
		world.inventory.get()
		world.deferred[1]:close()
		world.deferred[1].fire()
		eq(#world.http, 1)
	end)

	for _, kind in ipairs({ "deferred", "http" }) do
		case("owns nothing a raising " .. kind .. " constructor threw", function(world)
			world["alter_" .. kind] = function(op) error(op) end
			world.inventory.get()
			if kind == "http" then world.deferred[1]:finish() end
			world[kind][1].result = World.answer(MODELS)
			world[kind][1]:finish()
			eq(world.inventory.pending(), true)
			eq(world.inventory.cancel(), false)
			eq(world.changes, 0)
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 2/ Settled requests =========
-- =====================================
-- =====================================

helpers.describe("model inventory: a settled request", function()
	case("is cancelled once when the list is cancelled as it is logged", function(world)
		local request = answered(world)
		world.on_log = function()
			world.on_log = nil
			world.inventory.refresh_after_mutation()
			world.inventory.cancel()
		end
		request:finish()
		eq(request.cancels, 1)
		eq(#world.deferred, 1)
		eq(world.inventory.pending(), false)
	end)

	case("leaves the request started in its place pending", function(world)
		local request = answered(world)
		world.on_log = function()
			world.on_log = nil
			world.inventory.cancel()
			world.inventory.refresh()
		end
		request:finish()
		eq(world.inventory.pending(), true)
		world.acquire({ { name = "next" } })
		eq(world.inventory.peek(), { "next" })
	end)

	helpers.it("never has its dropped answer read", function()
		local reads = 0
		World.run(function(world)
			local request = answered(world)
			world.inventory.refresh_after_mutation()
			request:finish()
			eq(reads, 0)
		end, function(world)
			world.alter_http = function(op)
				function op.settled_result(self) reads = reads + 1; return self.result end
				return op
			end
		end)
	end)

	helpers.it("lets go of the installation it followed", function()
		local weak = setmetatable({}, { __mode = "v" })
		World.run(function(world)
			local request = answered(world)
			world.inventory.refresh_after_mutation()
			weak[1] = world.latest
			world.latest = nil
			request:finish()
			world.acquire(MODELS)
			Steps.collect()
			eq(weak[1], nil)
			helpers.assert_type(request.listeners[1], "function")
		end, function(world)
			local capture = world.engine.capture_runtime_response
			local function recording()
				local receipt = capture()
				world.latest = receipt
				return receipt
			end
			world.engine.capture_runtime_response, world.context.capture = recording, recording
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Reports ==================
-- =====================================
-- =====================================

--- Ends a request whose body the decoder fails to read the second time.
local function second_read(world, value)
	local Json = require("core.text.engine.json")
	local decode, reads = Json.decode_lossless, 0
	local request = answered(world)
	Json.decode_lossless = function(...)
		reads = reads + 1
		if reads == 2 then return value end
		return decode(...)
	end
	local ok, failure = pcall(request.finish, request)
	Json.decode_lossless = decode
	if not ok then error(failure, 0) end
end

helpers.describe("model inventory: what it reports", function()
	for label, value in pairs({ nothing = false, ["a table without models"] = {} }) do
		case("calls the list unavailable when its decoder returns " .. label, function(world)
			second_read(world, value or nil)
			local _, known = world.inventory.peek_status()
			eq(known, false)
			eq(world.logged("warn", "Ollama model inventory is unavailable."), 1)
			eq(world.inventory.pending(), false)
		end)
	end

	case("reports no error for a notification that went through", function(world)
		answered(world):finish()
		eq(world.changes, 1)
		eq(world.logged("error", "notification"), 0)
	end)

	helpers.it("logs under its own module name", function()
		local tags = {}
		World.run(function(world)
			answered(world):finish()
			eq(tags, { "ai.engine.local_servers.model_inventory" })
		end, function(world)
			world.log = setmetatable({}, { __index = function()
				return function(tag) tags[#tags + 1] = tag end
			end })
		end)
	end)
end)
