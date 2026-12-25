--- _shared/tests/lua/onboarding/publication_settlement_mutation_contract.lua

--- ==============================================================================
--- MODULE: Wizard Publication Settlement Contract
--- DESCRIPTION:
--- How a retained debt is settled, and the gate that admits one callback stack.
--- ==============================================================================

local Fixture = require("tests.lua.onboarding.publication_mutation_fixture")

--- Settling a debt through the inverse.
local function restore_cases(helpers, F)
	local with_inverse, indebted, restorable = F.with_inverse, F.indebted, F.restorable
	helpers.it("restores once through the pinned files after a literal settlement", function()
		with_inverse(function(spec)
			local owner, h = restorable()
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(#spec.restored, 1)
			helpers.assert_true(rawequal(spec.restored[1][2], h.files))
			helpers.assert_true(rawequal(spec.restored[1][1], spec.settled[1]))
			helpers.assert_eq(owner.pending(), false)
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq({ #spec.settled, #spec.restored }, { 1, 1 })
		end)
	end)

	helpers.it("keeps the debt until settlement and inverse answer true", function()
		with_inverse(function(spec)
			local owner = restorable()
			for _, answer in ipairs({ false, "true" }) do
				spec.on_settle = function() return answer end
				helpers.assert_eq(owner.retry_restore(), false)
				spec.on_settle = nil
				spec.on_restore = function() return answer end
				helpers.assert_eq(owner.retry_restore(), false)
				helpers.assert_eq(owner.pending(), true)
			end
			helpers.assert_eq(#spec.restored, 2)
			spec.on_settle = function() error("native") end
			helpers.assert_eq(owner.retry_restore(), false)
			spec.on_settle, spec.on_restore = nil, nil
			helpers.assert_eq(owner.retry_restore(), true, "a raising settlement releases the guard")
		end)
	end)

	helpers.it("never restores over an unknown effect", function()
		with_inverse(function(spec)
			local owner = indebted()
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(#spec.restored, 0)
			helpers.assert_eq(owner.pending(), true)
		end)
	end)

	helpers.it("stops when the settlement withdrew a helper", function()
		with_inverse(function(spec, _, Writer)
			local owner = restorable()
			local original = Writer.read_classified
			spec.on_settle = function() Writer.read_classified = function() end; return true end
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(#spec.restored, 0)
			Writer.read_classified, spec.on_settle = original, nil
			helpers.assert_eq(owner.retry_restore(), true)
		end)
	end)

	helpers.it("keeps the debt when the inverse withdrew the owner, and never repeats it", function()
		with_inverse(function(spec)
			local owner, h = restorable()
			spec.on_restore = function() h.admitted = false; return true end
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(owner.pending(), true)
			helpers.assert_eq(spec.settled[1].restored, true)
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(#spec.restored, 1)
			helpers.assert_eq(owner.pending(), false)
		end)
	end)
end

--- Rollbacks, reentry and the claiming token.
local function admission_cases(helpers, F)
	local PATH, UNSETTLED, with_inverse, host = F.PATH, F.UNSETTLED, F.with_inverse, F.host
	local receiver, restorable = F.receiver, F.restorable
	helpers.it("runs a retained scalar rollback without a file debt, only for a current owner", function()
		with_inverse(function()
			local h = host()
			local owner = receiver(h)
			local calls, answer = 0, "yes"
			helpers.assert_eq(owner.compensate("callback"), false)
			helpers.assert_eq(owner.pending(), false)
			helpers.assert_eq(owner.compensate(function() calls = calls + 1; return answer end), true)
			helpers.assert_eq(owner.pending(), true)
			helpers.assert_eq(owner.can_retire(), false)
			helpers.assert_eq({ owner.write(PATH, {}) }, { false, UNSETTLED })
			helpers.assert_eq(owner.retry_restore(), false)
			answer = true
			h.admitted = false
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(calls, 1)
			h.admitted = true
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq({ calls, owner.pending(), owner.can_retire() }, { 2, false, true })
		end)
	end)

	helpers.it("admits no reentry while a port runs", function()
		with_inverse(function(spec)
			local owner, h = restorable()
			local seen
			local function probe()
				seen = { owner.retry_restore(), owner.ready(), owner.can_retire(), owner.begin() == nil,
					owner.compensate(function() return true end), (owner.write(PATH, {})) }
			end
			local EXPECTED = { false, false, false, true, false, false }
			spec.on_settle = function() probe(); return false end
			owner.retry_restore()
			helpers.assert_eq(seen, EXPECTED)
			spec.on_settle = nil
			helpers.assert_eq(owner.retry_restore(), true)
			for _, hook in ipairs({ "on_current", "on_write" }) do
				seen = nil
				h[hook] = function()
					h[hook] = nil
					probe()
					return true, nil, "after"
				end
				if hook == "on_write" then
					helpers.assert_eq(owner.write(PATH, {}), true)
				else
					helpers.assert_eq(owner.ready(), true)
				end
				helpers.assert_eq(seen, EXPECTED, hook)
			end
		end)
	end)

	helpers.it("lets only the claiming token finish the host stack", function()
		with_inverse(function()
			local owner = receiver(host())
			helpers.assert_eq(owner.finish(nil), false)
			local token = owner.begin()
			helpers.assert_type(token, "table")
			helpers.assert_eq(owner.can_retire(), false)
			helpers.assert_eq(owner.finish(nil), false)
			helpers.assert_eq(owner.finish({}), false)
			helpers.assert_eq(owner.finish(token), true)
			helpers.assert_eq(owner.can_retire(), true)
		end)
	end)
end

--- The retained debt before a new stack, and the callback gate.
local function gate_cases(helpers, F)
	local with_inverse, restorable = F.with_inverse, F.restorable
	helpers.it("settles a retained debt before admitting a new stack", function()
		with_inverse(function(spec)
			local owner = restorable()
			spec.on_settle = function() return false end
			helpers.assert_eq(owner.ready(), false)
			helpers.assert_nil(owner.begin())
			spec.on_settle = nil
			helpers.assert_eq(owner.ready(), true)
			helpers.assert_eq({ owner.pending(), #spec.restored }, { false, 1 })
		end)
	end)

	helpers.it("keeps each gate's claim private and reusable", function()
		local Publication = require("onboarding.engine.publication")
		local first, second = Publication.callback_gate(), Publication.callback_gate()
		local claim = first.enter()
		helpers.assert_eq(second.busy(), false)
		helpers.assert_nil(first.enter())
		helpers.assert_eq(first.leave(claim), true)
		helpers.assert_eq(first.busy(), false)
		local again = first.enter()
		helpers.assert_type(again, "table")
		helpers.assert_eq(first.leave(claim), false, "a spent token cannot release a successor")
		helpers.assert_eq(first.leave(again), true)
	end)

	helpers.it("gates one callback stack at a time", function()
		local gate = require("onboarding.engine.publication").callback_gate()
		helpers.assert_eq(gate.busy(), false)
		helpers.assert_eq(gate.leave(nil), false)
		local claim = gate.enter()
		helpers.assert_eq(gate.leave(nil), false)
		helpers.assert_eq(gate.busy(), true)
		helpers.assert_eq(gate.leave(claim), true)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local F = Fixture(helpers)
	helpers.describe("wizard publication settlement", function()
		restore_cases(helpers, F)
		admission_cases(helpers, F)
		gate_cases(helpers, F)
	end)
end
