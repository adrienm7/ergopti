--- tests/unit/platform/input/synthetic_input/records/test_key_pairs.lua

--- ==============================================================================
--- MODULE: Synthetic Key Pair Tests
--- DESCRIPTION:
--- A synthetic key is always a tagged press and its release, or nothing: a pair
--- Quartz could not build or tag leaves no event, no record and no ordinal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.synthetic_input_fixture")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- Runs a body whose native key events pass through `amend(event, call)`.
--- @param amend function|nil Changes or replaces the nth constructed event.
--- @param body function function(synthetic, batch, fixture, tx).
local function with_keys(amend, body)
	World.run({
		prepare = function(fixture)
			local build, calls = fixture.eventtap.event.newKeyEvent, 0
			fixture.eventtap.event.newKeyEvent = function(...)
				calls = calls + 1
				local event = build(...)
				return amend and amend(event, calls) or event
			end
		end,
	}, function(synthetic, fixture)
		local tx = synthetic.begin("unit.pair", "replacement")
		body(synthetic, synthetic.begin_callback(tx), fixture, tx)
	end)
end

helpers.describe("synthetic input: a key is a press and its release", function()
	helpers.it("builds both edges with the key, modifiers and place in the action", function()
		with_keys(nil, function(synthetic, batch, _, tx)
			synthetic.keyStroke(batch, { "shift" }, "left")
			synthetic.keyStroke(batch, {}, 36)
			for index, expected in ipairs({
				{ "left", true, { "shift" }, 1, "down" }, { "left", false, { "shift" }, 1, "up" },
				{ 36, true, {}, 2, "down" }, { 36, false, {}, 2, "up" },
			}) do
				local event = batch.events[index]
				local record = synthetic.lookup_tag(World.tag_of(event))
				assert_eq({ event.key, event.isDown, event.modifiers, record.ordinal, record.phase },
					expected, "event " .. index)
				assert_eq(event.unicode, nil, "a named key carries no text")
			end
			assert_eq(tx.next_ordinal, 2, "two keys")
			assert_eq(batch.tags, { World.tag_of(batch.events[1]), World.tag_of(batch.events[2]),
				World.tag_of(batch.events[3]), World.tag_of(batch.events[4]) }, "the batch owns every tag")
		end)
	end)

	helpers.it("carries text on both edges, on a key the user does not hold", function()
		with_keys(nil, function(synthetic, batch)
			local carrier = require("platform.input.unicode_carrier")
			assert_eq(synthetic.keyStrokes(batch, "é"), true, "text")
			carrier.note_physical_key("down", carrier.CARRIER_KEYCODES[1])
			assert_eq(synthetic.keyStrokes(batch, "a"), true, "text while a key is held")
			local first, second = carrier.CARRIER_KEYCODES[1], carrier.CARRIER_KEYCODES[2]
			for index, expected in ipairs({ { "é", first }, { "é", first }, { "a", second }, { "a", second } }) do
				local event = batch.events[index]
				assert_eq({ event.unicode, event.key }, expected, "text event " .. index)
				assert_eq(event.modifiers, {}, "text never carries a modifier")
			end
		end)
	end)

	helpers.it("remembers where the visible output of an action starts", function()
		World.run(nil, function(synthetic)
			local batch = synthetic.begin_callback(synthetic.begin("unit.start", "action"))
			synthetic.loopbackKeyStroke(batch, {}, "f16")
			assert_eq(batch.has_observable_action, nil, "a loopback moves nothing on screen")
			synthetic.keyStroke(batch, {}, "a")
			synthetic.keyStroke(batch, {}, "b")
			assert_eq(batch.has_observable_action, true, "a key does")
			assert_eq(batch.first_observable_ordinal, 2, "the first visible key")
			local replacement = synthetic.begin_callback(synthetic.begin("unit.start", "replacement"))
			synthetic.keyStroke(replacement, {}, "a")
			assert_eq(replacement.has_observable_action, nil, "a replacement is no action")
		end)
	end)
end)

--- Takes one member of the nth constructed event away.
local function without(member, at)
	return function(event, call)
		if call == at then event[member] = nil end
		return event
	end
end

--- Makes the nth constructed event refuse its tag.
local function untaggable(at)
	return function(event, call)
		if call == at then
			function event:setProperty() error("event was released") end
		end
		return event
	end
