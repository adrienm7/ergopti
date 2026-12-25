--- tests/unit/ai/engine/api/test_network_env_prelude_status.lua

--- ==============================================================================
--- MODULE: Network Prelude Status Propagation
--- DESCRIPTION:
--- Executes the generated preludes in Bash against a fixture policy:
--- 1. the child starts only when the policy succeeded, and keeps its status;
--- 2. an opaque client reports acceptance or the closed refusal frames;
--- 3. the policy's log calls are labelled with the child's tag;
--- 4. only a plain https origin reaches the shell.
--- ==============================================================================

local helpers = require("tests.helpers")

local POSIX = package.config:sub(1, 1) == "/"
local ACCEPTED = "__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted\n"
local REFUSED = "__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:"

local function sh_quote(value)
	return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function write(path, bytes)
	local file = assert(io.open(path, "wb"))
	file:write(bytes)
	file:close()
end

--- Runs `build(NetworkEnv)` with the policy file replaced by `policy`, then
--- executes the prelude followed by a child marker.
--- @return string output
local function execute(method, policy, tag)
	local NetworkEnv = require("ai.engine.api.network_env")
	local path = os.tmpname()
	write(path, policy)
	local original = NetworkEnv.policy_path
	NetworkEnv.policy_path = function() return path end
	local ok, prelude = pcall(NetworkEnv[method], tag or "TEST")
	NetworkEnv.policy_path = original
	assert(ok, prelude)
	local handle = assert(io.popen("bash -c " .. sh_quote(prelude .. "echo __CHILD__") .. " 2>&1; echo \"rc=$?\""))
	local output = handle:read("*a")
	handle:close()
	os.remove(path)
	return output
end

local function policy(status, extra)
	return "apply_system_network() { " .. (extra or "") .. " return " .. status .. "; }\n"
end

helpers.describe("network prelude status propagation", function()
	if not POSIX then return end

	helpers.it("starts the child after a successful policy and says nothing for a plain client", function()
		helpers.assert_eq(execute("prelude", policy(0)), "__CHILD__\nrc=0\n")
	end)

	helpers.it("stops a plain client with the policy's own status", function()
		helpers.assert_eq(execute("prelude", policy(3)), "rc=3\n")
		helpers.assert_eq(execute("prelude", policy(78)), "rc=78\n")
	end)

	helpers.it("announces acceptance before the opaque child", function()
		helpers.assert_eq(execute("opaque_prelude", policy(0)), ACCEPTED .. "__CHILD__\nrc=0\n")
	end)

	helpers.it("prints only the two closed refusal fact pairs", function()
		local function facts(provenance, resolution)
			return "OPAQUE_NETWORK_FAILURE_PROVENANCE=" .. provenance
				.. "; OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS=" .. resolution .. ";"
		end
		for _, provenance in ipairs({ "verified", "unavailable" }) do
			helpers.assert_eq(execute("opaque_prelude", policy(78, facts(provenance, "unavailable"))),
				REFUSED .. provenance .. ":unavailable\nrc=78\n")
		end
		helpers.assert_eq(execute("opaque_prelude", policy(78, facts("unknown", "unavailable"))), "rc=78\n")
		helpers.assert_eq(execute("opaque_prelude", policy(78, facts("verified", "selected"))), "rc=78\n")
		helpers.assert_eq(execute("opaque_prelude", policy(78)), "rc=78\n")
	end)

	helpers.it("prints no refusal frame for another failure status and keeps it", function()
		local extra = "OPAQUE_NETWORK_FAILURE_PROVENANCE=verified; OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS=unavailable;"
		helpers.assert_eq(execute("opaque_prelude", policy(2, extra)), "rc=2\n")
	end)

	helpers.it("labels the policy's information and error lines with the tag on stderr", function()
		local output = execute("prelude", policy(0, "log_info 'first line'; log_error 'second line';"), "MLX")
		helpers.assert_eq(output, "[MLX] first line\n[MLX] second line\n__CHILD__\nrc=0\n")
		local NetworkEnv = require("ai.engine.api.network_env")
		local prelude = assert(NetworkEnv.prelude("MLX"))
		helpers.assert_eq(select(2, prelude:gsub(">&2; }; ", "")), 2, "both log helpers write to stderr")
	end)

	helpers.it("does not start the child when the policy cannot be sourced", function()
		local NetworkEnv = require("ai.engine.api.network_env")
		local original = NetworkEnv.policy_path
		NetworkEnv.policy_path = function() return "/nonexistent/network-retry.sh" end
		local prelude = assert(NetworkEnv.prelude("TEST"))
		NetworkEnv.policy_path = original
		local handle = assert(io.popen("bash -c " .. sh_quote("apply_system_network() { :; }; " .. prelude
			.. "echo __CHILD__") .. " 2>/dev/null"))
		local output = handle:read("*a")
		handle:close()
		helpers.assert_eq(output, "")
	end)

	helpers.it("refuses a missing policy by name", function()
		local NetworkEnv = require("ai.engine.api.network_env")
		local original = NetworkEnv.policy_path
		NetworkEnv.policy_path = function() return nil end
		local prelude, why = NetworkEnv.prelude("TEST")
		NetworkEnv.policy_path = original
		helpers.assert_nil(prelude)
		helpers.assert_eq(why, "the shared network policy ai/engine/network-retry.sh is missing")
	end)
end)

helpers.describe("network prelude probe origins", function()
	helpers.it("accepts a plain https origin with or without its trailing slash", function()
		local NetworkEnv = require("ai.engine.api.network_env")
		for _, origin in ipairs({ "https://a-b.example", "https://a-b.example/" }) do
			local prelude = assert(NetworkEnv.prelude("TEST", { pac_probe_url = origin }))
			helpers.assert_true(prelude:find("OPAQUE_NETWORK_PAC_PROBE_URL='" .. origin .. "'; ", 1, true) ~= nil, prelude)
			helpers.assert_true(not prelude:find("PAC_PROBE_URLS", 1, true), prelude)
		end
	end)

	helpers.it("names why an origin is refused", function()
		local NetworkEnv = require("ai.engine.api.network_env")
		for _, bad in ipairs({ "https://", " https://a.example", "xhttps://a.example", "https://a.example//" }) do
			local prelude, why = NetworkEnv.prelude("TEST", { pac_probe_url = bad })
			helpers.assert_nil(prelude, bad)
			helpers.assert_eq(why, "the automatic-route origin is not a plain https origin", bad)
		end
		local prelude, why = NetworkEnv.prelude("TEST", { pac_probe_url = "https://a.example", pac_probe_client = "uv" })
		helpers.assert_nil(prelude)
		helpers.assert_eq(why, "the automatic-route origin is named twice")
	end)

	helpers.it("accepts an empty options table", function()
		local NetworkEnv = require("ai.engine.api.network_env")
		helpers.assert_eq(NetworkEnv.prelude("TEST", {}), NetworkEnv.prelude("TEST"))
	end)
end)

return true
