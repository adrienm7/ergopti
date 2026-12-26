--- tests/unit/hotstrings/engine/injector/test_output_transaction_custody.lua

--- ==============================================================================
--- MODULE: Output Transaction Under Shared Custody
--- DESCRIPTION:
--- The real virtual-keyboard writer and its custody broker over a scripted
--- backend: a refused reservation, a transport retired under an open
--- transaction and a settlement the broker refuses never commit.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.engine.output_channel")

local DOWN = 1
local KEY_A = 30

helpers.describe("output transaction under custody (linux-output-transaction)", function()
	helpers.it("refuses to run while another transaction holds the output", function()
		World.with_custody({}, function(writer)
			local first = World.new_tx(writer)
			local second = World.new_tx(writer)
			helpers.assert_eq(second.error(), "output broker reservation refused")
			helpers.assert_eq(second.emit(KEY_A, DOWN), false)
			helpers.assert_eq(second.finish().ok, false)
			helpers.assert_true(first.finish().ok)
		end)
	end)

	-- A close the device never acknowledged leaves the channel open yet unusable.
	for _, closes in ipairs({ true, false }) do
		local state = closes and "closed" or "left unacknowledged"
		helpers.it("writes nothing to a transport " .. state .. " under it", function()
			World.with_custody({ close = closes }, function(writer, broker, keys)
				local tx = World.new_tx(writer)
				broker.retire()
				helpers.assert_eq(tx.channel().is_open(), false)
				helpers.assert_eq(tx.emit(KEY_A, DOWN), false)
				helpers.assert_eq(tx.error(), "uinput channel is not open")
				helpers.assert_eq(#keys, 0)
				helpers.assert_eq(tx.finish().ok, false)
			end)
		end)
	end

	helpers.it("does not commit when the broker refuses to settle", function()
		World.with_custody({ close = true }, function(writer, broker)
			local tx = World.new_tx(writer)
			broker.retire()
			helpers.assert_eq(tx.finish(), {
				ok = false, error = "output broker settlement refused", failed_phase = "finish", cleanup_ok = false,
			})
		end)
	end)
end)