end

--- Native failures: how the event breaks, the emitter used and the refusal.
local BROKEN = {
	{ "text press without setUnicodeString", without("setUnicodeString", 1), "keyStrokes",
		"setUnicodeString is unavailable" },
	{ "text release without setUnicodeString", without("setUnicodeString", 2), "keyStrokes",
		"setUnicodeString is unavailable" },
	{ "press without setProperty", without("setProperty", 1), "keyStroke", "event.setProperty is unavailable" },
	{ "release without setProperty", without("setProperty", 2), "keyStroke", "event.setProperty is unavailable" },
	{ "press that refuses its tag", untaggable(1), "keyStroke", "cannot tag key pair" },
	{ "release that refuses its tag", untaggable(2), "keyStroke", "event was released" },
}

helpers.describe("synthetic input: a pair Quartz refused leaves nothing", function()
	helpers.it("takes back everything when an edge cannot be completed", function()
		for _, case in ipairs(BROKEN) do
			with_keys(case[2], function(synthetic, batch, _, tx)
				local ok, detail
				if case[3] == "keyStrokes" then
					ok, detail = synthetic.keyStrokes(batch, "a")
				else
					ok, detail = pcall(synthetic.keyStroke, batch, {}, "a")
				end
				assert_eq(ok, false, case[1])
				helpers.assert_true(tostring(detail):find(case[4], 1, true) ~= nil,
					case[1] .. " says « " .. case[4] .. " », got: " .. tostring(detail):sub(1, 160))
				assert_eq({ #batch.events, #batch.tags, tx.next_ordinal, synthetic.stats().records },
					{ 0, 0, 0, 0 }, case[1] .. ": events, tags, ordinal and records")
				assert_eq(synthetic.keyStroke(batch, {}, "b"), true, case[1] .. ": the batch stays usable")
				assert_eq(synthetic.lookup_tag(World.tag_of(batch.events[1])).ordinal, 1,
					case[1] .. ": and its next key is the first one")
			end)
		end
	end)

	helpers.it("names the edge Quartz did not build", function()
		for at, edge in ipairs({ "keyDown", "keyUp" }) do
			World.run({ new_key_event_nil_at = at }, function(synthetic)
				local batch = synthetic.begin_callback(synthetic.begin("unit.pair", "action"))
				local ok, err = pcall(synthetic.keyStroke, batch, {}, "a")
				assert_eq(ok, false, edge)
				helpers.assert_true(tostring(err):find("newKeyEvent returned nil for " .. edge, 1, true) ~= nil,
					edge .. " is named, got: " .. tostring(err))
				assert_eq({ #batch.events, synthetic.stats().records }, { 0, 0 }, edge .. ": nothing is left")
			end)
		end
	end)

	helpers.it("keeps the tags of the pairs already in the batch", function()
		with_keys(untaggable(4), function(synthetic, batch)
			synthetic.keyStroke(batch, {}, "a")
			assert_eq(pcall(synthetic.keyStroke, batch, {}, "b"), false, "second key")
			assert_eq(synthetic.stats().records, 2, "only the first key's records stay")
			for index = 1, 2 do
				assert_eq(synthetic.lookup_tag(batch.events[index].properties[Fixture.USER_DATA]).enriched, true,
					"edge " .. index)
			end
		end)
	end)
end)

helpers.describe("synthetic input: discarded output inside a callback", function()
	helpers.it("leaves the callback's other output in place", function()
		World.run(nil, function(synthetic)
			synthetic.enter_callback()
			local kept = synthetic.begin("unit.kept", "replacement")
			local dropped = synthetic.begin("unit.dropped", "replacement")
			synthetic.emit_key_stroke({}, "a", 0, kept)
			synthetic.emit_key_stroke({}, "b", 0, dropped)
			synthetic.emit_key_stroke({}, "c", 0, kept)
			synthetic.cancel(dropped)
			local consume, events = synthetic.leave_callback()
			assert_eq(consume, true, "the remaining output replaces the key")
			local keys = {}
			for _, event in ipairs(events) do keys[#keys + 1] = event.key end
			assert_eq(keys, { "a", "a", "c", "c" }, "in order, without the cancelled one")
		end)
	end)
end)
