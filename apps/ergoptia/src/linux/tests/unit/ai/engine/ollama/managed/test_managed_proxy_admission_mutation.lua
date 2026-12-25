--- tests/unit/ai/engine/ollama/managed/test_managed_proxy_admission_mutation.lua

--- ==============================================================================
--- MODULE: Managed Ollama Proxy Port Admission
--- DESCRIPTION:
--- What the proxy port hands to and asks of its ports: the routing policy reads
--- only the proxy variables it names out of the process environment, a row that
--- is no assignment is skipped, and an operation revoked while the budget is
--- read consults the caller's authorization no further.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.managed_proxy_world")

local REGISTRY = World.REGISTRY
local RELAY = World.RELAY
local pac = World.pac
local run = World.run

--- The shared policy, keeping a record of the environment each route receives.
local function recording_policy(seen)
	local base = World.override({ mode = "automatic" })
	return setmetatable({ route = function(url, environment)
		seen[#seen + 1] = environment
		return base.route(url, environment)
	end }, { __index = base })
end

helpers.describe("Managed Ollama proxy environment admission", function()
	helpers.it("the routing policy receives the proxy variables alone", function()
		local seen = {}
		local w = run({ policy = recording_policy(seen), rows = { "API_TOKEN=secret", "HOME=/home/someone",
			"HTTPS_PROXY=http://mine:1" } })
		helpers.assert_eq(seen, { { HTTPS_PROXY = "http://mine:1" } })
		helpers.assert_eq(w.results, { { ok = true, environment = {} } })
	end)

	helpers.it("an environment row that is no assignment is skipped, not fatal", function()
		local seen = {}
		local w = run({ policy = recording_policy(seen), rows = { "not an assignment", "=orphan",
			"HTTPS_PROXY=http://mine:1" } })
		helpers.assert_eq(seen, { { HTTPS_PROXY = "http://mine:1" } })
		helpers.assert_eq(w.results, { { ok = true, environment = {} } })
	end)
end)

helpers.describe("Managed Ollama proxy revocation while the budget is read", function()
	helpers.it("a cancelled operation asks for no authorization and starts no probe", function()
		local asked, asked_at_cancel = 0, nil
		local w = run({ origins = { REGISTRY }, authorized = function()
			asked = asked + 1
			return true
		end }, function(w)
			w.remaining = function()
				asked_at_cancel = asked
				w.operation:cancel()
				return 5000
			end
			w.calls[1].callback(pac(RELAY, "direct://"))
		end)
		helpers.assert_eq(asked_at_cancel, 1, "the answer itself was admitted before the budget reading")
		helpers.assert_eq(asked, asked_at_cancel, "nothing is asked once the operation is revoked")
		helpers.assert_eq(World.kinds(w), "lookup")
		helpers.assert_eq(w.results, {})
	end)
end)

return true
