--- tests/unit/platform/input/synthetic_input/batches/test_text_rollback.lua

--- ==============================================================================
--- MODULE: Synthetic Text Rollback
--- DESCRIPTION:
--- A text that cannot be built takes back its own keys and tags, and only those:
--- what the batch held before it is still typed, or still discarded, whole.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

-- A valid character, then a byte no UTF-8 text may hold.
local BROKEN = "a\xff"

--- Opens a batch holding two strokes and a refused text.
local function refused_text(world)
	local record = world.open("action")
	record.batch = world.input.begin_callback(record.tx)
	world.input.keyStroke(record.batch, {}, "x")
	world.input.keyStroke(record.batch, {}, "y")
	helpers.assert_eq(world.input.stats().records, 4)
	helpers.assert_eq((world.input.keyStrokes(record.batch, BROKEN)), false)
	helpers.assert_eq(world.input.stats().records, 4, "the refused text leaves no mark")
	return record
end

helpers.describe("synthetic input batches: a refused text", function()
	helpers.it("leaves the strokes before it, whole and in order", function()
		Batches.run(function(world)
			local record = refused_text(world)
			world.input.keyStroke(record.batch, {}, "z")
			local _, events = world.input.finish_callback(record.batch, true)
			local keys = {}
			for index, event in ipairs(events) do
				keys[index] = event.key
				helpers.assert_type(world.provenance_of(event).phase, "string", "every key keeps its mark")
			end
			helpers.assert_eq(keys, { "x", "x", "y", "y", "z", "z" })
			helpers.assert_eq(world.provenance_of(events[6]).ordinal, 3, "the refused text took no place")
		end)
	end)

	helpers.it("leaves every earlier mark to the batch that is discarded", function()
		Batches.run(function(world)
			local record = refused_text(world)
			helpers.assert_eq(world.input.discard_batch(record.batch), true)
			helpers.assert_eq(world.input.stats().records, 0, "no mark outlives the discarded batch")
		end)
	end)
end)

helpers.describe("synthetic input batches: a refused emission", function()
	helpers.it("cancels its transaction without reporting a second failure", function()
		Batches.run(function(world)
			local record = world.open("action")
			helpers.assert_eq(pcall(world.input.emit_key_stroke, {}, "a", 5, record.tx), false)
			world.settle()
			helpers.assert_eq(record.completions[1], "cancelled")
			helpers.assert_eq(#world.logged("error"), 0, "the caller already got the error")
		end)
	end)
end)
