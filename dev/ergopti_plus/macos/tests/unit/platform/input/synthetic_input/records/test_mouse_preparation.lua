--- tests/unit/platform/input/synthetic_input/records/test_mouse_preparation.lua

--- ==============================================================================
--- MODULE: Synthetic Mouse Preparation Tests
--- DESCRIPTION:
--- A mouse or wheel event is built, tagged and described before it is posted;
--- anything the caller or Quartz got wrong is refused with a reason and leaves
--- no record and no pending owner behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.synthetic_input_fixture")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq
local DOWN = Fixture.LEFT_MOUSE_DOWN
local HERE = { x = 12, y = 34 }

--- Runs a body over a recording native mouse.
--- @param spec table|nil Native refusals.
--- @param body function function(synthetic, built, fixture).
--- @param amend function|nil Changes the native world before the load.
local function with_mouse(spec, body, amend)
	local built
	World.run({
		prepare = function(fixture)
			built = World.install_mouse(fixture, spec)
			if amend then amend(fixture) end
		end,
	}, function(synthetic, fixture) body(synthetic, built, fixture) end)
end

--- Asserts one refusal and that it left nothing behind.
--- @param synthetic table Adapter.
--- @param label string Case name.
--- @param reason string Text the detail must carry.
--- @param prepared table|nil First answer.
--- @param detail string|nil Second answer.
local function assert_refused(synthetic, label, reason, prepared, detail)
	assert_eq(prepared, nil, label .. " must be refused")
	helpers.assert_true(type(detail) == "string" and detail:find(reason, 1, true) ~= nil,
		label .. " must say « " .. reason .. " », got: " .. tostring(detail):sub(1, 160))
	assert_eq(synthetic.stats().records, 0, label .. " must leave no record")
	assert_eq(synthetic.stats().prepared_mouse_events, 0, label .. " must leave no owner")
end

