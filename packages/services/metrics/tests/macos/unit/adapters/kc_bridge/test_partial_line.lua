--- tests/unit/metrics/adapters/kc_bridge/test_partial_line.lua

--- ==============================================================================
--- MODULE: Karabiner Ledger Partial Line
--- DESCRIPTION:
--- A drain can run while the appending shell command has written only part of a
--- line. The press must be counted once, when its line is complete.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")
local refusals = require("tests.support.kc_bridge_refusals")

helpers.describe("KC ledger partial line", function()
	helpers.it("counts a line written in two parts once, under its full name", function()
		fixture.with_context(function(ctx)
			local bridge = ctx.load()
			local presses = {}
			assert(bridge.init({}, { log_karabiner_press = function(kc) presses[#presses + 1] = kc end },
				{}, {}, function() return true end) == true)
			local function write(text)
				local handle = assert(io.open(ctx.root .. "/metrics/karabiner_kc.log", "a"))
				assert(handle:write(text))
				assert(handle:close())
				ctx.watcher_callback()
			end
			write("left_com")
			write("mand\n")
			helpers.assert_eq(presses, { 55 })
		end)
	end)

	helpers.it("counts a line that is still being written when the drain passes it once, under its full name", function()
		fixture.with_context(function(ctx)
			local bridge = ctx.load()
			local presses = {}
			assert(bridge.init({}, { log_karabiner_press = function(kc) presses[#presses + 1] = kc end },
				{}, {}, function() return true end) == true)
			ctx.append("a")
			local path = ctx.root .. "/metrics/karabiner_kc.log"
			local function write(text)
				local handle = assert(io.open(path, "a"))
				assert(handle:write(text))
				assert(handle:close())
			end
			--- The ledger, which grows as soon as its size was read.
			local function growing(real, name)
				local file = real(name, "r")
				return { seek = function(_, from, offset)
					local position = file:seek(from, offset)
					if from == "end" then write("left_com") end
					return position
				end, read = function(_, ...) return file:read(...) end, lines = function() return file:lines() end,
					close = function() return file:close() end }
			end
			refusals.with_open("r", growing, ctx.watcher_callback)
			helpers.assert_eq(presses, { 0 })
			write("mand\n")
			ctx.watcher_callback()
			helpers.assert_eq(presses, { 0, 55 })
		end)
	end)
end)
