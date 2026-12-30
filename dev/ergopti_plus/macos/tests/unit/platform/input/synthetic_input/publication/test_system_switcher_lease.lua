--- tests/unit/platform/input/synthetic_input/publication/test_system_switcher_lease.lua

--- ==============================================================================
--- MODULE: System Switcher Lease
--- DESCRIPTION:
--- The switcher input owner borrows its transaction and its tags from the synthetic
--- adapter, and the adapter forwards each request to that single owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local assert_refused = Publication.assert_refused
local INPUT_MODULE = "keyboard.adapters.system_switcher_input"

local REQUESTS = {
	{ call = "prepare_system_switcher", method = "prepare", arguments = 3 },
	{ call = "post_system_switcher_edge", method = "post", arguments = 2 },
	{ call = "system_switcher_observation_current", method = "observed", arguments = 2 },
	{ call = "system_switcher_release_current", method = "released", arguments = 1 },
	{ call = "cancel_system_switcher", method = "cancel", arguments = 1 },
	{ call = "retire_system_switcher", method = "retire", arguments = 1 },
}

--- Runs a scenario over a double of the native switcher input owner.
--- @param scenario function Receives world, seat.
local function with_seat(scenario)
	Publication.with_world(nil, function(world)
		local seat = { ready = true, answer = true, constructed = 0, received = {} }
		local owner = { ready = function() return seat.ready end }
		for _, request in ipairs(REQUESTS) do
			owner[request.method] = function(...)
				seat.received[request.method] = table.pack(...)
				return seat.answer
			end
		end
		local previous = package.loaded[INPUT_MODULE]
		package.loaded[INPUT_MODULE] = { new = function(config, provenance, policy)
			seat.constructed = seat.constructed + 1
			seat.config, seat.provenance, seat.policy = config, provenance, policy
			return not seat.refused and owner or nil
		end }
		local ok, failure = xpcall(scenario, debug.traceback, world, seat)
		package.loaded[INPUT_MODULE] = previous
		if not ok then error(failure, 0) end
	end)
end

--- Admission that always agrees.
--- @return boolean admitted
local function admitted() return true end

helpers.describe("the adapter owns one native switcher", function()
	helpers.it("answers no to everything before it is bound", function()
		with_seat(function(world, seat)
			helpers.assert_eq(world.api.system_switcher_available(), false)
			for _, request in ipairs(REQUESTS) do
				helpers.assert_eq(world.api[request.call]({}, 1), false, request.call)
			end
			seat.refused = true
			helpers.assert_eq(world.api.init_system_switcher({}, {}), false)
			helpers.assert_eq(world.api.system_switcher_available(), false, "a refused owner is not kept")
			seat.refused = false
			helpers.assert_eq(world.api.init_system_switcher({}, {}), true, "and may be asked again")
		end)
	end)

	helpers.it("binds once, with the caller's descriptor and policy", function()
		with_seat(function(world, seat)
			local config, policy = {}, {}
			helpers.assert_eq(world.api.init_system_switcher(config, policy), true)
			helpers.assert_eq(rawequal(seat.config, config) and rawequal(seat.policy, policy), true)
			helpers.assert_eq(world.api.init_system_switcher(config, policy), false)
			helpers.assert_eq(seat.constructed, 1)
		end)
	end)

	helpers.it("forwards each request whole and returns the owner's answer", function()
		with_seat(function(world, seat)
			world.api.init_system_switcher({}, {})
			local sent = { {}, function() end, function() end }
			for _, request in ipairs(REQUESTS) do
				for _, answer in ipairs({ true, false }) do
					seat.answer = answer
					helpers.assert_eq(world.api[request.call](table.unpack(sent, 1, request.arguments)), answer, request.call)
				end
				local received = seat.received[request.method]
				helpers.assert_eq(received.n, request.arguments, request.call)
				for index = 1, request.arguments do
					helpers.assert_eq(rawequal(received[index], sent[index]), true, request.call .. " #" .. index)
				end
			end
		end)
	end)

	helpers.it("is available only while ready and admission is open", function()
		with_seat(function(world, seat)
			world.api.init_system_switcher({}, {})
			helpers.assert_eq(world.api.system_switcher_available(), true)
			seat.ready = false
			helpers.assert_eq(world.api.system_switcher_available(), false)
			seat.ready = true
			local fence = world.api.acquire_admission_fence("unit")
			helpers.assert_eq(world.api.system_switcher_available(), false)
			world.api.release_admission_fence(fence)
			helpers.assert_eq(world.api.system_switcher_available(), true)
		end)
	end)
end)

