--- _shared/tests/lua/metrics/typing/physical_lease_policy_contract.lua

--- ==============================================================================
--- MODULE: Physical Lease Policy Contract
--- DESCRIPTION:
--- A capture lease is admitted, lost, retried, rotated, suspended and stopped by
--- explicit decisions. These cases pin each decision, what a stranger or a stale
--- request gets, and that a source which stops answering ends the lease for good.
--- ==============================================================================

local M = {}

local Policy = require("metrics.engine.capture.physical_lease_policy")

--- One policy with scripted ports.
local function world()
	local w = { owner = {}, lease = {}, current = true, retired = true, asked = {} }
	w.ports = {
		current = function() return w.current end,
		lease_identity = function() return w.lease end,
		retired = function(request) w.asked[#w.asked + 1] = request return w.retired end,
	}
	w.policy = Policy.new(w.owner, w.ports)
	function w.begin()
		w.request = w.policy.begin(w.owner)
		return w.request
	end
	function w.admit()
		w.begin()
		w.policy.captured(w.owner, w.request, w.lease)
		return w.policy.admitted(w.owner, w.request, w.lease)
	end
	function w.call(name, ...) return { w.policy[name](w.owner, w.request, ...) } end
	function w.own(name) return { w.policy[name](w.owner) } end
	function w.state() return w.policy.status().state end
	return w
end

local function verdict(w, state, reason, retryable)
	return w.call("verdict", { state = state, reason = reason, retryable = retryable, lease_token = w.lease })
end

local LOST = { action = "retire", retryable = true }
local DENIED = { action = "retire", retryable = false }
local REFUSED = { nil, "policy_event_refused" }
local SOURCE = { nil, "policy_source_refused" }

--- One lease from its start to its admission.
local function admission_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lease_policy: admission", function()
		helpers.it("goes from prepared to admitted and asks for a rotation in ten minutes", function()
			local w = world()
			helpers.assert_eq(w.policy.status(), { state = "prepared", retries = 0 })
			helpers.assert_true(type(w.begin()) == "table")
			helpers.assert_eq(w.state(), "starting")
			helpers.assert_eq(w.policy.captured(w.owner, w.request, w.lease), true)
			helpers.assert_eq(w.call("admitted", w.lease), { { action = "arm_rotation", delay = 600 } })
			helpers.assert_eq(w.state(), "admitted")
			helpers.assert_eq(w.policy.captured(w.owner, w.request, w.lease), true, "the same lease again")
		end)

		helpers.it("admits only the captured lease the source still names", function()
			local w = world()
			w.begin()
			helpers.assert_eq(w.call("admitted", w.lease), REFUSED, "nothing captured yet")
			helpers.assert_eq(w.policy.captured(w.owner, w.request, "lease"), false)
			helpers.assert_eq(w.policy.captured(w.owner, w.request, {}), false, "not the source's lease")
			helpers.assert_eq(w.policy.captured(w.owner, w.request, w.lease), true)
			local other = {}
			helpers.assert_eq(w.policy.captured(w.owner, w.request, other), false, "a second lease")
			helpers.assert_eq(w.call("admitted", other), REFUSED)
			helpers.assert_eq(w.state(), "starting")
		end)

		helpers.it("refuses a stranger, a stale request and an event out of turn", function()
			local w = world()
			w.begin()
			for _, name in ipairs({ "admitted", "verdict", "rotate", "continue", "retry_ready" }) do
				helpers.assert_eq({ w.policy[name]({}, w.request, {}) }, { nil, "policy_identity_refused" }, name)
				helpers.assert_eq({ w.policy[name](w.owner, {}, {}) }, REFUSED, name)
			end
			for _, name in ipairs({ "begin", "suspend", "resume" }) do
				helpers.assert_eq({ w.policy[name]({}) }, { nil, "policy_identity_refused" }, name)
			end
			helpers.assert_eq(w.policy.captured({}, w.request, w.lease), false)
			helpers.assert_eq(w.policy.captured(w.owner, {}, w.lease), false)
			helpers.assert_eq(w.call("rotate"), REFUSED, "not admitted yet")
			helpers.assert_eq(w.call("continue"), REFUSED)
			helpers.assert_eq(w.call("retry_ready"), REFUSED)
			helpers.assert_eq(w.own("begin"), { nil, "policy_not_prepared" })
			helpers.assert_eq(w.state(), "starting", "a refusal changes nothing")
		end)

		helpers.it("takes no capture before a start or after the admission is lost", function()
			local w = world()
			helpers.assert_eq(w.policy.captured(w.owner, nil, w.lease), false)
			w.admit()
			w.call("rotate")
			helpers.assert_eq(w.policy.captured(w.owner, w.request, w.lease), false)
		end)
	end)
