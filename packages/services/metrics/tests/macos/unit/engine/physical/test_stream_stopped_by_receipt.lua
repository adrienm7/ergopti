--- tests/unit/metrics/engine/physical/test_stream_stopped_by_receipt.lua

--- ==============================================================================
--- MODULE: A Stream Stopped By Its Own Acknowledgment
--- DESCRIPTION:
--- When writing the acknowledgment of a frame ends the stream, the next frame of
--- the same piece is still read and refused under its own cause. A maintainer who
--- reads another cause looks for a damaged frame that never was.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("metrics.engine.capture.physical_transport")

local FRAME_LIMIT = 8
local OPENED = { kind = "opened", incarnation = "i", lease = "7", coverage = "complete" }

helpers.describe("two frames of one piece", function()
	for name, finish in pairs({
		["a stop"] = function(world) world.transport.stop() end,
		["the end of the program"] = function(world) world.settle() end,
	}) do
		helpers.it("report the end that " .. name .. " during the first receipt brought", function()
			local world = { errors = {}, writes = 0 }
			world.transport = Transport.new({ frame_limit = FRAME_LIMIT,
				receiver = { stop = function() end, active = function() return true end, open = function() end,
					deliver = function() return "1" end },
				spawn = function(_, _, _, chunk)
					world.chunk = chunk
					return { start = function() return true end, terminate = function() return true end,
						onSettled = function(settle) world.settle = settle; return true end,
						set_input = function()
							world.writes = world.writes + 1
							if world.writes == 2 then finish(world) end
							return true
						end }
				end,
				decode = function(line) return line == "opened" and OPENED or { kind = "batch" } end,
				encode = function() return "receipt" end,
				on_error = function(text) world.errors[#world.errors + 1] = text end,
				on_settled = function() end })
			helpers.assert_true(world.transport.start("/fixture/capture", {}))
			world.chunk(nil, "opened\n")
			world.chunk(nil, "batch\nbatch\n")
			helpers.assert_eq({ world.writes, #world.errors }, { 2, 1 })
			helpers.assert_contains(world.errors[1], "Physical transport was revoked")
		end)
	end
end)
