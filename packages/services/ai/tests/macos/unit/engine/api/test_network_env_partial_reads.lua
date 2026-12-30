--- tests/unit/ai/engine/api/test_network_env_partial_reads.lua

--- ==============================================================================
--- MODULE: Network Environment — Partial Reads And A Working Receiver
--- DESCRIPTION:
--- Bytes that come with a failed read status are not trusted, and a receiver
--- whose worker resolves is admitted by the probe the child runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.api.network_env_world")

--- Answers every read of one data file with a whole text and a failed status.
local function fail_status_of(name)
	local files = require("core.fs.adapters.file_system")
	local read = files.read_with_status
	files.read_with_status = function(path, report)
		local bytes = read(path, report)
		if path:sub(-#name) == name then return bytes, "error" end
		return bytes, "ok"
	end
end

--- Writes one temporary file.
local function temporary(text, suffix)
	local path = os.tmpname() .. (suffix or "")
	local file = assert(io.open(path, "w"))
	file:write(text)
	file:close()
	return path
end

helpers.describe("data read with a failed status", function()
	helpers.it("is refused although bytes came with it", function()
		for name, reason in pairs({
			["route_origins.json"] = "the shared route inventory is unreadable",
			["proxy_auth_relay.json"] = "the relay contract is unreadable",
		}) do
			World.with({}, function(env)
				fail_status_of(name)
				local call = name == "route_origins.json" and env.route_lookup_budget_seconds or env.proxy_auth_relay
				local value, why = call()
				helpers.assert_nil(value)
				helpers.assert_eq(why, reason)
			end)
		end
	end)
end)

helpers.describe("shared data that cannot be opened", function()
	helpers.it("is refused by name, without an error line of the reader", function()
		World.with({ ["route_origins.json"] = false, ["proxy_auth_relay.json"] = false }, function(env, world)
			helpers.assert_eq({ env.route_lookup_budget_seconds() }, { nil, "the shared route inventory is unreadable" })
			helpers.assert_eq({ env.proxy_auth_relay() }, { nil, "the relay contract is unreadable" })
			helpers.assert_eq(world.unowned_refusals, 0, "the caller names the refusal, so the reader must not log it too")
		end)
	end)
end)

helpers.describe("a receiver whose worker resolves", function()
	helpers.it("is admitted by the probe the child runs", function()
		World.with({}, function(env)
			local stub = temporary("def _resolve_worker():\n    pass\n", ".py")
			-- Loads the stub in place of the bundled receiver, whatever path is asked
			local python = temporary("#!/bin/sh\nexec python3 \"$1\" \"$2\" '" .. stub .. "'\n")
			os.execute("/bin/chmod +x '" .. python .. "'")
			local script = temporary("PYTHON_BIN='" .. python .. "'\n" .. assert(env.managed_http_prelude("t")) .. "exit 0\n")
			local _, _, status = os.execute("/bin/bash '" .. script .. "' >/dev/null 2>&1")
			for _, path in ipairs({ stub, python, script }) do os.remove(path) end
			helpers.assert_eq(status, 0)
		end)
	end)
end)

return true
