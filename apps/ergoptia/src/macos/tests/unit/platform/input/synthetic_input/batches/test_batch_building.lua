--- tests/unit/platform/input/synthetic_input/batches/test_batch_building.lua

--- ==============================================================================
--- MODULE: Synthetic Batch Construction
--- DESCRIPTION:
--- Builds, discards and returns batches through the public surface. A misused call
--- names itself and its broken rule, and a batch that could not be built whole
--- leaves no event, no mark and no action behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local API = "adapters.synthetic_input."
local MALFORMED_TEXT = "ab\xff"


--- Runs a world whose native key events are shaped before the adapter sees them.
--- @param shape function function(event, index).
--- @param callback function function(world).
local function with_keys(shape, callback)
	Batches.run(callback, nil, function(fixture)
		Batches.shape_constructor(fixture.eventtap.event, "newKeyEvent", shape)
	end)
end


helpers.describe("synthetic input batches: adding keys", function()
	helpers.it("explains every misuse of a key batch", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			for _, name in ipairs({ "keyStroke", "loopbackKeyStroke" }) do
				local batch = input.begin_batch(record.tx)
				Batches.assert_refused(API .. name .. ": modifiers must be a table", name .. " without modifiers",
					input[name], batch, nil, "a")
				for _, key in ipairs({ true, {} }) do
					Batches.assert_refused(API .. name .. ": key must be a string or number", name .. " with a malformed key",
						input[name], batch, {}, key)
				end
				Batches.assert_refused(API .. name .. ": key must be a string or number", name .. " without a key",
					input[name], batch, {}, nil)
				helpers.assert_eq(#batch.events, 0, "a refused key must add nothing")
				input.discard_batch(batch)
				Batches.assert_refused(API .. name .. ": batch is not writable", name .. " on an ended batch",
					input[name], batch, {}, "a")
			end
			local text = input.begin_batch(record.tx)
			Batches.assert_refused(API .. "keyStrokes: value must be a string", "text that is a number",
				input.keyStrokes, text, 12)
			input.discard_batch(text)
			Batches.assert_refused(API .. "keyStrokes: batch is not writable", "text on an ended batch",
				input.keyStrokes, text, "a")
			local replacement = input.begin_batch(world.open("replacement").tx)
			Batches.assert_refused(API .. "loopbackKeyStroke: loopback requires an action transaction",
				"a loopback in a replacement", input.loopbackKeyStroke, replacement, {}, "f16")
		end)
	end)

	helpers.it("builds one press and one release, by name or by key code", function()
		Batches.run(function(world)
			local input = world.input
			local batch = input.begin_batch(world.open().tx)
			helpers.assert_eq(input.keyStroke(batch, { "cmd" }, "v"), true, "a named key is accepted")
			helpers.assert_eq(input.keyStroke(batch, {}, 36), true, "a key code is accepted")
			local seen = {}
			for index, event in ipairs(batch.events) do
				local mark = world.provenance_of(event)
				seen[index] = table.concat({ tostring(event.key), tostring(event.isDown), mark.phase, mark.ordinal,
					tostring(mark.loopback), tostring(mark.selftest) }, "/")
			end
			helpers.assert_eq(table.concat(seen, " "),
				"v/true/down/1/false/false v/false/up/1/false/false 36/true/down/2/false/false 36/false/up/2/false/false",
				"each key is a press then a release that share one ordinal")
			helpers.assert_eq(batch.events[1].modifiers[1], "cmd", "the modifiers travel with the key")
			helpers.assert_nil(batch.events[1].unicode, "a key carries no text")
		end)
	end)

	helpers.it("marks a loopback, which is no action of its own", function()
		Batches.run(function(world)
			local input = world.input
			local batch = input.begin_callback(world.open().tx)
			helpers.assert_eq(input.loopbackKeyStroke(batch, {}, "f16"), true, "a loopback is accepted by name")
			helpers.assert_eq(input.loopbackKeyStroke(batch, {}, 106), true, "a loopback is accepted by key code")
			for _, event in ipairs(batch.events) do
				helpers.assert_eq(world.provenance_of(event).loopback, true, "both phases must be marked")
			end
			helpers.assert_nil(batch.events[1].unicode, "a loopback carries no text")
			input.finish_callback(batch)
			helpers.assert_eq(input.stats().action_handoffs, 0, "a loopback alone announces no action")
			local mixed = input.begin_callback(world.open().tx)
			input.keyStroke(mixed, {}, "a")
			input.loopbackKeyStroke(mixed, {}, "f16")
			input.finish_callback(mixed)
			helpers.assert_eq(input.stats().action_handoffs, 1, "the key beside a loopback is an action")
		end)
	end)
end)