--- Binds the double and returns the provenance the adapter lent it.
--- @param world table World.
--- @param seat table Seat.
--- @return table provenance
local function bind(world, seat)
	world.api.init_system_switcher({}, {})
	return seat.provenance
end

helpers.describe("the switcher borrows its provenance through one lease", function()
	helpers.it("lends nothing while fenced or not admitted", function()
		with_seat(function(world, seat)
			local provenance = bind(world, seat)
			helpers.assert_nil(provenance.acquire({}, function() return false end))
			helpers.assert_nil(provenance.acquire({}, function() return "yes" end), "admission must be exactly true")
			local fence = world.api.acquire_admission_fence("unit")
			helpers.assert_nil(provenance.acquire({}, admitted))
			world.api.release_admission_fence(fence)
			helpers.assert_eq(world.api.stats().active_transactions, 0)
		end)
	end)

	helpers.it("tags each edge as an action of the switcher, in order", function()
		with_seat(function(world, seat)
			local provenance = bind(world, seat)
			local lease = provenance.acquire({}, admitted)
			helpers.assert_eq(world.api.stats().active_transactions, 1)
			helpers.assert_eq(lease.tx.sealed, true, "no other producer can join it")
			for ordinal, down in ipairs({ true, false }) do
				local metadata = world.api.lookup_tag(provenance.tag(lease, ordinal, down))
				helpers.assert_eq(metadata.owner, "gestures.system_switcher")
				helpers.assert_eq(metadata.effect, "action")
				helpers.assert_eq(metadata.phase, down and "down" or "up")
				helpers.assert_eq(metadata.ordinal, ordinal)
				helpers.assert_eq(metadata.batch, 0)
				helpers.assert_eq(metadata.generation, lease.tx.generation)
				helpers.assert_eq(metadata.control or metadata.loopback, false)
				helpers.assert_eq(world.api.decode_tag(metadata.tag).loopback, false)
			end
			assert_refused(function() provenance.tag({ tx = {}, token = lease.token }, 1, true) end,
				"platform.input.synthetic_input: invalid transaction", "a foreign lease")
		end)
	end)

	helpers.it("ends the lease once and tags nothing afterwards", function()
		with_seat(function(world, seat)
			local provenance = bind(world, seat)
			local lease = provenance.acquire({}, admitted)
			helpers.assert_eq(provenance.release(lease), true)
			helpers.assert_eq(world.api.stats().active_transactions, 0)
			helpers.assert_eq(provenance.release(lease), true, "a finished lease stays finished")
			assert_refused(function() provenance.tag(lease, 1, true) end, "switcher provenance retired", "after the end")
			helpers.assert_eq(world.api.stats().records, 0)
		end)
	end)

	helpers.it("refuses tags as soon as either half of the lease is gone", function()
		with_seat(function(world, seat)
			local provenance = bind(world, seat)
			for _, change in ipairs({
				function(lease) lease.tx.completed = true end,
				function(lease) lease.token.active = false end,
			}) do
				local lease = provenance.acquire({}, admitted)
				change(lease)
				assert_refused(function() provenance.tag(lease, 1, true) end, "switcher provenance retired", "half a lease")
			end
		end)
	end)
end)

helpers.describe("the switcher borrows its provenance through one lease, part 2", function()
	helpers.it("does not report a release its transaction has not reached", function()
		with_seat(function(world, seat)
			local provenance = bind(world, seat)
			local lease = provenance.acquire({}, admitted)
			lease.tx.retain_count = lease.tx.retain_count + 1
			helpers.assert_eq(provenance.release(lease), false, "another retain is still active")
			helpers.assert_eq(provenance.release(lease), false)
			local refused = provenance.acquire({}, admitted)
			local release = world.api.release
			world.api.release = function(tx, token)
				release(tx, token)
				return false
			end
			helpers.assert_eq(provenance.release(refused), false, "the adapter refused the release itself")
			world.api.release = release
		end)
	end)
end)