end

--- What a verdict of the capture source decides.
local function verdict_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lease_policy: verdicts", function()
		helpers.it("retries a lost capture three times, waiting longer each time, then denies", function()
			local w = world()
			local reasons = { { "lost", "overflow" }, { "lost", "sequence_exhausted" }, { "interrupted", "interrupted" } }
			for attempt, delay in ipairs({ 1, 2, 4 }) do
				w.admit()
				helpers.assert_eq(verdict(w, reasons[attempt][1], reasons[attempt][2], true), { LOST })
				helpers.assert_eq(w.policy.status(), { state = "retiring", retries = attempt })
				helpers.assert_eq(w.call("continue"), { { action = "retry", delay = delay } })
				helpers.assert_eq(w.state(), "waiting")
				helpers.assert_eq(w.call("retry_ready"), { { action = "start" } })
				helpers.assert_eq(w.state(), "prepared")
			end
			w.admit()
			helpers.assert_eq(verdict(w, "lost", "overflow", true), { DENIED })
			helpers.assert_eq(w.call("continue"), { { action = "deny" } })
			helpers.assert_eq(w.policy.status(), { state = "terminal", retries = 3 })
			local subscription = w.policy.subscription()
			helpers.assert_eq(subscription.current(w.owner, subscription.identity(w.owner)), false)
		end)

		helpers.it("denies at once an unavailable or failed capture, even while starting", function()
			for _, state in ipairs({ "unavailable", "failed" }) do
				local w = world()
				w.begin()
				w.policy.captured(w.owner, w.request, w.lease)
				helpers.assert_eq(verdict(w, state, "no device", false), { DENIED })
				helpers.assert_eq(w.call("continue"), { { action = "deny" } })
				helpers.assert_eq(w.policy.status().retries, 0)
			end
		end)

		helpers.it("ignores a verdict it does not know", function()
			local w = world()
			w.admit()
			for _, case in ipairs({ { "lost", "overflow", false }, { "lost", "interrupted", true },
				{ "lost", "other", true }, { "interrupted", "overflow", true }, { "unavailable", "gone", true },
				{ "unavailable", "", false }, { "failed", 4, false }, { "running", "gone", false },
				{ "lost", "overflow", "yes" } }) do
				helpers.assert_eq(verdict(w, case[1], case[2], case[3]), REFUSED,
					tostring(case[1]) .. " " .. tostring(case[2]) .. " " .. tostring(case[3]))
			end
			helpers.assert_eq(w.call("verdict", "lost"), REFUSED)
			helpers.assert_eq(w.call("verdict", setmetatable({ state = "failed", reason = "x", retryable = false,
				lease_token = w.lease }, {})), REFUSED)
			helpers.assert_eq(w.call("verdict", { state = "failed", reason = "x", retryable = false,
				lease_token = w.lease, extra = true }), REFUSED)
			helpers.assert_eq(w.state(), "admitted")
		end)

		helpers.it("ignores a verdict that names no captured lease or comes too late", function()
			local w = world()
			w.begin()
			helpers.assert_eq(w.call("verdict", { state = "failed", reason = "x", retryable = false }), REFUSED)
			w = world()
			w.admit()
			helpers.assert_eq(w.call("verdict", { state = "failed", reason = "x", retryable = false, lease_token = {} }),
				REFUSED)
			w.call("rotate")
			helpers.assert_eq(verdict(w, "failed", "x", false), REFUSED)
		end)
	end)
end

