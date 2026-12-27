--- tests/unit/shortcuts/engine/sequences/test_sequences_adapter_roleless_keys.lua

--- ==============================================================================
--- MODULE: Sequence adapter, keys with no modifier role (macOS)
--- DESCRIPTION:
--- The flagsChanged tap also reports Caps Lock and fn. No shortcut sequence
--- knows them, so their edges cost the adapter nothing, not even a clock read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.sequences.sequences_adapter_world")

local CAPS_LOCK, FN = 57, 63

helpers.describe("sequence adapter: a key with no modifier role", function()
	helpers.it("(roleless) reads no clock on its edges", function()
		World.run("", function(w)
			local read = hs.timer.absoluteTime
			local reads = 0
			hs.timer.absoluteTime = function()
				reads = reads + 1
				return read()
			end
			for _, code in ipairs({ CAPS_LOCK, FN }) do
				w.flags(code, { [code == FN and "fn" or "capslock"] = true })
				w.flags(code, {})
			end
			hs.timer.absoluteTime = read
			helpers.assert_eq(reads, 0)
		end)
	end)
end)
