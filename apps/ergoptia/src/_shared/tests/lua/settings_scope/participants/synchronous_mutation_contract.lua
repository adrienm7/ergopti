--- _shared/tests/lua/settings_scope/participants/synchronous_mutation_contract.lua

--- ==============================================================================
--- MODULE: Synchronous Scope Participant Boundary Contract
--- DESCRIPTION:
--- Replays the synchronous participant against scripted ports that log every
--- call, so each step order and refusal text has one exact expected trace.
--- ==============================================================================

local Participant = require("settings.engine.scope.participant")
local Refusal = require("tests.lua.settings_scope.participants.refusal_fixture")

--- One scripted owner: `pending` may be any value, the answers are tuples.
local function owner_of(world, name)
	local owner = { name = name, debt = false, answers = {} }
	local function port(verb)
		return function()
			world.calls[#world.calls + 1] = name .. "." .. verb
			local answer = owner.answers[verb]
			if answer == nil then return true end
			return answer[1], answer[2]
		end
	end
	owner.revert, owner.release, owner.retry_restore = port("revert"), port("release"), port("retry_restore")
	owner.pending = function() return owner.debt end
	return owner
end
--- Builds a participant whose apply creates the next scripted owner.
local function build()
	local world = { calls = {} }
	world.participant = Participant.synchronous({
		apply = function(mode)
			world.calls[#world.calls + 1] = "apply " .. tostring(mode)
			if world.during then world.during() end
			if world.next ~= nil then world.owner = world.next or nil end
			if world.raise then error(world.raise, 0) end
			return world.answer[1], world.answer[2]
		end,
		owner = function()
			if world.provider_fault then error(world.provider_fault, 0) end
			return world.owner
		end,
	})
	world.answer = { true, "applied" }
	world.next = owner_of(world, "first")
	--- Runs one port and returns every settlement it made.
	function world.run(port, ...)
		local settled = {}
		local arguments = { ... }
		arguments[#arguments + 1] = function(ok, detail) settled[#settled + 1] = { ok, detail } end
		world.participant[port]((table.unpack or unpack)(arguments))
		return settled
	end
	function world.take() local calls = world.calls; world.calls = {}; return calls end
	return world
end

local function commit_cases(helpers)
	local eq = helpers.assert_eq
	local refuses = Refusal(helpers)
	helpers.it("requires its two ports and a complete owner", function()
		local message = "a synchronous scope participant requires apply and owner ports"
		local function port() end
		refuses(message, function() Participant.synchronous("ports") end)
		refuses(message, function() Participant.synchronous({ owner = port }) end)
		refuses(message, function() Participant.synchronous({ apply = port }) end)
		for _, missing in ipairs({ "revert", "release", "pending", "retry_restore" }) do
			local world = build()
			world.owner = owner_of(world, "partial")
			world.owner[missing] = nil
			refuses("scope owner cannot take part in a composition", world.participant.pending, missing)
		end
		local world = build()
		world.owner = "owner"
		refuses("scope owner cannot take part in a composition", world.participant.pending)
	end)

	helpers.it("applies, reverts and releases one committed request", function()
		local world = build()
		eq(world.participant.pending(), false, "no request has run")
		eq(world.run("apply", "clear"), { { true, "applied" } })
		eq(world.participant.pending(), false)
		eq(world.run("apply", "clear"), { { false, "the participant retains an unsettled request" } })
		eq(world.run("revert"), { { true } })
		eq(world.participant.release(), nil)
		eq(world.take(), { "apply clear", "first.revert", "first.release" })
		eq(world.run("revert"), { { false, "no committed scope to revert" } })
		eq(world.participant.release(), nil, "nothing is left to forget")
		eq(world.run("retry_restore"), { { true } })
		eq(world.take(), {})
		world.next = owner_of(world, "second")
		eq(world.run("apply", "recommended"), { { true, "applied" } })
		eq(world.take(), { "apply recommended" })
	end)

	helpers.it("admits a new request and a repair once its commit is reverted", function()
		local world = build()
		world.run("apply", "clear")
		world.run("revert")
		eq(world.run("retry_restore"), { { true } })
		world.run("apply", "clear")
		world.run("revert")
		eq(world.run("apply", "clear"), { { true, "applied" } })
		eq(world.take(), { "apply clear", "first.revert", "first.retry_restore", "apply clear", "first.revert", "apply clear" })
	end)

	helpers.it("keeps the committed inverse while its revert or release is refused", function()
		local world = build()
		world.run("apply", "clear")
		local owner = world.owner
		owner.answers.revert = { false, "held" }
		eq(world.run("revert"), { { false, "held" } })
		owner.answers.revert = { 1, "truthy" }
		eq(world.run("revert"), { { false, "truthy" } }, "only a literal true reverts")
		eq(world.run("apply", "clear"), { { false, "the participant retains an unsettled request" } })
		for _, refusal in ipairs({ { false, "lease held" }, { 1, "lease held" }, { "yes", "lease held" } }) do
			owner.answers.release = refusal
			eq({ world.participant.release() }, { false, "lease held" })
		end
		owner.answers.release = { false }
		eq({ world.participant.release() }, { false, "scope inverse release refused" })
		owner.debt = true
		world.take()
		eq({ world.participant.release() }, { false })
		owner.debt = nil
		eq({ world.participant.release() }, { false }, "an unknown debt is a debt")
		eq(world.take(), {}, "an owner in debt is not asked to forget")
		owner.debt, owner.answers.release = false, { nil }
		owner.release = function() world.calls[#world.calls + 1] = "void release" end
		eq(world.participant.release(), nil)
		eq(world.take(), { "void release" })
		eq(world.run("revert"), { { false, "no committed scope to revert" } })
	end)
end

local function refused_request_cases(helpers)
	local eq = helpers.assert_eq
	helpers.it("reports a refused request and lets the next one run", function()
		local world = build()
		for _, answer in ipairs({ { false, "busy" }, { 1, "busy" }, { nil, "busy" } }) do
			world.answer = answer
			eq(world.run("apply", "clear"), { { false, "busy" } })
		end
		eq(world.take(), { "apply clear", "apply clear", "apply clear" })
		world.next, world.owner, world.answer = false, nil, { false, "no backend" }
		world.participant.release()
		eq(world.run("apply", "clear"), { { false, "no backend" } }, "a refusal without an owner stays retryable")
		eq(world.participant.pending(), false)
	end)

	helpers.it("settles a raising request as a refusal of its retained owner", function()
		local world = build()
		world.raise = "native fault"
		eq(world.run("apply", "clear"), { { false, "native fault" } })
		world.owner.debt = true
		eq(world.participant.pending(), true)
		eq(world.run("apply", "clear"), { { false, "the current scope provider retains unsettled debt" } })
		eq(world.run("retry_restore"), { { true } })
		eq(world.take(), { "apply clear", "first.retry_restore" })
	end)

	helpers.it("stays blocked once a request lost its owner", function()
		local lost = "the scope request did not retain a valid owner"
		local function check(world, label)
			eq(world.run("apply", "clear"), { { false, lost } }, label)
			eq(world.participant.pending(), true, label)
			eq(world.run("apply", "clear"), { { false, "the participant retains an unsettled request" } }, label)
			eq(world.run("revert"), { { false, "the scope request owner is unavailable" } }, label)
			eq(world.run("retry_restore"), { { false, "the scope request owner is unavailable" } }, label)
			eq({ world.participant.release() }, { false }, label)
			eq(world.take(), { "apply clear" }, label)
		end
		local world = build()
		world.next = false
		check(world, "committed without an owner")
		world = build()
		world.next, world.raise = false, "native fault"
		check(world, "raised without an owner")
		world = build()
		world.during = function() world.provider_fault = "provider lost" end
		world.answer = { false, "busy" }
		check(world, "the provider raised after the request")
	end)
end

local function admission_cases(helpers)
	local eq = helpers.assert_eq
	helpers.it("asks the retained and the current owner before a request", function()
		local world = build()
		world.owner = owner_of(world, "older")
		for _, debt in ipairs({ true, 1 }) do
			world.owner.debt = debt
			eq(world.participant.pending(), true)
			eq(world.run("apply", "clear"), { { false, "the current scope provider retains unsettled debt" } })
		end
		world.owner.debt = false
		world.provider_fault = "provider lost"
		eq(world.run("apply", "clear"), { { false, "provider lost" } })
		world.provider_fault = nil
		eq(world.take(), {})
		world.answer = { false, "busy" }
		eq(world.run("apply", "clear"), { { false, "busy" } }, "a refused admission leaves the participant usable")
		local retained = world.owner
		retained.debt = true
		world.owner = owner_of(world, "newer")
		eq(world.participant.pending(), true, "the retained owner's debt outlives the provider's change")
		eq(world.run("apply", "clear"), { { false, "the current scope provider retains unsettled debt" } })
	end)

	helpers.it("refuses every port while its own request runs", function()
		local world = build()
		local seen
		world.during = function()
			world.during = nil
			seen = { world.participant.pending(), world.run("apply", "clear"), world.run("revert"),
				{ world.participant.release() }, world.run("retry_restore") }
		end
		eq(world.run("apply", "clear"), { { true, "applied" } })
		eq(seen, { true, { { false, "the participant retains an unsettled request" } },
			{ { false, "the scope request owner is unavailable" } }, { false }, { { false, "the scope request owner is unavailable" } } })
		eq(world.take(), { "apply clear" })
	end)

	helpers.it("retries only a request that is no longer committed cleanly", function()
		local world = build()
		world.run("apply", "clear")
		world.take()
		eq(world.run("retry_restore"), { { false, "the committed scope still requires its inverse" } })
		eq(world.take(), {})
		world.owner.debt = true
		world.owner.answers.retry_restore = { false, "still held" }
		eq(world.run("retry_restore"), { { false, "still held" } })
		world.owner.answers.retry_restore = { 1, "truthy" }
		eq(world.run("retry_restore"), { { false, "truthy" } })
		world.owner.answers.retry_restore = { true, "settled" }
		eq(world.run("retry_restore"), { { true, "settled" } })
		eq(world.take(), { "first.retry_restore", "first.retry_restore", "first.retry_restore" })
		eq(world.run("retry_restore"), { { true } }, "the settled owner is forgotten")
		world.owner.debt = false
		eq(world.run("apply", "clear"), { { true, "applied" } }, "a settled debt also ends the commitment")
		eq(world.take(), { "apply clear" })
	end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("synchronous scope participant (boundaries)", function()
		commit_cases(helpers)
		refused_request_cases(helpers)
		admission_cases(helpers)
	end)
end
