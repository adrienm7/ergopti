--- tests/unit/ai/engine/mlx/server/test_mlx_absent_owner_reports.lua

--- ==============================================================================
--- MODULE: MLX controller — an owner without the function it must answer with
--- DESCRIPTION:
--- A missing lifecycle function reads as an explicit refusal in the report: the
--- debt it names is "false", not a traceback from calling nothing. Also pins the
--- release of the shared registry file read at load.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

local with_routes = Steps.with_routes

helpers.describe("MLX missing lifecycle functions", function()
	local cases = {
		{ name = "warmup POST cancellation", report = "retained exact HTTP debt: false.", run = function(world, api)
			world.warmup_client.cancel = nil
			api.stop_warmup()
		end },
		{ name = "discovery stop", report = "retained exact cleanup debt: false.", run = function(_, api, double)
			double.stop = nil
			api.stop_warmup()
		end },
		{ name = "discovery reset", report = "predecessor debt (discovery=false,", run = function(_, api, double)
			double.reset = nil
			api.reset_endpoints()
		end },
		{ name = "discovery reopening", report = "could not reopen discovery admission: false.",
			run = function(_, api, double)
				double.resume = nil
				api.reset_endpoints()
			end },
		{ name = "resume admission", report = "retained discovery cleanup debt: false.", run = function(_, api, double)
			api.pause_warmup()
			double.resume = nil
			api.resume_warmup()
		end },
		{ name = "paused resume stop", report = "while exact cleanup remains pending: false.",
			run = function(world, api, double)
				Steps.pause_active(world, api)
				double.stop = nil
				api.resume_warmup()
			end },
	}
	for _, case in ipairs(cases) do
		helpers.it("reports a refusal for a missing " .. case.name, function()
			with_routes(function(world, api, double)
				case.run(world, api, double)
				helpers.assert_eq(world.logged("error", case.report), 1)
			end)
		end)
	end
end)

helpers.describe("MLX shared registry", function()
	helpers.it("closes the file it read its address from", function()
		local opened, closed = 0, 0
		local real_open = io.open
		local ok, detail = pcall(World.run, {
			registry = '{"port":3461}',
			on_world = function()
				io.open = function(path, mode)
					local file, err = real_open(path, mode)
					if not file or mode ~= "r" then return file, err end
					opened = opened + 1
					return {
						read = function(_, format) return file:read(format) end,
						close = function() closed = closed + 1; return file:close() end,
					}
				end
			end,
		}, function(_, api)
			io.open = real_open
			helpers.assert_eq(api.get_port(), 3461)
		end)
		io.open = real_open
		if not ok then error(detail, 0) end
		helpers.assert_true(opened > 0, "the registry was read")
		helpers.assert_eq(closed, opened)
	end)
end)

return true
