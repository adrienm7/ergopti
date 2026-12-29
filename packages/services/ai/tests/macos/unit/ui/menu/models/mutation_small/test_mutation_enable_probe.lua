--- tests/unit/ai/ui/menu/models/mutation_small/test_mutation_enable_probe.lua

--- ==============================================================================
--- MODULE: Ollama Enable Probe Exact Ownership
--- DESCRIPTION:
--- The probe owner over a scripted HTTP client, so admission, settlement order
--- and stale or reentrant native callbacks can be driven one step at a time.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "core.network.adapters.http_client", "ai.ui.menu.models.ollama_enable_probe" }
local ORIGIN = "http://127.0.0.1:11434"

--- Runs one case over a journaled HTTP client.
local function with_probe(body)
	helpers.with_fresh_modules(OWNED, function()
		local world = { gets = {}, cancels = 0, observers = {}, cancel_result = true, get_result = true,
			delivered = {} }
		local client = {
			get = function(url, headers, done)
				world.gets[#world.gets + 1] = { url = url, headers = headers, done = done }
				if world.on_get then world.on_get(done) end
				return world.get_result
			end,
			cancel = function()
				world.cancels = world.cancels + 1
				if world.cancel_throws then error("native refusal") end
				return world.cancel_result
			end,
			onSettled = function(observer)
				if world.settled then return observer() end
				world.observers[#world.observers + 1] = observer
			end,
		}
		package.loaded["core.network.adapters.http_client"] = { new = function(options)
			world.options = options
			return client
		end }
		world.observe = function(receipt) world.delivered[#world.delivered + 1] = receipt end
		body(require("ai.ui.menu.models.ollama_enable_probe").new(), world)
	end)
end

--- Fires every registered settlement observer once.
local function settle(world)
	local observers = world.observers
	world.observers = {}
	for _, observer in ipairs(observers) do observer() end
end

local function state(owner) return { owner.scope_idle(), owner.is_pending() } end





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("Ollama probe owner admission", function()
	helpers.it("owns a client that neither redirects nor reads the cache", function()
		with_probe(function(owner, world)
			helpers.assert_eq(world.options, { follow_redirects = false, cache_policy = "ignoreLocalCache" })
			helpers.assert_eq(state(owner), { true, false })
			helpers.assert_eq(#world.gets, 0)
		end)
	end)

	helpers.it("requests the version of the origin and owns it", function()
		with_probe(function(owner, world)
			helpers.assert_eq(owner.request(ORIGIN, world.observe), true)
			helpers.assert_eq(world.gets[1].url, ORIGIN .. "/api/version")
			helpers.assert_eq(world.gets[1].headers, {})
			helpers.assert_eq(state(owner), { false, true })
			helpers.assert_eq(owner.request(ORIGIN, world.observe), false)
			helpers.assert_eq(#world.gets, 1)
		end)
	end)

	for name, case in pairs({
		["a missing origin"] = { nil, function() end },
		["a non-string origin"] = { 4, function() end },
		["an empty origin"] = { "", function() end },
		["a missing callback"] = { ORIGIN, nil },
	}) do
		helpers.it("refuses " .. name .. " without touching the client", function()
			with_probe(function(owner, world)
				helpers.assert_eq(owner.request(case[1], case[2]), false)
				helpers.assert_eq(#world.gets, 0)
				helpers.assert_eq(state(owner), { true, false })
			end)
		end)
	end

	for name, setup in pairs({
		["a refused get"] = function(world) world.get_result = false end,
		["a truthy get"] = function(world) world.get_result = "yes" end,
		["a raising get"] = function(world) world.on_get = function() error("native") end end,
	}) do
		helpers.it("cancels and reports " .. name, function()
			with_probe(function(owner, world)
				setup(world)
				world.settled = true
				helpers.assert_eq(owner.request(ORIGIN, world.observe), false)
				helpers.assert_eq(world.cancels, 1)
				helpers.assert_eq(state(owner), { true, false })
				world.gets[1].done("late")
				helpers.assert_eq(world.delivered, {})
			end)
		end)
	end
end)





-- ===========================
-- ===========================
-- ======= 2/ Delivery =======
-- ===========================
-- ===========================

helpers.describe("Ollama probe owner delivery", function()
	helpers.it("delivers after the client settles, already idle for the receiver", function()
		with_probe(function(owner, world)
			local seen
			owner.request(ORIGIN, function(receipt) seen = { receipt, owner.scope_idle() } end)
			world.gets[1].done("receipt")
			helpers.assert_eq(state(owner), { false, false })
			helpers.assert_nil(seen)
			settle(world)
			helpers.assert_eq(seen, { "receipt", true })
		end)
	end)

	helpers.it("delivers a receipt answered during acquisition once", function()
		with_probe(function(owner, world)
			world.settled = true
			world.on_get = function(done)
				done("first")
				done("second")
				helpers.assert_eq(world.delivered, {}, "nothing is delivered before acceptance")
			end
			helpers.assert_eq(owner.request(ORIGIN, world.observe), true)
			helpers.assert_eq(world.delivered, { "first" })
		end)
	end)

	helpers.it("keeps the first terminal receipt", function()
		with_probe(function(owner, world)
			owner.request(ORIGIN, world.observe)
			world.gets[1].done("first")
			world.gets[1].done("second")
			settle(world)
			helpers.assert_eq(world.delivered, { "first" })
		end)
	end)

	helpers.it("drops a settlement revoked by cancel and protects the next request", function()
		with_probe(function(owner, world)
			owner.request(ORIGIN, world.observe)
			world.gets[1].done("old")
			helpers.assert_eq(owner.cancel(), true)
			helpers.assert_eq(state(owner), { true, false })
			helpers.assert_eq(owner.request(ORIGIN, world.observe), true)
			settle(world)
			helpers.assert_eq(world.delivered, {})
			helpers.assert_eq(state(owner), { false, true })
		end)
	end)

	helpers.it("delivers nothing to a receiver that canceled before settlement", function()
		with_probe(function(owner, world)
			owner.request(ORIGIN, world.observe)
			world.gets[1].done("revoked")
			owner.cancel()
			settle(world)
			helpers.assert_eq(world.delivered, {})
		end)
	end)

	helpers.it("ignores a revoked native answer", function()
		with_probe(function(owner, world)
			owner.request(ORIGIN, world.observe)
			owner.cancel()
			world.gets[1].done("old")
			settle(world)
			helpers.assert_eq(world.delivered, {})
		end)
	end)
end)

helpers.describe("Ollama probe owner delivery (continued)", function()
	helpers.it("keeps a repeated settlement of an answered request out of the next one", function()
		with_probe(function(owner, world)
			owner.request(ORIGIN, world.observe)
			world.gets[1].done("first")
			local repeated = world.observers[1]
			settle(world)
			helpers.assert_eq(owner.request(ORIGIN, world.observe), true)
			repeated()
			helpers.assert_eq(world.delivered, { "first" })
			helpers.assert_eq(state(owner), { false, true })
		end)
	end)

	helpers.it("never delivers a request replaced while it was being acquired", function()
		with_probe(function(owner, world)
			world.settled = true
			world.on_get = function(done)
				world.on_get = nil
				done("replaced")
				owner.cancel()
				owner.request(ORIGIN, world.observe)
			end
			helpers.assert_eq(owner.request(ORIGIN, world.observe), true)
			helpers.assert_eq(world.delivered, {})
			helpers.assert_eq(state(owner), { false, true })
			world.gets[2].done("current")
			helpers.assert_eq(world.delivered, { "current" })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Cancellation =======
-- ===============================
-- ===============================

helpers.describe("Ollama probe owner cancellation", function()
	helpers.it("settles at once without registering an observer", function()
		with_probe(function(owner, world)
			owner.request(ORIGIN, world.observe)
			helpers.assert_eq(owner.cancel(), true)
			helpers.assert_eq(world.cancels, 1)
			helpers.assert_eq(#world.observers, 0)
			helpers.assert_eq(state(owner), { true, false })
		end)
	end)

	for name, setup in pairs({
		["false"] = function(world) world.cancel_result = false end,
		["truthy"] = function(world) world.cancel_result = "yes" end,
		["a throw"] = function(world) world.cancel_throws = true end,
	}) do
		helpers.it("stays busy until settlement when cancel answers " .. name, function()
			with_probe(function(owner, world)
				setup(world)
				helpers.assert_eq(owner.cancel(), false)
				helpers.assert_eq(state(owner), { false, false })
				settle(world)
				helpers.assert_eq(state(owner), { true, false })
			end)
		end)
	end
end)

return true
