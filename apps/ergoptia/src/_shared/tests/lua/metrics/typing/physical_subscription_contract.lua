--- _shared/tests/lua/metrics/typing/physical_subscription_contract.lua

--- ==============================================================================
--- MODULE: Physical Subscription Lifetime Contract
--- DESCRIPTION:
--- A keyboard subscription is retired only once it detached and every callback
--- under it has returned: these cases pin who may detach it, when it says it is
--- retired and that a source's own results and errors pass through unchanged.
--- ==============================================================================

local M = {}

local Lifetime = require("metrics.engine.capture.physical_subscription_lifetime")

--- One subscription whose source detaches when asked.
local function fresh(bind)
	local owner, token = {}, {}
	local lifetime = Lifetime.new(owner, token)
	local capability = lifetime.capability()
	if bind ~= false then lifetime.bind_detach(function() lifetime.detach(); return true end) end
	return lifetime, capability, owner, token
end

--- Who holds the subscription, and who may end it.
local function identity_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_subscription_lifetime: identity and detach", function()
		helpers.it("answers only its exact owner and token", function()
			local _, capability, owner, token = fresh()
			helpers.assert_true(rawequal(capability.identity(owner), token))
			helpers.assert_nil(capability.identity({}))
			helpers.assert_eq(capability.current(owner, token), true)
			helpers.assert_eq(capability.current({}, token), false)
			helpers.assert_eq(capability.current(owner, {}), false)
			for _, arguments in ipairs({ { nil, token }, { "owner", token }, { owner, nil }, { owner, "token" } }) do
				local ok, why = pcall(Lifetime.new, arguments[1], arguments[2])
				helpers.assert_true(not ok and tostring(why):find("Missing subscription identities", 1, true) ~= nil, tostring(why))
			end
		end)

		helpers.it("detaches for its owner only, and stays detached", function()
			local lifetime, capability, owner, token = fresh()
			helpers.assert_eq(capability.detach({}, token), false)
			helpers.assert_eq(capability.current(owner, token), true, "a stranger changes nothing")
			helpers.assert_eq(capability.retired(owner, token), false)
			helpers.assert_eq(capability.detach(owner, token), true)
			helpers.assert_eq(capability.detach(owner, token), true)
			helpers.assert_eq(capability.current(owner, token), false)
			helpers.assert_eq(capability.retired(owner, token), true)
			helpers.assert_eq(capability.retired({}, token), false)
			helpers.assert_nil(lifetime.enter(), "no callback starts after detach")
		end)

		helpers.it("stops admitting callbacks when the source refuses to detach, and can be asked again", function()
			local lifetime, capability, owner, token = fresh(false)
			helpers.assert_eq(capability.detach(owner, token), false, "no source operation yet")
			helpers.assert_eq(capability.current(owner, token), true)
			local answers = { function() return false end, function() error("busy") end,
				function() return true end, function() lifetime.detach(); return "done" end }
			local asked = 0
			lifetime.bind_detach(function(given_owner, given_token)
				asked = asked + 1
				helpers.assert_true(rawequal(given_owner, owner) and rawequal(given_token, token))
				if answers[asked] then return answers[asked]() end
				lifetime.detach()
				return true
			end)
			for attempt = 1, 3 do
				helpers.assert_eq(capability.detach(owner, token), false, "attempt " .. attempt)
				helpers.assert_eq(capability.current(owner, token), false)
			end
			helpers.assert_eq(asked, 3, "a refused detach is asked again")
			helpers.assert_eq(capability.detach(owner, token), false, "detached, yet not acknowledged")
			helpers.assert_eq(capability.detach(owner, token), true)
			helpers.assert_eq(asked, 4)
		end)
	end)
end

