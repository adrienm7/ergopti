--- tests/unit/platform/input/synthetic_input/records/test_mouse_handoff.lua

--- ==============================================================================
--- MODULE: Synthetic Mouse Handoff Tests
--- DESCRIPTION:
--- A prepared mouse event is discarded, posted or returned to Quartz exactly
--- once; it holds the lifecycle open until then, and keeps its provenance as
--- soon as Quartz may have received it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.synthetic_input_fixture")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- Runs a body with a maker of prepared left-button presses.
--- @param spec table|nil Native refusals.
--- @param body function function(synthetic, prepare, built, fixture).
local function with_mouse(spec, body)
	local built
	World.run({ prepare = function(fixture) built = World.install_mouse(fixture, spec) end },
		function(synthetic, fixture)
			local function prepare()
				return assert(synthetic.prepare_mouse_event("unit.mouse", Fixture.LEFT_MOUSE_DOWN,
					{ x = 1, y = 2 }, { phase = "down" }))
			end
			body(synthetic, prepare, built, fixture)
		end)
end

--- Values that are no owner of a prepared event.
local function foreign_owners(synthetic)
	return {
		{ "nil", nil }, { "text", "owner" }, { "bare table", {} },
		{ "look-alike", { active = true, event = {}, tag = 5 } },
		{ "transaction", synthetic.begin("unit.foreign", "action") },
	}
end

helpers.describe("synthetic mouse: discarding", function()
	helpers.it("forgets a prepared event once, and lets the lifecycle settle", function()
		with_mouse(nil, function(synthetic, prepare, built, fixture)
			local first, second = prepare(), prepare()
			local idle = 0
			assert_eq(synthetic.when_idle(function() idle = idle + 1 end), true, "waiter accepted")
			assert_eq(synthetic.discard_mouse_event(first), true, "first discard")
			World.settle(fixture)
			assert_eq(idle, 0, "another prepared event still holds the lifecycle")
			assert_eq(synthetic.stats().prepared_mouse_events, 1, "one owner left")
			assert_eq(synthetic.discard_mouse_event(first), false, "it can only be discarded once")
			assert_eq(synthetic.stats().prepared_mouse_events, 1, "a repeated discard releases nothing")
			assert_eq(synthetic.discard_mouse_event(second), true, "last discard")
			assert_eq(synthetic.stats().prepared_mouse_events, 0, "no owner left")
			assert_eq(synthetic.stats().records, 0, "no record left")
			World.settle(fixture)
			assert_eq(idle, 1, "the last discard wakes the waiter without its slow timer")
			local posted, detail = synthetic.post_mouse_event(first)
			assert_eq(posted, false, "a discarded event cannot be posted")
			assert_eq(detail, "prepared mouse event is unavailable", "and says so")
			assert_eq(built[1].posts, 0, "nothing reached Quartz")
		end)
	end)

	helpers.it("refuses whatever it did not prepare", function()
		with_mouse(nil, function(synthetic)
			for _, case in ipairs(foreign_owners(synthetic)) do
				assert_eq(synthetic.discard_mouse_event(case[2]), false, "discard " .. case[1])
				local posted, detail = synthetic.post_mouse_event(case[2])
				assert_eq(posted, false, "post " .. case[1])
				assert_eq(detail, "prepared mouse event is unavailable", "post detail " .. case[1])
			end
		end)
	end)
end)

