--- tests/unit/ai/engine/api/test_network_env_admission_run.lua

--- ==============================================================================
--- MODULE: Network Environment — Admission As The Shell Runs It
--- DESCRIPTION:
--- The managed receiver is admitted by running it: an interpreter that cannot
--- load it stops the child with the refusal status. A policy file that cannot
--- even be opened is named, not tripped over.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.api.network_env_world")

--- Runs a prelude in bash with this interpreter and returns the exit status.
local function exit_status(prelude, python)
	local script = os.tmpname()
	local file = assert(io.open(script, "w"))
	file:write("PYTHON_BIN=", python, "\n", prelude, "exit 0\n")
	file:close()
	local _, _, status = os.execute("/bin/bash '" .. script .. "' >/dev/null 2>&1")
	os.remove(script)
	return status
end

helpers.describe("managed receiver admission", function()
	helpers.it("stops the child when the interpreter cannot admit the receiver", function()
		World.with({}, function(env)
			local prelude = assert(env.managed_http_prelude("t"))
			local refusal = require("ai.engine.api.opaque_network_admission").refusal_exit_code
			helpers.assert_eq(exit_status(prelude, "/bin/false"), refusal)
			helpers.assert_eq(exit_status(prelude, "/bin/true"), 0)
			-- A real interpreter runs the probe: no signed worker answers here
			helpers.assert_eq(exit_status(prelude, "python3"), refusal)
		end)
	end)
end)

helpers.describe("proxy policy that cannot be opened", function()
	helpers.it("is named unreadable", function()
		World.with({}, function(env)
			local open = io.open
			io.open = function(path, mode)
				if path:sub(-#"proxy_policy.json") == "proxy_policy.json" then return nil, "refused" end
				return open(path, mode)
			end
			local ok, value, why = pcall(env.https_route_expansion)
			io.open = open
			helpers.assert_eq({ ok, why }, { true, "the shared proxy policy is unreadable" })
			helpers.assert_nil(value)
		end)
	end)
end)

return true