helpers.describe("synthetic input batches: native key events that fail or only probe", function()
	helpers.it("leaves nothing behind when the marks of a key cannot be written", function()
		for refused_index = 1, 2 do
			with_keys(function(event, index)
				if index == refused_index then
					event.setProperty = function() error("mark refused", 0) end
				end
			end, function(world)
				local input = world.input
				local batch = input.begin_batch(world.open().tx)
				Batches.assert_refused("cannot tag key pair - mark refused", "a key without marks", input.keyStroke, batch, {}, "a")
				helpers.assert_eq(#batch.events, 0, "no phase of the refused key may stay")
				helpers.assert_eq(input.stats().records, 0, "no mark of the refused key may stay")
				input.keyStroke(batch, {}, "b")
				helpers.assert_eq(world.provenance_of(batch.events[1]).ordinal, 1, "the refused key must use no ordinal")
			end)
		end
	end)

	helpers.it("reads a key translation without keeping the probe", function()
		with_keys(function(event)
			event.rawFlags = function(self, flags) self.flags = flags; return self end
			event.getCharacters = function(self, clean)
				return table.concat({ self.key, tostring(self.isDown), self.flags, tostring(clean), #self.modifiers }, "/")
			end
		end, function(world)
			helpers.assert_eq(world.input.keyboard_characters(12, 131072), "12/true/131072/false/0",
				"the probe is a press of that key under exactly those flags")
			helpers.assert_eq(world.input.stats().records, 0, "a probe is no output")
			helpers.assert_eq(world.fixture.post_count, 0, "a probe is never posted")
		end)
		Batches.run(function(world)
			Batches.assert_refused("keyboard translation probe construction failed", "a probe Quartz refuses",
				world.input.keyboard_characters, 12, 0)
		end, { new_key_event_nil_at = 1 })
	end)
end)


helpers.describe("synthetic input batches: adding text", function()
	helpers.it("types each character of the text on its own", function()
		Batches.run(function(world)
			local batch = world.input.begin_batch(world.open().tx)
			helpers.assert_eq(world.input.keyStrokes(batch, "aé€"), true, "text is accepted")
			local typed = {}
			for index = 1, #batch.events, 2 do typed[#typed + 1] = batch.events[index].unicode end
			helpers.assert_eq(table.concat(typed, "|"), "a|é|€", "every character is one key")
			helpers.assert_eq(#world.fixture.logs, 0, "ordinary text needs no diagnostic")
			world.settle()
			helpers.assert_eq(#world.fixture.logs, 0, "ordinary text needs no late diagnostic")
		end)
	end)

	helpers.it("tells when a held key moves the text to another carrier", function()
		Batches.run(function(world)
			require("platform.input.unicode_carrier").note_physical_key("down", 0)
			local batch = world.input.begin_batch(world.open().tx)
			world.input.keyStrokes(batch, "aé")
			helpers.assert_true(batch.events[1].key ~= 0, "the text must leave the held key")
			world.settle()
			world.assert_one_line("debug", "3 byte", "the move is reported with the size of the text only")
		end)
	end)

	helpers.it("takes back every character of a text it cannot finish", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local batch = input.begin_callback(record.tx)
			local accepted, detail = input.keyStrokes(batch, MALFORMED_TEXT)
			helpers.assert_eq(accepted, false, "malformed text must be refused")
			helpers.assert_contains(tostring(detail), "invalid UTF-8 code", "the caller must read the cause")
			helpers.assert_eq(#batch.events, 0, "no character may stay")
			helpers.assert_eq(input.stats().records, 0, "no mark may stay")
			input.finish_callback(batch, true)
			helpers.assert_eq(input.stats().action_handoffs, 0, "a refused text is no action")
			world.settle()
			world.assert_one_line("error", "invalid UTF-8 code", "the refusal is reported with its cause")
		end)
	end)

	helpers.it("keeps what the batch held before the refused text", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local collector = input.enter_callback()
			input.with_transaction(record.tx, function()
				input.emit_key_stroke({}, "k", 0)
				local batch = collector.batches[1]
				input.keyStrokes(batch, MALFORMED_TEXT)
				input.keyStroke(batch, {}, "l")
			end)
			input.seal(record.tx)
			helpers.assert_eq(input.stats().records, 4, "only the marks of the two keys may stay")
			local _, events = input.leave_callback()
			local typed = {}
			for _, event in ipairs(events) do typed[#typed + 1] = event.key .. world.provenance_of(event).ordinal end
			helpers.assert_eq(table.concat(typed, " "), "k1 k1 l2 l2", "the keys around the text keep their order and number")
			helpers.assert_eq(input.stats().action_handoffs, 1, "the keys around it are still an action")
			world.settle()
			helpers.assert_eq(record.completions[1], "complete", "the transaction still completes")
		end)
	end)
end)


helpers.describe("synthetic input batches: ending a batch by hand", function()
	helpers.it("discards one batch without touching its transaction", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local batch = input.begin_batch(record.tx)
			input.keyStroke(batch, {}, "a")
			helpers.assert_eq(input.discard_batch(batch), true, "a batch under construction can be discarded")
			helpers.assert_eq(input.discard_batch(batch), false, "it is discarded once")
			helpers.assert_eq(input.stats().records, 0, "its marks must be forgotten")
			local sibling = input.begin_batch(record.tx)
			input.keyStroke(sibling, {}, "b")
			input.dispatch(sibling)
			helpers.assert_eq(input.discard_batch(sibling), false, "a queued batch can no longer be discarded")
			input.seal(record.tx)
			world.settle()
			helpers.assert_eq(table.concat(record.dispatches, ","), "cancelled,dispatched", "only the discarded batch ends cancelled")
			helpers.assert_eq(record.completions[1], "complete", "the transaction still completes")
		end)
	end)

	helpers.it("explains every misuse of a callback return", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local rule = API .. "finish_callback: "
			Batches.assert_refused(rule .. "batch is not standalone callback output", "a deferred batch",
				input.finish_callback, input.begin_batch(record.tx), true)
			local collector = input.enter_callback()
			input.emit_key_stroke({}, "a", 0, record.tx)
			Batches.assert_refused(rule .. "batch is not standalone callback output", "a collected batch",
				input.finish_callback, collector.batches[1], true)
			input.leave_callback(true)
			local batch = input.begin_callback(record.tx)
			Batches.assert_refused(rule .. "consume must be boolean", "a textual decision", input.finish_callback, batch, "yes")
			input.finish_callback(batch, false)
			Batches.assert_refused(rule .. "batch already finished", "a second return", input.finish_callback, batch, false)
		end)
	end)

	helpers.it("consumes the original event only when output replaces it, unless told otherwise", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			for _, case in ipairs({ { false, nil, false }, { true, nil, true }, { false, true, true }, { true, false, false } }) do
				local batch = input.begin_callback(record.tx)
				if case[1] then input.keyStroke(batch, {}, "a") end
				local consume, events = input.finish_callback(batch, case[2])
				helpers.assert_eq(consume, case[3], "the decision for output " .. tostring(case[1]))
				helpers.assert_eq(events ~= nil, case[1], "an empty batch returns no event table")
			end
			world.settle()
			helpers.assert_eq(#record.dispatches, 4, "every returned batch is reported")
		end)
	end)
end)