--- Rotation, suspension and resumption.
local function suspension_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lease_policy: rotation and suspension", function()
		helpers.it("starts again once a rotated capture is retired", function()
			local w = world()
			w.admit()
			helpers.assert_eq(w.call("rotate"), { { action = "retire", retryable = false, rotation = true } })
			w.retired = "yes"
			helpers.assert_eq(w.call("continue"), { nil, "policy_retirement_pending" })
			w.retired = true
			helpers.assert_eq(w.call("continue"), { { action = "start" } })
			helpers.assert_eq(w.state(), "prepared")
			helpers.assert_eq(w.asked, { w.request, w.request })
		end)

		helpers.it("holds a policy suspended before any start, and is ready on resume", function()
			local w = world()
			helpers.assert_eq(w.own("resume"), { { action = "hold" } })
			helpers.assert_eq(w.own("suspend"), { { action = "hold" } })
			helpers.assert_eq(w.state(), "suspended")
			helpers.assert_eq(w.own("suspend"), { { action = "hold" } })
			helpers.assert_eq(w.own("resume"), { { action = "ready" } })
			helpers.assert_eq(w.state(), "prepared")
		end)

		helpers.it("retires a running capture to suspend it, then starts again on resume", function()
			local w = world()
			w.admit()
			helpers.assert_eq(w.own("suspend"), { { action = "retire" } })
			helpers.assert_eq(w.state(), "suspending")
			w.retired = false
			helpers.assert_eq(w.call("continue"), { nil, "policy_retirement_pending" })
			w.retired = true
			helpers.assert_eq(w.call("continue"), { { action = "hold" } })
			helpers.assert_eq(w.state(), "suspended")
			helpers.assert_eq(w.own("resume"), { { action = "start" } })
		end)

		helpers.it("remembers a resume asked while retiring, unless suspended again", function()
			for _, again in ipairs({ false, true }) do
				local w = world()
				w.admit()
				w.own("suspend")
				helpers.assert_eq(w.own("resume"), { { action = "hold" } })
				if again then helpers.assert_eq(w.own("suspend"), { { action = "retire" } }) end
				helpers.assert_eq(w.call("continue"), { { action = again and "hold" or "start" } })
				helpers.assert_eq(w.state(), again and "suspended" or "prepared")
			end
		end)

		helpers.it("keeps the retry or the denial decided before the suspension", function()
			local w = world()
			w.admit()
			verdict(w, "lost", "overflow", true)
			w.own("suspend")
			w.call("continue")
			helpers.assert_eq(w.own("resume"), { { action = "retry", delay = 1 } })
			helpers.assert_eq(w.state(), "waiting")
			w = world()
			w.admit()
			verdict(w, "failed", "x", false)
			w.own("suspend")
			w.call("continue")
			helpers.assert_eq(w.own("resume"), { { action = "deny" } })
			helpers.assert_eq(w.state(), "terminal")
			local subscription = w.policy.subscription()
			helpers.assert_eq(subscription.current(w.owner, subscription.identity(w.owner)), false)
		end)
	end)
end

--- A source that stops answering, a reentrant port and the end of the policy.
local function withdrawal_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lease_policy: the source withdraws", function()
		helpers.it("ends the lease for good when the source is no longer current", function()
			for _, how in ipairs({ false, "yes", "raises" }) do
				local w = world()
				w.ports.current = function()
					if how == "raises" then error("gone") end
					return how
				end
				local policy = Policy.new(w.owner, w.ports)
				helpers.assert_eq({ policy.begin(w.owner) }, SOURCE, tostring(how))
				helpers.assert_eq(policy.status().state, "terminal")
				helpers.assert_eq({ policy.suspend(w.owner) }, SOURCE)
				helpers.assert_eq({ policy.resume(w.owner) }, SOURCE)
				helpers.assert_eq({ policy.begin(w.owner) }, { nil, "policy_not_prepared" })
			end
		end)

		helpers.it("ends the lease when the lease or its retirement cannot be read", function()
			local w = world()
			w.ports.lease_identity = function() error("gone") end
			local policy = Policy.new(w.owner, w.ports)
			local request = policy.begin(w.owner)
			helpers.assert_eq(policy.captured(w.owner, request, w.lease), false)
			helpers.assert_eq(policy.status().state, "terminal")
			for _, state in ipairs({ "suspending", "retiring" }) do
				local broken = world()
				broken.ports.retired = function() error("gone") end
				broken.policy = Policy.new(broken.owner, broken.ports)
				broken.admit()
				if state == "suspending" then broken.own("suspend") else broken.call("rotate") end
				helpers.assert_eq(broken.call("continue"), SOURCE, state)
				helpers.assert_eq(broken.state(), "terminal")
			end
		end)

		helpers.it("refuses what a port does from inside a decision", function()
			local w = world()
			local inner, policy
			policy = Policy.new(w.owner, {
				current = function()
					if not inner then
						inner = true
						inner = { policy.suspend(w.owner) }
					end
					return true
				end,
				lease_identity = w.ports.lease_identity, retired = w.ports.retired,
			})
			helpers.assert_eq({ policy.begin(w.owner) }, SOURCE)
			helpers.assert_eq(inner, SOURCE)
			helpers.assert_eq(policy.status().state, "terminal")
		end)

		helpers.it("loses the capture when the source withdraws as it is read", function()
			for _, port in ipairs({ "lease_identity", "retired" }) do
				local w = world()
				local original = w.ports[port]
				w.ports[port] = function(...) w.current = false return original(...) end
				w.policy = Policy.new(w.owner, w.ports)
				w.begin()
				if port == "lease_identity" then
					helpers.assert_eq(w.policy.captured(w.owner, w.request, w.lease), false)
				else
					w.policy.captured(w.owner, w.request, w.lease)
					w.call("admitted", w.lease)
					w.call("rotate")
					helpers.assert_eq(w.call("continue"), SOURCE)
				end
				helpers.assert_eq(w.state(), "terminal", port)
			end
		end)

	end)