helpers.describe("synthetic mouse: a prepared event", function()
	helpers.it("carries its place, modifiers, source, click state, button and tag", function()
		with_mouse(nil, function(synthetic, built)
			local owner, detail = synthetic.prepare_mouse_event("unit.click", DOWN, HERE, {
				phase = "down", modifiers = { "cmd" }, source_state_id = 1,
				click_state = 2, button_number = 0,
			})
			helpers.assert_not_nil(owner, tostring(detail))
			assert_eq(#built, 1, "one native event")
			assert_eq(built[1].type, DOWN, "native type")
			assert_eq(built[1].position, HERE, "position")
			assert_eq(built[1].modifiers, { "cmd" }, "modifiers")
			local tag = World.tag_of(built[1])
			assert_eq(built[1].properties, {
				[World.STATE_ID] = 1, [World.CLICK_STATE] = 2,
				[Fixture.MOUSE_BUTTON] = 0, [Fixture.USER_DATA] = tag,
			}, "native properties")
			assert_eq(built[1].posts, 0, "nothing is posted yet")
			local record = synthetic.lookup_tag(tag)
			for field, value in pairs({
				owner = "unit.click", effect = "action", batch = 0, ordinal = 1, phase = "down",
				control = false, loopback = false, generation = 1, enriched = true,
			}) do assert_eq(record[field], value, "record " .. field) end
			assert_eq(synthetic.stats().prepared_mouse_events, 1, "one owner to settle")
			assert_eq(synthetic.stats().generation, 1, "one logical action")
		end)
	end)

	helpers.it("sets no property the caller did not ask for", function()
		local asked = {}
		with_mouse({ set = function(_, property) asked[#asked + 1] = property end }, function(synthetic, built)
			synthetic.prepare_mouse_event("unit.click", DOWN, HERE, { phase = "down" })
			assert_eq(asked, { Fixture.USER_DATA }, "Quartz is asked for the mark alone")
			synthetic.prepare_mouse_event("unit.click", DOWN, HERE, { phase = "down", click_state = 1 })
			assert_eq(built[1].properties, { [Fixture.USER_DATA] = World.tag_of(built[1]) }, "bare event")
			assert_eq(built[2].properties[World.CLICK_STATE], 1, "a single click is a valid click state")
			assert_eq(synthetic.lookup_tag(World.tag_of(built[2])).generation, 2,
				"each event is its own logical action")
		end)
	end)

	helpers.it("turns the wheel by lines, with no modifier even if one is held", function()
		with_mouse(nil, function(synthetic, built)
			helpers.assert_not_nil(synthetic.prepare_scroll_event("unit.wheel", -1, 3))
			assert_eq(built[1].type, World.SCROLL_WHEEL, "a wheel event")
			assert_eq(built[1].offsets, { -1, 3 }, "horizontal then vertical notches")
			assert_eq(built[1].modifiers, {}, "an explicit empty modifier set")
			assert_eq(built[1].unit, "line", "scroll unit")
			local record = synthetic.lookup_tag(World.tag_of(built[1]))
			assert_eq(record.owner, "unit.wheel", "record owner")
			assert_eq(record.phase, "down", "record phase")
		end)
	end)

	helpers.it("names a native mouse event type, and refuses an unknown one", function()
		with_mouse(nil, function(synthetic)
			assert_eq(synthetic.mouse_event_type("rightMouseUp"), Fixture.RIGHT_MOUSE_UP)
			local ok, err = pcall(synthetic.mouse_event_type, "noseMouseUp")
			assert_eq(ok, false, "an unknown name has no type")
			helpers.assert_true(tostring(err):find("unknown mouse event type noseMouseUp", 1, true) ~= nil,
				"the refusal names it")
		end)
	end)
end)

--- Caller mistakes: owner, event type, position, options, expected reason.
local MISTAKES = {
	{ "no owner", nil, DOWN, HERE, { phase = "down" }, "owner must be" },
	{ "numeric owner", 5, DOWN, HERE, { phase = "down" }, "owner must be" },
	{ "empty owner", "", DOWN, HERE, { phase = "down" }, "owner must be" },
	{ "no type", "unit", nil, HERE, { phase = "down" }, "event_type must be an integer" },
	{ "fractional type", "unit", 1.5, HERE, { phase = "down" }, "event_type must be an integer" },
	{ "no position", "unit", DOWN, nil, { phase = "down" }, "position must be a table" },
	{ "text options", "unit", DOWN, HERE, "down", "options must be a table" },
	{ "no options", "unit", DOWN, HERE, nil, "phase must be" },
	{ "no phase", "unit", DOWN, HERE, {}, "phase must be" },
	{ "empty phase", "unit", DOWN, HERE, { phase = "" }, "phase must be" },
	{ "click state zero", "unit", DOWN, HERE, { phase = "down", click_state = 0 },
		"click_state must be an integer of at least 1" },
	{ "fractional click state", "unit", DOWN, HERE, { phase = "down", click_state = 1.5 },
		"click_state must be an integer of at least 1" },
	{ "negative button", "unit", DOWN, HERE, { phase = "down", button_number = -1 },
		"button_number must be an integer of at least 0" },
}

helpers.describe("synthetic mouse: caller mistakes are refused with a reason", function()
	helpers.it("refuses each malformed argument before building anything", function()
		for _, case in ipairs(MISTAKES) do
			with_mouse(nil, function(synthetic)
				assert_refused(synthetic, case[1], case[6],
					synthetic.prepare_mouse_event(case[2], case[3], case[4], case[5]))
			end)
		end
	end)

	helpers.it("refuses a wheel turn that is not a whole number of notches", function()
		for _, case in ipairs({ { 0.5, 1 }, { 1, 0.5 }, { nil, 1 }, { 1, nil } }) do
			with_mouse(nil, function(synthetic, built)
				assert_refused(synthetic, "wheel " .. tostring(case[1]) .. "/" .. tostring(case[2]),
					"scroll offsets must be integers",
					synthetic.prepare_scroll_event("unit.wheel", case[1], case[2]))
				assert_eq(#built, 0, "no native event for a refused turn")
			end)
		end
	end)
end)

helpers.describe("synthetic mouse: cleanup releases", function()
	helpers.it("prepares any button release while the lifecycle is fenced, and nothing else", function()
		with_mouse(nil, function(synthetic)
			helpers.assert_not_nil(synthetic.acquire_admission_fence("pause"))
			assert_refused(synthetic, "forward event", "lifecycle admission is fenced",
				synthetic.prepare_mouse_event("unit", DOWN, HERE, { phase = "down" }))
			assert_refused(synthetic, "wheel", "lifecycle admission is fenced",
				synthetic.prepare_scroll_event("unit", 0, 1))
			for name, kind in pairs({ left = Fixture.LEFT_MOUSE_UP, right = Fixture.RIGHT_MOUSE_UP,
				other = Fixture.OTHER_MOUSE_UP }) do
				helpers.assert_not_nil(synthetic.prepare_mouse_cleanup_event("unit", kind, HERE,
					{ phase = "up" }), name .. " release must stay possible")
			end
		end)
	end)

	helpers.it("cannot be used to press or drag a button", function()
		for label, case in pairs({
			press = { DOWN, "down" }, drag = { Fixture.LEFT_MOUSE_DRAGGED, "up" },
			mislabelled = { Fixture.LEFT_MOUSE_UP, "down" },
		}) do
			with_mouse(nil, function(synthetic)
				assert_refused(synthetic, label, "cleanup mouse events must be mouseUp events",
					synthetic.prepare_mouse_cleanup_event("unit", case[1], HERE, { phase = case[2] }))
			end)
		end
	end)
end)

--- Native refusals: the world's spec, the options asked and the expected reason.
local FULL = { phase = "down", source_state_id = 1, click_state = 2, button_number = 3 }
local PROPERTIES = {
	{ "source state", World.STATE_ID, "eventSourceStateID" },
	{ "click state", World.CLICK_STATE, "mouseEventClickState" },
	{ "button number", Fixture.MOUSE_BUTTON, "mouseEventButtonNumber" },
	{ "provenance tag", Fixture.USER_DATA },
}

helpers.describe("synthetic mouse: Quartz refusals leave nothing behind", function()
	helpers.it("refuses an event Quartz did not build or built incomplete", function()
		local function answers(value) return function() return true, value end end
		for _, case in ipairs({
			{ "constructor raises", function() error("no event source") end, "no event source" },
			{ "constructor answers nil", answers(nil), "nil" },
			{ "constructor answers false", answers(false), "false" },
			{ "event without post", function(event) event.post = nil return false end,
				"event.post is unavailable" },
			{ "event without setProperty", function(event) event.setProperty = nil return false end,
				"event.setProperty is unavailable" },
			{ "event whose members raise", answers(setmetatable({}, { __index = function(_, name)
				error("released before " .. name)
			end })), "released before post" },
			{ "event whose setProperty raises", answers(setmetatable({ post = function() end },
				{ __index = function(_, name) error("released before " .. name) end })),
				"released before setProperty" },
		}) do
			with_mouse({ construct = case[2] }, function(synthetic)
				assert_refused(synthetic, case[1], case[3],
					synthetic.prepare_mouse_event("unit", DOWN, HERE, FULL))
			end)
		end
	end)

	helpers.it("refuses an event that did not take a property", function()
		for _, property in ipairs(PROPERTIES) do
			for _, case in ipairs({
				{ "raises", function() error("bad property") end, "bad property" },
				{ "answers nil", function() return true, nil end, "nil" },
				{ "answers false", function() return true, false end, "false" },
			}) do
				local spec = { set = function(_, name)
					if name == property[2] then return case[2]() end
				end }
				with_mouse(spec, function(synthetic)
					assert_refused(synthetic, property[1] .. " " .. case[1], case[3],
						synthetic.prepare_mouse_event("unit", DOWN, HERE, FULL))
				end)
			end
		end
	end)

	helpers.it("names a property this system does not know", function()
		for _, case in ipairs({ PROPERTIES[1], PROPERTIES[2] }) do
			with_mouse(nil, function(synthetic)
				assert_refused(synthetic, case[1], case[3] .. " is unavailable",
					synthetic.prepare_mouse_event("unit", DOWN, HERE, FULL))
			end, function(fixture) fixture.eventtap.event.properties[case[3]] = nil end)
		end
	end)
end)
