--- tests/unit/ai/adapters/test_managed_ollama_daemon_receipt_ports.lua

--- ==============================================================================
--- MODULE: Managed Daemon Receipt Ports And Split Chunks
--- DESCRIPTION:
--- The predicates handed to the shared receipt answer only for the original
--- task and never raise for a task that lacks them, and a stderr line cut into
--- any pieces is still read whole.
--- ==============================================================================

local helpers = require("tests.helpers")

local SCOPE = { "ai.adapters.managed_ollama_daemon", "core.process.adapters.shell_runner",
	"core.lifecycle.engine.core.managed_ollama_daemon_lifecycle",
	"core.lifecycle.engine.core.managed_ollama_daemon_receipt", "core.logger.engine.logger" }

--- Loads the binding over a recording receipt, logger and process runner.
--- @param body function fn(daemon, world)
local function with_binding(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { lines = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn" }) do
			logger[level] = function(channel, format, ...)
				world.lines[#world.lines + 1] = channel .. " " .. string.format(format, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.lifecycle.engine.core.managed_ollama_daemon_receipt"] = {
			new = function(_, _, ports) world.ports = ports; return ports end,
		}
		package.loaded["core.lifecycle.engine.core.managed_ollama_daemon_lifecycle"] = {
			new = function() return { complete = function() end, feed = function() end } end,
		}
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, _, done, chunk)
			world.done, world.chunk = done, chunk
			return { start = print, terminate = print, isSettled = print, wasStartAttempted = print, onSettled = print }
		end }
		package.loaded["ai.adapters.managed_ollama_daemon"] = nil
		body(require("ai.adapters.managed_ollama_daemon"), world)
	end)
end

helpers.describe("managed daemon receipt ports", function()
	helpers.it("answers for the original task only", function()
		with_binding(function(daemon, world)
			local task = { isSettled = function() return false end, wasStartAttempted = function() return true end }
			daemon.new(task, "nonce")
			helpers.assert_eq({ world.ports.is_settled(task), world.ports.was_start_attempted(task) }, { false, true })
			helpers.assert_nil(world.ports.is_settled({}))
			helpers.assert_nil(world.ports.was_start_attempted({}))
		end)
	end)

	helpers.it("offers no answer for a member that is no function", function()
		with_binding(function(daemon, world)
			local task = { isSettled = "yes", wasStartAttempted = "yes" }
			daemon.new(task, "nonce")
			helpers.assert_nil(world.ports.is_settled(task))
			helpers.assert_nil(world.ports.was_start_attempted)
		end)
	end)

	helpers.it("survives a task whose members cannot be read", function()
		with_binding(function(daemon, world)
			local task = setmetatable({}, { __index = function() error("revoked") end })
			daemon.new(task, "nonce")
			helpers.assert_nil(world.ports.is_settled(task))
			helpers.assert_nil(world.ports.was_start_attempted)
		end)
	end)
end)

helpers.describe("managed daemon stderr cut into pieces", function()
	helpers.it("reads a relay line and a refusal line whole, on its own channel", function()
		with_binding(function(daemon, world)
			daemon.prepare("exec serve", "nonce", {})
			for _, piece in ipairs({ "Managed Ollama proxy sign-in relay: ", "mutated", ".\n",
				"Managed Ollama daemon admission refused: ", "mutated", "." }) do
				world.chunk(nil, "", piece)
			end
			world.done(1, "", "")
			helpers.assert_eq(world.lines, {
				"managed_ollama_daemon Managed Ollama proxy sign-in relay: mutated.",
				"managed_ollama_daemon Managed Ollama daemon exited (status=1): "
					.. "Managed Ollama daemon admission refused: mutated.",
			})
		end)
	end)
end)

return true
