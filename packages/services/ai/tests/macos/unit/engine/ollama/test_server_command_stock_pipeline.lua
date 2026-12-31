--- tests/unit/ai/engine/ollama/test_server_command_stock_pipeline.lua

--- ==============================================================================
--- MODULE: Ollama Stock Server Pipeline Tests
--- DESCRIPTION:
--- Runs the command ai/engine/ollama/server_command.lua builds, in bash, over a
--- fake Ollama executable: the bind address it receives, the relay deadlines
--- the launcher function reads, the daily log lines, and the refusal inputs
--- that build no command at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local Quote = require("core.text.engine.utils").shell_quote
local AppDirs = require("core.fs._generated.app_dirs")

--- Runs a scenario over a fresh builder with a stand-in network prelude. The
--- prelude defines the one shell function the real one provides to the launch
--- and records the variables it reads.
--- @param scenario function Receives (Builder, world).
local function with_builder(scenario)
	helpers.with_fresh_modules({ "ai.engine.ollama.server_command", "ai.engine.api.network_env",
		"ai.engine.api.proxy_relay_receipt" }, function()
		local world = { prelude_calls = {}, directory = os.tmpname() }
		assert(os.remove(world.directory))
		assert(os.execute("/bin/mkdir -p " .. Quote(world.directory)))
		world.variables = world.directory .. "/variables"
		package.loaded["ai.engine.api.network_env"] = { prelude = function(tag, options)
			world.prelude_calls[#world.prelude_calls + 1] = { tag = tag, options = options }
			if world.prelude_error then return nil, world.prelude_error end
			return "run_with_proxy_sign_in_relay() { printf '%s|' \"$ERGOPTI_PROXY_RELAY_REFUSAL_FILE\" "
				.. "\"$ERGOPTI_PROXY_RELAY_DIAL_MS\" \"$ERGOPTI_PROXY_RELAY_HANDSHAKE_MS\" "
				.. "\"$ERGOPTI_PROXY_RELAY_IDLE_MS\" > " .. Quote(world.variables) .. "; \"$@\"; }; "
		end }
		package.loaded["ai.engine.api.proxy_relay_receipt"] = { path = function() return world.receipt end }
		world.receipt = "/Users/O'Brien/caches/refusal"
		local ok, err = xpcall(function()
			scenario(require("ai.engine.ollama.server_command"), world)
		end, debug.traceback)
		os.execute("/bin/rm -rf " .. Quote(world.directory))
		if not ok then error(err, 0) end
	end)
end

--- @return string|nil text
local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- Writes an executable fake Ollama under a path that needs quoting.
local function fake_ollama(world)
	local path = world.directory .. "/it's an ollama"
	local file = assert(io.open(path, "wb"))
	file:write("#!/bin/bash\nprintf 'bind=%s args=%s\\n' \"$OLLAMA_HOST\" \"$*\"\n",
		"printf 'from stderr\\n' >&2\nprintf 'last words'\n")
	file:close()
	assert(os.execute("/bin/chmod +x " .. Quote(path)))
	return path
end

--- Runs a built command and returns its exit status.
local function run(world, command)
	local script = world.directory .. "/launch.sh"
	local file = assert(io.open(script, "wb"))
	file:write(command)
	file:close()
	local _, _, status = os.execute("/bin/bash " .. Quote(script) .. " 2>" .. Quote(world.directory .. "/stderr"))
	return status
end

--- Reads the dated log the run may have written on either side of midnight.
local function daily_log(directory, before)
	local text = ""
	for _, date in ipairs({ before, os.date("%Y-%m-%d") }) do
		local found = read(directory .. "/" .. AppDirs.files.unified_prefix .. date .. AppDirs.files.extension)
		if found and not text:find(found, 1, true) then text = text .. found end
	end
	return text
end

helpers.describe("Ollama stock server pipeline", function()
	helpers.it("serves on the loopback port and appends every line to today's log", function()
		with_builder(function(Builder, world)
			local date = os.date("%Y-%m-%d")
			local command, reason = Builder.build(fake_ollama(world), world.directory .. "/launch-day.log", "45678")
			helpers.assert_nil(reason)
			helpers.assert_eq(run(world, command), 0)
			local lines = {}
			for line in daily_log(world.directory, date):gmatch("[^\n]+") do
				helpers.assert_true(line:match("^%d%d:%d%d:%d%d %[OLLAMA%-SERVER%] ") ~= nil, line)
				lines[#lines + 1] = line:gsub("^%S+ %S+ ", "")
			end
			table.sort(lines)
			helpers.assert_eq(lines, { "bind=127.0.0.1:45678 args=serve", "from stderr", "last words" })
			helpers.assert_nil(read(world.directory .. "/launch-day.log"), "the launch-day name is not written")
		end)
	end)

	helpers.it("hands the launcher function the receipt and the three relay deadlines", function()
		with_builder(function(Builder, world)
			local command = Builder.build(fake_ollama(world), world.directory .. "/x.log", 45678)
			run(world, command)
			local function ms(name) return string.format("%.0f", Timings.ms("adapters", name)) end
			helpers.assert_eq(read(world.variables), table.concat({ world.receipt,
				ms("proxy_relay_dial_timeout_ms"), ms("proxy_relay_handshake_timeout_ms"),
				ms("proxy_relay_idle_timeout_ms") }, "|") .. "|")
		end)
	end)

	helpers.it("starts with an empty receipt variable when there is no home folder", function()
		with_builder(function(Builder, world)
			world.receipt = nil
			local command = Builder.build(fake_ollama(world), world.directory .. "/x.log", 45678)
			helpers.assert_eq(run(world, command), 0)
			helpers.assert_eq(read(world.variables):sub(1, 1), "|")
		end)
	end)

	helpers.it("fails loudly when the log cannot be appended", function()
		with_builder(function(Builder, world)
			local command = Builder.build(fake_ollama(world), world.directory .. "/missing/x.log", 45678)
			helpers.assert_eq(run(world, command), 1)
			helpers.assert_contains(read(world.directory .. "/stderr"), "Ollama log append failed.")
		end)
	end)

	helpers.it("asks for the server's network prelude with the Ollama probe client", function()
		with_builder(function(Builder, world)
			Builder.build("/opt/ollama", "/logs/x.log", 45678)
			helpers.assert_eq(#world.prelude_calls, 1)
			helpers.assert_eq(world.prelude_calls[1].tag, "OLLAMA-SERVER")
			helpers.assert_eq(world.prelude_calls[1].options, { pac_probe_client = "ollama" })
		end)
	end)

	helpers.it("builds nothing when the network prelude cannot be prepared", function()
		with_builder(function(Builder, world)
			world.prelude_error = "no route inventory"
			local command, reason = Builder.build("/opt/ollama", "/logs/x.log", 45678)
			helpers.assert_nil(command)
			helpers.assert_eq(reason, "no route inventory")
		end)
	end)
end)

helpers.describe("Ollama server command inputs", function()
	for _, port in ipairs({ 1024, 65535, "11435" }) do
		helpers.it("accepts port " .. tostring(port), function()
			with_builder(function(Builder)
				local command = Builder.build("/opt/ollama", "/logs/x.log", port)
				helpers.assert_contains(command, "OLLAMA_HOST='127.0.0.1:" .. tostring(port) .. "'")
			end)
		end)
	end

	for _, case in ipairs({
		{ "a port below the range", "/opt/ollama", "/logs/x.log", 1023, "Ollama port is outside the supported range" },
		{ "a port above the range", "/opt/ollama", "/logs/x.log", 65536, "Ollama port is outside the supported range" },
		{ "a fractional port", "/opt/ollama", "/logs/x.log", 1024.5, "Ollama port is outside the supported range" },
		{ "no port", "/opt/ollama", "/logs/x.log", nil, "Ollama port is outside the supported range" },
		{ "no executable", nil, "/logs/x.log", 45678, "Ollama executable path is absent" },
		{ "an empty executable", "", "/logs/x.log", 45678, "Ollama executable path is absent" },
		{ "no log path", "/opt/ollama", nil, 45678, "unified log path is absent" },
		{ "an empty log path", "/opt/ollama", "", 45678, "unified log path is absent" },
		{ "a bare log name", "/opt/ollama", "x.log", 45678, "unified log path has no POSIX parent directory" },
		{ "a log at the root", "/opt/ollama", "/x.log", 45678, "unified log path has no POSIX parent directory" },
	}) do
		helpers.it("builds nothing from " .. case[1], function()
			with_builder(function(Builder, world)
				local command, reason = Builder.build(case[2], case[3], case[4])
				helpers.assert_nil(command)
				helpers.assert_eq(reason, case[5])
				helpers.assert_eq(#world.prelude_calls, 0)
			end)
		end)
	end
end)