helpers.describe("synthetic mouse: posting", function()
	helpers.it("posts once and keeps the record so that taps recognise the event", function()
		with_mouse(nil, function(synthetic, prepare, built)
			local owner = prepare()
			local epoch = synthetic.current_action_epoch()
			assert_eq(synthetic.post_mouse_event(owner), true, "posted")
			assert_eq(built[1].posts, 1, "one native post")
			assert_eq(synthetic.stats().prepared_mouse_events, 0, "it no longer holds the lifecycle")
			assert_eq(synthetic.lookup_tag(World.tag_of(built[1])).enriched, true, "provenance stays")
			assert_eq(synthetic.current_action_epoch() == epoch, true,
				"a mouse event of ours does not invalidate the typed text")
			local again, detail = synthetic.post_mouse_event(owner)
			assert_eq(again, false, "a committed event is not posted twice")
			assert_eq(detail, "prepared mouse event is unavailable", "second post detail")
			assert_eq(built[1].posts, 1, "still one native post")
			assert_eq(synthetic.discard_mouse_event(owner), false, "nor discarded")
		end)
	end)

	helpers.it("keeps a refused post retryable, with its provenance", function()
		for _, case in ipairs({
			{ "raises", function() error("tap disabled") end, "tap disabled" },
			{ "answers nil", function() return true, nil end, "nil" },
			{ "answers false", function() return true, false end, "false" },
		}) do
			local refuse = true
			with_mouse({ post = function() if refuse then return case[2]() end end },
				function(synthetic, prepare, built)
					local owner = prepare()
					local posted, detail = synthetic.post_mouse_event(owner)
					assert_eq(posted, false, case[1])
					helpers.assert_true(tostring(detail):find(case[3], 1, true) ~= nil,
						case[1] .. " must be reported, got: " .. tostring(detail):sub(1, 120))
					assert_eq(synthetic.discard_mouse_event(owner), false,
						case[1] .. ": Quartz may hold it, so its tag cannot be revoked")
					assert_eq(synthetic.lookup_tag(World.tag_of(built[1])).enriched, true,
						case[1] .. ": provenance stays")
					assert_eq(synthetic.stats().prepared_mouse_events, 0, case[1] .. ": released once")
					refuse = false
					assert_eq(synthetic.post_mouse_event(owner), true, case[1] .. ": retry succeeds")
					assert_eq(built[1].posts, 2, case[1] .. ": the same event is posted again")
					assert_eq(synthetic.stats().prepared_mouse_events, 0, case[1] .. ": not released twice")
				end)
		end
	end)

	helpers.it("schedules nothing between the ownership transfer and the native post", function()
		local fixture_seen, pending_at_post
		with_mouse({ post = function() pending_at_post = #fixture_seen.timers end },
			function(synthetic, prepare, _, fixture)
				fixture_seen = fixture
				local owner = prepare()
				local idle = 0
				synthetic.when_idle(function() idle = idle + 1 end)
				local before = #fixture.timers
				assert_eq(synthetic.post_mouse_event(owner), true, "posted")
				assert_eq(pending_at_post, before, "no timer is created on the way to Quartz")
				assert_eq(#fixture.timers, before, "nor right after it")
				fixture.fire_timer_matching(synthetic.IDLE_WAITER_TICK_SEC)
				assert_eq(idle, 1, "the waiter's own timer finds the idle lifecycle")
			end)
	end)
end)

helpers.describe("synthetic mouse: returning events from an eventtap callback", function()
	helpers.it("freezes the events until the callback commits them", function()
		with_mouse(nil, function(synthetic, prepare, built)
			local first, second = prepare(), prepare()
			local handoff, detail = synthetic.prepare_mouse_handoff({ first, second })
			helpers.assert_not_nil(handoff, tostring(detail))
			assert_eq(synthetic.stats().prepared_mouse_events, 2, "still owned before the commit")
			assert_eq(synthetic.discard_mouse_event(first), false, "a frozen event cannot be discarded")
			local posted, refusal = synthetic.post_mouse_event(first)
			assert_eq(posted, false, "nor posted: the callback returns it, and a click would double")
			assert_eq(refusal, "prepared mouse event is not active", "refused post reason")
			assert_eq(built[1].posts, 0, "nothing posted")
			local again, reason = synthetic.prepare_mouse_handoff({ second })
			assert_eq(again, nil, "nor handed off twice")
			assert_eq(reason, "prepared mouse event at index 1 is unavailable", "second handoff reason")
			local events = synthetic.commit_mouse_handoff(handoff)
			assert_eq(#events, 2, "both events")
			assert_eq(events[1] == built[1] and events[2] == built[2], true, "in the given order")
			assert_eq(synthetic.stats().prepared_mouse_events, 0, "the commit releases them")
			assert_eq(built[1].posts + built[2].posts, 0, "the callback returns them, nothing posts")
			assert_eq(synthetic.lookup_tag(World.tag_of(events[2])).enriched, true, "provenance stays")
			assert_eq(synthetic.post_mouse_event(first), false, "a returned event is never posted too")
			assert_eq(synthetic.discard_mouse_event(first), false, "nor discarded")
			assert_eq(pcall(synthetic.commit_mouse_handoff, handoff), false, "one commit only")
		end)
	end)

	helpers.it("schedules nothing before the callback has returned", function()
		with_mouse(nil, function(synthetic, prepare, _, fixture)
			local handoff = synthetic.prepare_mouse_handoff({ prepare() })
			synthetic.when_idle(function() end)
			local before = #fixture.timers
			synthetic.commit_mouse_handoff(handoff)
			assert_eq(#fixture.timers, before, "the idle waiter keeps its own timer")
		end)
	end)
end)

helpers.describe("synthetic mouse: refused callback handoffs", function()
	helpers.it("refuses a list it cannot own whole, and freezes none of it", function()
		with_mouse(nil, function(synthetic, prepare)
			local good, spent = prepare(), prepare()
			synthetic.discard_mouse_event(spent)
			for _, case in ipairs({
				{ "nil", nil, "owners must be a non-empty array" },
				{ "text", "owners", "owners must be a non-empty array" },
				{ "empty", {}, "owners must be a non-empty array" },
				{ "spent owner", { good, spent }, "prepared mouse event at index 2 is unavailable" },
				{ "foreign owner", { good, {} }, "prepared mouse event at index 2 is unavailable" },
				{ "same owner twice", { good, good }, "prepared mouse event is duplicated" },
			}) do
				local handoff, detail = synthetic.prepare_mouse_handoff(case[2])
				assert_eq(handoff, nil, case[1])
				assert_eq(detail, case[3], case[1] .. " reason")
			end
			assert_eq(synthetic.discard_mouse_event(good), true, "the good event stays usable")
		end)
	end)

	helpers.it("commits nothing but its own handoff", function()
		with_mouse(nil, function(synthetic, prepare)
			for _, case in ipairs(foreign_owners(synthetic)) do
				local ok, err = pcall(synthetic.commit_mouse_handoff, case[2])
				assert_eq(ok, false, "commit " .. case[1])
				helpers.assert_true(tostring(err):find("invalid handoff owner", 1, true) ~= nil,
					"commit " .. case[1] .. " says why, got: " .. tostring(err):sub(1, 120))
			end
			local copied, why = pcall(synthetic.commit_mouse_handoff, { active = true, owners = { prepare() }, events = {} })
			assert_eq({ copied, tostring(why):find("invalid handoff owner", 1, true) ~= nil }, { false, true },
				"a look-alike handoff is refused for its owner")
		end)
	end)

	helpers.it("stops when an owner changed under the handoff", function()
		with_mouse(nil, function(synthetic, prepare)
			for _, change in ipairs({
				function(owner) owner.active = false end,
				function(owner) owner.attempted = true end,
				function(owner) owner.handoff_pending = false end,
				function(owner) owner.event = nil end,
			}) do
				local owner = prepare()
				local handoff = synthetic.prepare_mouse_handoff({ owner })
				change(owner)
				local ok, err = pcall(synthetic.commit_mouse_handoff, handoff)
				assert_eq(ok, false, "a changed owner must not reach Quartz")
				helpers.assert_true(tostring(err):find("prepared owner changed", 1, true) ~= nil,
					"and the refusal says so")
			end
		end)
	end)
end)
