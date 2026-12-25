--- tests/unit/ai/engine/ollama/test_server_command_managed_refusals.lua

--- ==============================================================================
--- MODULE: Managed Ollama Server Command Inputs Tests
--- DESCRIPTION:
--- Drives the managed branch of ai/engine/ollama/server_command.lua with each
--- of its inputs missing in turn, and pins the sign-in relay arguments the
--- admitted command hands to managed_ollama_serve.py.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local Quote = require("core.text.engine.utils").shell_quote

local EXECUTABLE = "/fixture/managed/ollama"
local RECEIPT = "/Users/u/caches/refusal"

--- Runs a scenario over a fresh builder whose native owners all answer.
--- @param scenario function Receives (Builder, world).
local function with_managed(scenario)
	helpers.with_fresh_modules({ "ai.engine.ollama.server_command", "ai.engine.ollama.binary",
		"ai.engine.bootstrap.managed_native_python", "core.fs.adapters.file_system",
		"ai.engine.api.proxy_relay_receipt", "ai.engine.api.network_env" }, function()
		local world = { python = "/fixture/python3", script = true, receipt = RECEIPT,
			budgets = { admission = 17, idle = 23, retirement = 11 } }
		local NetworkEnv = require("ai.engine.api.network_env")
		local real_relay, real_origins = NetworkEnv.proxy_auth_relay, NetworkEnv.route_origins
		world.relay, world.origins = real_relay, real_origins
		package.loaded["ai.engine.api.network_env"] = {
			proxy_auth_relay = function() return world.relay() end,
			route_origins = function(client) return world.origins(client) end,
		}
		package.loaded["ai.engine.ollama.binary"] = { SOURCE_NATIVE_MANAGED = "native_managed",
			native_candidate = function() return EXECUTABLE, world.budgets end }
		package.loaded["ai.engine.bootstrap.managed_native_python"] = { resolve = function() return world.python end }
		package.loaded["core.fs.adapters.file_system"] = { exists = function() return world.script end,
			read_with_status = require("core.fs.adapters.file_system").read_with_status }
		package.loaded["ai.engine.api.proxy_relay_receipt"] = { path = function() return world.receipt end }
		world.real_relay, world.real_origins = real_relay, real_origins
		scenario(require("ai.engine.ollama.server_command"), world)
	end)
end

local function build(Builder, executable)
	return Builder.build(executable or EXECUTABLE, "/logs/x.log", 45678, "native_managed")
end

local RELAY_PREFIX = "the proxy sign-in relay inputs are unavailable ("

helpers.describe("Managed Ollama server command", function()
	helpers.it("hands the serve owner its receipt, registry authority and four relay deadlines", function()
		with_managed(function(Builder, world)
			local command, reason = build(Builder)
			helpers.assert_nil(reason)
			local authority = world.real_relay().authority(world.real_origins("ollama")[1])
			helpers.assert_contains(authority, "registry.ollama.ai")
			local tail = " --proxy-relay-receipt " .. Quote(RECEIPT) .. " --proxy-relay-authority " .. Quote(authority)
			for _, name in ipairs({ "dial", "handshake", "idle", "probe" }) do
				tail = tail .. " --proxy-relay-" .. name .. "-ms "
					.. string.format("%.0f", Timings.ms("adapters", "proxy_relay_" .. name .. "_timeout_ms"))
			end
			helpers.assert_eq(command, "exec '/fixture/python3' -IB "
				.. Quote(helpers.driver_root() .. "ai/engine/ollama/managed_ollama_serve.py")
				.. " --log-directory '/logs' --port 45678 --timeout 17 --idle-timeout 23 --retirement-timeout 11" .. tail)
		end)
	end)

	helpers.it("asks the registry origins of the Ollama client", function()
		with_managed(function(Builder, world)
			local asked
			world.origins = function(client) asked = client; return world.real_origins(client) end
			build(Builder)
			helpers.assert_eq(asked, "ollama")
		end)
	end)

	--- @param name string
	--- @param expected string
	--- @param arrange function
	local function refuses(name, expected, arrange, executable)
		helpers.it("builds nothing " .. name, function()
			with_managed(function(Builder, world)
				arrange(world)
				local command, reason = build(Builder, executable)
				helpers.assert_nil(command)
				helpers.assert_eq(reason, expected)
			end)
		end)
	end

	refuses("for an executable that is not the current candidate", "managed runtime selection is unavailable",
		function() end, "/fixture/other/ollama")
	refuses("without a Python interpreter", "managed native daemon admission is unavailable",
		function(world) world.python = nil end)
	refuses("without the serve owner script", "managed native daemon owner is unavailable",
		function(world) world.script = false end)
	refuses("without any budgets", "managed native budgets are unavailable",
		function(world) world.budgets = nil end)
	for _, key in ipairs({ "admission", "idle", "retirement" }) do
		refuses("without the " .. key .. " budget", "managed native budgets are unavailable",
			function(world) world.budgets[key] = nil end)
	end
	refuses("without a home for the sign-in receipt",
		RELAY_PREFIX .. "the proxy sign-in receipt has no home folder)",
		function(world) world.receipt = nil end)
	refuses("without the relay contract", RELAY_PREFIX .. "the relay contract is unreadable)",
		function(world) world.relay = function() return nil, "the relay contract is unreadable" end end)
	refuses("without the registry origins", RELAY_PREFIX .. "no origin for ollama)",
		function(world) world.origins = function() return nil, "no origin for ollama" end end)
	refuses("when the registry origin is not https", RELAY_PREFIX .. "the registry origin is not a plain https origin)",
		function(world) world.origins = function() return { "http://registry.ollama.ai" } end end)
end)