end

--- The end of a policy, and how it is built.
local function ending_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_lease_policy: its end", function()
		helpers.it("stops for its owner or through its subscription, and stays stopped", function()
			local w = world()
			helpers.assert_eq(w.policy.stop({}), false)
			helpers.assert_eq(w.state(), "prepared")
			helpers.assert_eq(w.policy.stop(w.owner), true)
			helpers.assert_eq(w.state(), "stopped")
			local ended = w.policy.subscription()
			helpers.assert_eq(ended.current(w.owner, ended.identity(w.owner)), false, "its callbacks are still admitted")
			helpers.assert_eq(w.own("suspend"), SOURCE)
			w = world()
			w.begin()
			local subscription = w.policy.subscription()
			local token = subscription.identity(w.owner)
			helpers.assert_eq(subscription.detach({}, token), false)
			helpers.assert_eq(subscription.detach(w.owner, {}), false)
			helpers.assert_eq(w.state(), "starting")
			helpers.assert_eq(subscription.detach(w.owner, token), true)
			helpers.assert_eq(subscription.retired(w.owner, token), true)
			helpers.assert_eq(w.state(), "stopped")
			helpers.assert_eq(w.policy.captured(w.owner, w.request, w.lease), false)
		end)

		helpers.it("takes an owner and its three ports", function()
			local ports = world().ports
			local function refused(why, owner, given)
				local ok, failure = pcall(Policy.new, owner, given)
				helpers.assert_eq(ok, false, why)
				helpers.assert_contains(tostring(failure), why)
			end
			refused("Missing physical lease policy owner", "owner", ports)
			refused("Missing physical lease policy owner", {}, "ports")
			for _, name in ipairs({ "current", "lease_identity", "retired" }) do
				local partial = {}
				for key, port in pairs(ports) do partial[key] = port end
				partial[name] = nil
				refused("Missing physical lease policy ports", {}, partial)
			end
		end)
	end)
end

--- What a withdrawn or ended policy no longer does.
local function after_the_end_cases(helpers)
	local function subscribed(w)
		local subscription = w.policy.subscription()
		return subscription.current(w.owner, subscription.identity(w.owner))
	end

	helpers.describe("metrics.engine.capture.physical_lease_policy: after its end", function()
		helpers.it("withdraws its subscription when the source withdraws", function()
			local w = world()
			w.current = false
			helpers.assert_eq(w.own("begin"), SOURCE)
			helpers.assert_eq(subscribed(w), false)
		end)

		helpers.it("stays stopped, and stays denied, when asked to suspend or resume", function()
			for _, name in ipairs({ "suspend", "resume" }) do
				local w = world()
				w.policy.stop(w.owner)
				helpers.assert_eq(w.own(name), SOURCE, name)
				helpers.assert_eq(w.state(), "stopped", name)
				w = world()
				w.admit()
				verdict(w, "failed", "x", false)
				w.call("continue")
				helpers.assert_eq(w.own(name), SOURCE, name)
				helpers.assert_eq(w.state(), "terminal", name)
			end
		end)

		helpers.it("asks its source nothing more once a port stopped it", function()
			local w = world()
			local asked = 0
			w.ports.current = function() asked = asked + 1 return true end
			w.ports.retired = function()
				w.policy.stop(w.owner)
				asked = 0
				return true
			end
			w.policy = Policy.new(w.owner, w.ports)
			w.admit()
			w.call("rotate")
			helpers.assert_eq(w.call("continue"), SOURCE)
			helpers.assert_eq(asked, 0)
		end)

		helpers.it("takes no lease that is not an object, nor a second one", function()
			local w = world()
			w.lease = "lease"
			w.begin()
			helpers.assert_eq(w.policy.captured(w.owner, w.request, "lease"), false)
			w = world()
			w.admit()
			w.lease = {}
			helpers.assert_eq(w.policy.captured(w.owner, w.request, w.lease), false, "the source now names another")
		end)

		helpers.it("ends when the source withdraws before the lease is read", function()
			local w = world()
			local calls = 0
			local reads = 0
			w.ports.current = function() calls = calls + 1 return calls ~= 2 end
			w.ports.lease_identity = function() reads = reads + 1 return w.lease end
			w.policy = Policy.new(w.owner, w.ports)
			w.begin()
			calls = 0
			helpers.assert_eq(w.policy.captured(w.owner, w.request, w.lease), false)
			helpers.assert_eq({ w.state(), reads }, { "terminal", 0 })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	admission_cases(helpers)
	verdict_cases(helpers)
	suspension_cases(helpers)
	withdrawal_cases(helpers)
	ending_cases(helpers)
	after_the_end_cases(helpers)
end

return M
