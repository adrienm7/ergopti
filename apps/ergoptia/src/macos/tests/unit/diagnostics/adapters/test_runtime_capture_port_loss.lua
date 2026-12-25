--- tests/unit/diagnostics/adapters/test_runtime_capture_port_loss.lua

--- ==============================================================================
--- MODULE: Owned Runtime Capture Port Loss Lines (macOS)
--- DESCRIPTION:
--- A lost session with no observer logs only its refusal, a failing observer
--- is named, the port's lines carry its tag and its two arguments are checked.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "diagnostics.adapters.runtime_capture_port"
local PIN = { requirement = "req", batch_limit = 1, frame_limit = 1, history_capacity = 1 }

--- Runs body over a started port whose session refusal the case can raise.
local function started(body)
	local world = { errors = {}, tags = {}, shutdowns = 0 }
	helpers.with_stub_scope({ TARGET, "core.logger.engine.logger", "layouts.adapters.installed_physical_source" },
		function()
			local logger = helpers.make_logger_stub()
			logger.error = function(tag, format, ...)
				world.tags[#world.tags + 1] = tag
				world.errors[#world.errors + 1] = string.format(format, ...)
			end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["layouts.adapters.installed_physical_source"] = { STREAM_ROLE = "--role" }
			local port = require(TARGET).new({
				source = { available = function() return true end, launcher = function() return "/l" end,
					acquire = function() return true end, shutdown = function() world.shutdowns = world.shutdowns + 1 end,
					closed = function() return true end, spawn = function() end },
				history = { prepare_managed_metrics = function(_, on_refused)
					world.refuse = on_refused
					return { start = function() return true end, stop = function() end,
						retired = function() return true end, status = function() return {} end }
				end },
				timer = { after = function() return {}, true end, cancel = function() end },
			})
			helpers.assert_eq(port.start(PIN), true)
			body(port, world)
		end)
end

helpers.describe("runtime capture port: a lost session", function()
	helpers.it("logs only the refusal without an observer", function()
		started(function(_, world)
			world.refuse("gone")
			helpers.assert_eq(world.errors, { "The physical capture session was refused: gone." })
			helpers.assert_eq(world.tags, { "diagnostics.adapters.runtime_capture_port" })
		end)
	end)

	helpers.it("names an observer that fails", function()
		started(function(port, world)
			port.on_lost(function() error("deaf", 0) end)
			world.refuse("gone")
			helpers.assert_eq(world.errors[2], "The capture loss observer failed: deaf.")
		end)
	end)

	helpers.it("releases the native owner of a session already retired", function()
		started(function(port, world)
			helpers.assert_eq(port.stop(), true)
			helpers.assert_eq(world.shutdowns, 1)
		end)
	end)

	helpers.it("refuses an observer that is no function, in words", function()
		started(function(port)
			for _, case in ipairs({ { port.on_lost, "Invalid capture loss observer" },
				{ port.stop, "Invalid capture stop observer" } }) do
				local ok, err = pcall(case[1], "not a function")
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), case[2])
			end
		end)
	end)
end)
