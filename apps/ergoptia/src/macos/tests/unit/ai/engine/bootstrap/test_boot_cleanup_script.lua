--- tests/unit/ai/engine/bootstrap/test_boot_cleanup_script.lua

--- ==============================================================================
--- MODULE: MLX Boot Cleanup Script
--- DESCRIPTION:
--- Runs the shell script the cleanup hands to /bin/sh, with only the tools that
--- touch the machine (lsof, curl, ps, kill, sleep) replaced by shell functions
--- that print a modelled Mac. Whether a server is spared or killed is therefore
--- decided by the script itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

--- Captures the script built for one MLX API module.
--- @param api table|nil The API module; nil makes its load fail.
--- @return string script
local function script_for(api)
	local script
	local previous = package.preload["ai.engine.api.mlx"]
	if api == nil then package.preload["ai.engine.api.mlx"] = function() error("broken module") end end
	local ok, failure = xpcall(function()
		Fixture.with_module("ai.engine.bootstrap.boot_cleanup", {
			["ai.engine.api.mlx"] = api or false,
			["core.process.adapters.shell_runner"] = { spawn = function(_, arguments)
				script = arguments[2]
				return { start = function() return true end }
			end },
		}, function(cleanup) cleanup.run_selective_cleanup(function() end) end)
	end, debug.traceback)
	package.preload["ai.engine.api.mlx"] = previous
	if not ok then error(failure, 0) end
	return script
end

--- Quotes one text for sh.
local function quote(text) return "'" .. text:gsub("'", "'\\''") .. "'" end

--- Replaces one absolute tool path and proves that the script used it.
local function substitute(script, path, replacement)
	local parts, from, count = {}, 1, 0
	while true do
		local first, last = script:find(path, from, true)
		if not first then break end
		parts[#parts + 1] = script:sub(from, first - 1) .. replacement
		from, count = last + 1, count + 1
	end
	assert(count > 0, "the script no longer calls " .. path)
	return table.concat(parts) .. script:sub(from)
end

--- Runs the script over a modelled Mac.
--- @param mac table { listeners, models, processes, port_state }.
--- @return string output
local function run(mac)
	local script = script_for({ get_port = function() return 4567 end })
	for path, name in pairs({
		["/usr/sbin/lsof"] = "model_lsof", ["/usr/bin/curl"] = "model_curl",
		["/bin/ps"] = "model_ps", ["/bin/sleep"] = "model_sleep", ["/bin/kill"] = "/bin/echo KILL",
	}) do script = substitute(script, path, name) end
	local functions = table.concat({
		-- `-t` asks for the listening pids; without it lsof prints the port state.
		"model_lsof() { case \"$*\" in",
		"'-nP -iTCP:4567 -sTCP:LISTEN -t') printf '%s' " .. quote(mac.listeners or "") .. ";;",
		"'-nP -iTCP:4567') " .. (mac.port_state and "printf '%s\\n' " .. quote(mac.port_state) or "return 1") .. ";;",
		"*) echo \"unexpected lsof $*\";; esac; }",
		"model_curl() { case \"$*\" in *' http://127.0.0.1:4567/v1/models') printf '%s' " .. quote(mac.models or "") .. ";; esac; }",
		"model_ps() { printf '%s' " .. quote(mac.processes or "") .. "; }",
		"model_sleep() { echo \"SLEEP $1\"; }",
	}, "\n")
	local pipe = assert(io.popen("/bin/sh -c " .. quote(functions .. "\n" .. script), "r"))
	local output = pipe:read("a")
	helpers.assert_true(pipe:close(), "the cleanup script failed: " .. output)
	return output
end

local MODELS = '{"object":"list","data":[{"id": "org/model-4bit","object":"model"}]}\n'
local SERVERS = "  41 python3.11 python3.11 -m mlx_lm.server --port 4567\n"
	.. "  42 Python /opt/Python -m mlx_lm.server\n"
local STRANGERS = "  50 sh /bin/sh -c mlx_lm\n  51 python3 python3 other.py\n  52 ipython ipython mlx_lm\n"

helpers.describe("MLX boot cleanup script", function()
	helpers.it("spares the one listener that serves a model", function()
		local output = run({ listeners = "41\n", models = MODELS, processes = SERVERS, port_state = "python3 41 LISTEN" })
		helpers.assert_eq(output,
			"[BOOT] single healthy MLX server on :4567 (pid 41) serving 'org/model-4bit' — "
			.. "sparing it so start_server can adopt it (no cold restart).\n"
			.. "[BOOT-DIAG] port 4567 state:\npython3 41 LISTEN\n")
	end)

	helpers.it("counts one process that owns several sockets as one listener", function()
		local output = run({ listeners = "41\n41\n", models = MODELS, processes = SERVERS })
		helpers.assert_true(output:find("sparing it", 1, true) ~= nil, output)
	end)

	helpers.it("kills only the MLX Python processes when two servers share the port", function()
		local output = run({ listeners = "41\n42\n", models = MODELS, processes = STRANGERS .. SERVERS })
		helpers.assert_eq(output,
			"[BOOT] no single healthy server on :4567 (listeners=2, model_id='org/model-4bit') — "
			.. "terminating leftover MLX Python process(es): 41\n42\nKILL -9 41 42\nSLEEP 0.3\n"
			.. "[BOOT-DIAG] port 4567 state:\n  (port 4567 is FREE)\n")
	end)

	helpers.it("kills a lone listener that serves no model", function()
		local output = run({ listeners = "41\n", models = '{"data":[]}', processes = SERVERS })
		helpers.assert_true(output:find("(listeners=1, model_id='')", 1, true) ~= nil, output)
		helpers.assert_true(output:find("KILL -9 41 42", 1, true) ~= nil, output)
	end)

	helpers.it("kills nothing on a clean port", function()
		helpers.assert_eq(run({ processes = STRANGERS }),
			"[BOOT] no MLX Python processes and no server on :4567 — clean slate.\n"
			.. "[BOOT-DIAG] port 4567 state:\n  (port 4567 is FREE)\n")
	end)
end)

helpers.describe("MLX boot cleanup port", function()
	--- The port the script inspects.
	local function port(api) return script_for(api):match("%-iTCP:(%S+)") end

	helpers.it("prefers the resolved port, then the canonical default", function()
		helpers.assert_eq(port({ get_port = function() return 4001 end, DEFAULT_PORT = 4002 }), "4001")
		helpers.assert_eq(port({ get_port = function() return nil end, DEFAULT_PORT = 4002 }), "4002")
		helpers.assert_eq(port({ get_port = 4001, DEFAULT_PORT = 4002 }), "4002")
	end)

	helpers.it("falls back to the port of the shared server data when the API cannot load", function()
		local file = assert(io.open(helpers.shared("ai/data/mlx_server.json"), "r"))
		local canonical = file:read("a"):match('"[%w_]*port"%s*:%s*(%d+)')
		file:close()
		helpers.assert_not_nil(canonical)
		helpers.assert_eq(port(nil), canonical)
		helpers.assert_eq(port({}), canonical)
	end)
end)