--- The one operation that detaches a source.
local function operation_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_subscription_lifetime: the detach operation", function()
		helpers.it("asks the source once while a detach is running", function()
			local lifetime, capability, owner, token = fresh(false)
			local asked, inner = 0, nil
			lifetime.bind_detach(function()
				asked = asked + 1
				inner = capability.detach(owner, token)
				return false
			end)
			helpers.assert_eq(capability.detach(owner, token), false)
			helpers.assert_eq({ asked, inner }, { 1, false })
		end)

		helpers.it("takes one detach operation", function()
			local lifetime = fresh()
			local other = fresh(false)
			for _, attempt in ipairs({ { lifetime, function() end }, { other, "not a function" } }) do
				local ok, why = pcall(attempt[1].bind_detach, attempt[2])
				helpers.assert_true(not ok and tostring(why):find("Invalid subscription detach owner", 1, true) ~= nil, tostring(why))
			end
		end)

		helpers.it("revokes its admission without claiming retirement", function()
			local lifetime, capability, owner, token = fresh()
			lifetime.revoke()
			helpers.assert_eq(capability.current(owner, token), false)
			helpers.assert_eq(capability.retired(owner, token), false)
		end)
	end)
end

--- The callbacks still running, and the one hint given when they are done.
local function frame_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_subscription_lifetime: running callbacks", function()
		helpers.it("is retired only once the last callback returned", function()
			local lifetime, capability, owner, token = fresh()
			local first, second = lifetime.enter(), lifetime.enter()
			capability.detach(owner, token)
			helpers.assert_eq(capability.retired(owner, token), false)
			helpers.assert_eq(lifetime.leave(first), true)
			helpers.assert_eq(lifetime.leave(first), false, "a callback returns once")
			helpers.assert_eq(lifetime.leave({}), false)
			helpers.assert_eq(capability.retired(owner, token), false)
			helpers.assert_eq(lifetime.leave(second), true)
			helpers.assert_eq(capability.retired(owner, token), true)
		end)

		helpers.it("tells its one listener when it is retired, and not before", function()
			local lifetime, capability, owner, token = fresh()
			local told, retired_then = 0, nil
			local function listener()
				told = told + 1
				retired_then = capability.retired(owner, token)
				error("a listener's failure stays its own")
			end
			helpers.assert_eq(capability.on_retired({}, token, listener), false)
			helpers.assert_eq(capability.on_retired(owner, {}, listener), false)
			helpers.assert_eq(capability.on_retired(owner, token, "listener"), false)
			helpers.assert_eq(capability.on_retired(owner, token, listener), true)
			helpers.assert_eq(capability.on_retired(owner, token, listener), false)
			local frame = lifetime.enter()
			capability.detach(owner, token)
			helpers.assert_eq(told, 0)
			lifetime.leave(frame)
			helpers.assert_eq({ told, retired_then }, { 1, false })
			helpers.assert_eq(capability.retired(owner, token), true)
		end)
	end)
end

--- Late listeners and the source callbacks themselves.
local function source_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_subscription_lifetime: source callbacks", function()
		helpers.it("tells a listener registered after retirement at once, then lets it go", function()
			local _, capability, owner, token = fresh()
			capability.detach(owner, token)
			local kept = setmetatable({}, { __mode = "v" })
			local told = 0
			do
				local listener = function() told = told + 1 end
				kept[1] = listener
				capability.on_retired(owner, token, listener)
			end
			helpers.assert_eq(told, 1)
			-- A compiled trace holds the functions it ran as constants.
			if type(jit) == "table" then jit.flush() end
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(kept[1], "the subscription keeps no listener it has told")
		end)

		helpers.it("runs a source callback as a frame and hands back all it returned", function()
			local lifetime, capability, owner, token = fresh()
			local function results(...)
				local n = select("#", ...)
				return { n, ... }
			end
			local during
			helpers.assert_eq(results(lifetime.run(function(a, b, c)
				capability.detach(owner, token)
				during = capability.retired(owner, token)
				return c, b, a
			end, 1, nil, 3)), { 3, 3, nil, 1 })
			helpers.assert_eq(during, false)
			helpers.assert_eq(capability.retired(owner, token), true)
			helpers.assert_eq(lifetime.run(function(value) return value end, "after detach"), "after detach")
		end)

		helpers.it("raises a callback's own error unchanged and ends its frame", function()
			local lifetime, capability, owner, token = fresh()
			local ok, why = pcall(lifetime.run, function() error("source failed", 0) end)
			helpers.assert_eq({ ok, why }, { false, "source failed" })
			capability.detach(owner, token)
			helpers.assert_eq(capability.retired(owner, token), true)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	identity_cases(helpers)
	operation_cases(helpers)
	frame_cases(helpers)
	source_cases(helpers)
end

return M
