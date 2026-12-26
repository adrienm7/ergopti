--- tests/unit/gestures/engine/actions/typing/test_lookup_events.lua

--- ==============================================================================
--- MODULE: Dictionary Lookup Events
--- DESCRIPTION:
--- The right click that selects a word, the shortcut that looks it up, and what
--- is undone and said when a step is refused or the feature is paused between
--- two steps: no button stays pressed and nothing is typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = require("tests.support.gestures.typing_fixture").it

local GESTURES, SHORTCUTS = "gestures", "shortcut_bindings"
local DOWN, UP = 1, 2

--- Records every step of the synthetic mouse owner, then runs the real double.
--- @param w table World.
--- @return table steps Names of the crossed steps, in order.
local function record_steps(w)
	local steps = {}
	for _, name in ipairs({ "prepare_mouse_event", "post_mouse_event", "discard_mouse_event" }) do
		local step = w.input[name]
		w.input[name] = function(...)
			steps[#steps + 1] = { name = name:match("^%a+"), args = { ... } }
			if w.before_step then w.before_step(steps[#steps].name, #steps) end
			return step(...)
		end
	end
	function w.names()
		local names = {}
		for index, step in ipairs(steps) do names[index] = step.name end
		return names
	end
	return steps
end

--- Requires that the lookup typed nothing and left nothing to settle.
local function expect_settled(w)
	helpers.assert_eq(w.calls.keys, {})
	for _, entry in ipairs(w.calls.after) do helpers.assert_eq(w.calls.fire(entry.token), false) end
	helpers.assert_true(w.actions.force_cleanup(GESTURES))
	helpers.assert_true(w.actions.force_cleanup(SHORTCUTS))
end

helpers.describe("a dictionary lookup", function()
	for parent, binding in pairs({ [GESTURES] = "tap_3", [SHORTCUTS] = "keyboard__primary_1" }) do
		it("clicks where the pointer is, then asks for the definition, for " .. parent, function(w)
			local steps = record_steps(w)
			local _, done = w.run("lookup", binding)
			helpers.assert_eq(done, true)
			helpers.assert_eq(w.names(), { "prepare", "prepare", "post", "post" })
			for index, phase in ipairs({ "down", "up" }) do
				local args = steps[index].args
				helpers.assert_eq(args, { parent, index, { x = 1, y = 2 }, { phase = phase } })
			end
			helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP })
			local timer = w.calls.after[1]
			helpers.assert_eq({ timer.delay, timer.label, timer.parent }, { 0.05, "dictionary lookup", parent })
			helpers.assert_true(w.calls.fire(timer.token))
			helpers.assert_eq(w.calls.keys, { { mods = { "cmd", "ctrl" }, key = "d" } })
			helpers.assert_eq(w.calls.rollback, 0)
			helpers.assert_eq(#w.log, 0)
		end)
	end

	it("asked for one feature ignores the pause of the other", function(w)
		helpers.assert_true(w.actions.force_cleanup(GESTURES))
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(w.actions.trigger_lookup(GESTURES), false)
		helpers.assert_eq(w.actions.trigger_lookup("unknown feature"), false)
		helpers.assert_eq(#w.calls.after, 0)
		helpers.assert_eq(w.actions.trigger_lookup(SHORTCUTS), true)
		helpers.assert_eq(w.calls.after[1].parent, SHORTCUTS)
	end)

	it("can be repeated at once", function(w)
		for _ = 1, 2 do helpers.assert_eq(w.actions.trigger_lookup(), true) end
		helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP, DOWN, UP })
		helpers.assert_eq(w.calls.rollback, 0)
	end)
end)

--- Each step that can refuse: how it refuses, the line it writes and the clicks.
local REFUSALS = {
	{ "the timer is refused", { prepare_mode = "false" }, "timer acquisition failed: false", {} },
	{ "the timer raises", { prepare_mode = "throw" }, "auxiliary timer acquisition exploded", {} },
	{ "the pointer cannot be read", { mouse_read_mode = "throw" }, "mouse position read exploded", {} },
	{ "the pointer is nowhere", { mouse_read_mode = "nil" }, "mouse position read failed: nil", {} },
	{ "the press cannot be built", { down_construct_mode = "nil" },
		"mouse event construction failed: constructor refused / nil", {} },
	{ "building the press raises", { down_construct_mode = "throw" }, "mouse event construction exploded", {} },
	{ "the press is refused", { down_post_mode = "false" }, "mouse-down post failed: nil", { DOWN, UP } },
	{ "the press raises", { down_post_mode = "throw" }, "mouse event post exploded", { DOWN, UP } },
	{ "the timer cannot be committed", { commit_mode = "false" }, "timer commit failed: false", { DOWN, UP } },
	{ "committing the timer raises", { commit_mode = "throw" }, "auxiliary timer commit exploded", { DOWN, UP } },
}

helpers.describe("a lookup that cannot finish", function()
	for _, case in ipairs(REFUSALS) do
		it("types nothing and says why when " .. case[1], case[2], function(w)
			helpers.assert_eq(w.actions.trigger_lookup(), false)
			helpers.assert_eq(#w.log, 1)
			w.expect_log("error", "Dictionary lookup")
			w.expect_log("error", case[3])
			local attempted = {}
			for index, event in ipairs(w.calls.mouse_post_attempts) do attempted[index] = event.event_type end
			helpers.assert_eq(attempted, case[4], "a press that may have landed is always released")
			helpers.assert_eq(w.calls.rollback, #w.calls.after)
			expect_settled(w)
			helpers.assert_eq(#w.calls.mouse_post_attempts, #case[4], "nothing is left to release")
		end)
	end

	for _, token in ipairs({ "a word", 12 }) do
		it("does not click with an unusable timer token " .. tostring(token), function(w)
			w.aux.prepare_after = function() return true, token end
			helpers.assert_eq(w.actions.trigger_lookup(), false)
			w.expect_log("error", "timer acquisition failed: true")
			helpers.assert_eq(#w.calls.mouse_post_attempts, 0)
		end)
	end

	it("does not click with the token of a refused timer", function(w)
		w.aux.prepare_after = function() return false, { id = 1 } end
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		w.expect_log("error", "timer acquisition failed: false")
		helpers.assert_eq(#w.calls.mouse_post_attempts, 0)
	end)

	it("does not click when macOS names no mouse event types", function(w)
		w.hs.eventtap.event.types = nil
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(#w.log, 1)
		w.expect_log("error", "mouse event types read failed: nil")
		helpers.assert_eq(w.calls.rollback, 1)
		expect_settled(w)
	end)

	it("does not click when reading the mouse event types raises", function(w)
		w.hs.eventtap.event = setmetatable({}, { __index = function() error("TYPES_UNREADABLE") end })
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(#w.log, 1)
		w.expect_log("error", "TYPES_UNREADABLE")
		expect_settled(w)
	end)

	it("discards the press when the release cannot be built", function(w)
		local steps = record_steps(w)
		local build = w.hs.eventtap.event.newMouseEvent
		w.hs.eventtap.event.newMouseEvent = function(event_type, ...)
			if event_type == DOWN then return build(event_type, ...) end
		end
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		w.expect_log("error", "mouse event construction failed: nil / constructor refused")
		helpers.assert_eq(w.names(), { "prepare", "prepare", "discard" })
		helpers.assert_eq(steps[3].args[1].event.event_type, DOWN)
		expect_settled(w)
	end)

	it("keeps the reason the event owner gives", function(w)
		w.input.post_mouse_event = function() return false, "the pointer is captured" end
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		w.expect_log("error", "mouse-down post failed: the pointer is captured")
	end)

	it("says when the release is refused, and retries it", { up_post_mode = "false" }, function(w)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(#w.log, 1)
		w.expect_log("error", "mouse-up post failed: ")
		helpers.assert_eq(#w.calls.mouse_post_attempts, 3)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		w.expect_log("error", "cleanup remains pending for 'gestures': false")
		w.controls.up_post_mode = nil
		expect_settled(w)
		helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP })
	end)
end)

helpers.describe("a lookup whose timer cannot be canceled", function()
	for _, mode in ipairs({ "false", "nil", "throw" }) do
		it("keeps it until it can (" .. mode .. ")", { mouse_read_mode = "nil", rollback_mode = mode }, function(w)
			helpers.assert_eq(w.actions.trigger_lookup(), false)
			w.expect_log("error", "Dictionary lookup timer rollback remains pending: ")
			w.expect_log("error", mode == "throw" and "timer rollback exploded" or "remains pending: " .. mode)
			w.controls.mouse_read_mode = nil
			helpers.assert_eq(w.actions.trigger_lookup(), false, "no second lookup over the first one's timer")
			helpers.assert_eq(#w.calls.after, 1)
			helpers.assert_eq(w.actions.force_cleanup(GESTURES), false)
			helpers.assert_eq(w.calls.rollback, 3)
			w.controls.rollback_mode = nil
			helpers.assert_true(w.actions.force_cleanup(GESTURES))
			helpers.assert_eq(w.calls.rollback, 4)
			helpers.assert_true(w.actions.force_cleanup(GESTURES))
			helpers.assert_eq(w.calls.rollback, 4, "a settled timer is canceled once")
		end)
	end
end)

helpers.describe("a lookup paused between two steps", function()
	-- The third admission check stands between building the click and sending it.
	local BUILT_NOT_SENT = { aux_pause_on_query = 3 }

	it("builds no click when the pause follows the pointer reading", { pause_on_mouse_read = true }, function(w)
		record_steps(w)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(w.names(), {})
		helpers.assert_eq(#w.log, 0)
		expect_settled(w)
	end)

	it("discards a click built but not sent", BUILT_NOT_SENT, function(w)
		record_steps(w)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(w.names(), { "prepare", "prepare", "discard", "discard" })
		helpers.assert_eq(#w.calls.mouse_post_attempts, 0)
		helpers.assert_eq(#w.log, 0)
		expect_settled(w)
	end)

	it("keeps a click it could not discard, then discards it", BUILT_NOT_SENT, function(w)
		record_steps(w)
		local discard, refused = w.input.discard_mouse_event, {}
		w.input.discard_mouse_event = function(event)
			if #refused < 2 then refused[#refused + 1] = event; return false end
			return discard(event)
		end
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(#refused, 2, "both the press and the release are discarded")
		helpers.assert_eq(w.names(), { "prepare", "prepare" })
		helpers.assert_true(w.actions.force_cleanup(GESTURES))
		helpers.assert_eq(w.names(), { "prepare", "prepare", "discard", "discard" })
	end)

	for _, survivor in ipairs({ 1, 2 }) do
		it("does not report settled while one click remains, number " .. survivor, BUILT_NOT_SENT, function(w)
			local discard, asked = w.input.discard_mouse_event, 0
			w.input.discard_mouse_event = function(event)
				asked = asked + 1
				if asked == survivor or asked == 3 then return false end
				return discard(event)
			end
			helpers.assert_eq(w.actions.trigger_lookup(), false)
			helpers.assert_eq(w.actions.force_cleanup(GESTURES), false)
			helpers.assert_eq(asked, 3, "only the click that remains is discarded again")
			helpers.assert_true(w.actions.force_cleanup(GESTURES))
		end)
	end

	it("releases a press already sent", { pause_on_post = DOWN }, function(w)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(w.calls.lookup_cleanup_results, { false }, "the press is still being sent")
		helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP })
		helpers.assert_eq(#w.log, 0)
		expect_settled(w)
		helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP })
	end)

	it("types nothing when the pause follows the release", { pause_on_post = UP }, function(w)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP })
		helpers.assert_eq(w.calls.commit, 0)
		helpers.assert_eq(#w.log, 0)
		expect_settled(w)
	end)
end)

helpers.describe("a lookup whose feature closes before its cleanup", function()
	it("only releases the press it sent", { aux_pause_on_query = 4, up_post_mode = "false" }, function(w)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(#w.calls.mouse_post_attempts, 2, "one press, and one release")
		helpers.assert_eq(#w.log, 0)
		w.controls.up_post_mode = nil
		expect_settled(w)
	end)

	it("cancels its timer at once after the release", { aux_pause_on_query = 5 }, function(w)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP })
		helpers.assert_eq({ w.calls.rollback, w.calls.commit }, { 1, 0 })
		helpers.assert_eq(#w.log, 0)
		expect_settled(w)
	end)

	it("does not restart from a retried release that meets a pause", { up_post_mode = "false" }, function(w)
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		w.controls.up_post_mode, w.controls.pause_on_post = nil, UP
		local lines = #w.log
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP })
		helpers.assert_eq(#w.calls.after, 1, "no new lookup after the pause")
		helpers.assert_eq(#w.log, lines)
	end)
end)

helpers.describe("a lookup asked again while one is being sent", function()
	for wanted, clicks in pairs({ [3] = "press", [4] = "release" }) do
		it("gives up both when it comes during the " .. clicks, function(w)
			record_steps(w)
			local second
			w.before_step = function(_, index)
				if index ~= wanted then return end
				w.before_step = nil
				second = w.actions.trigger_lookup()
			end
			helpers.assert_eq(w.actions.trigger_lookup(), false)
			helpers.assert_eq(second, false)
			helpers.assert_eq(w.calls.mouse_posts, { DOWN, UP }, "the button is released")
			helpers.assert_eq(w.calls.commit, 0)
			w.expect_log("error", "cleanup remains pending")
			w.expect_log("error", "timer commit failed", 0)
			helpers.assert_eq(w.actions.trigger_lookup(), true, "the next lookup starts afresh")
		end)
	end

	for _, edge in ipairs({ "rollback_after", "commit_after" }) do
		it("keeps the release the newer one still owes, asked during " .. edge, function(w)
			local step = w.aux[edge]
			w.controls.mouse_read_mode = edge == "rollback_after" and "nil" or nil
			w.aux[edge] = function(token)
				w.aux[edge] = step
				local settled = step(token)
				w.controls.mouse_read_mode, w.controls.up_post_mode = nil, "false"
				helpers.assert_eq(w.actions.trigger_lookup(), false)
				return settled
			end
			w.actions.trigger_lookup()
			w.controls.up_post_mode = nil
			local before = #w.calls.mouse_posts
			helpers.assert_true(w.actions.force_cleanup(GESTURES))
			helpers.assert_eq(#w.calls.mouse_posts, before + 1)
			helpers.assert_eq(w.calls.mouse_posts[before + 1], UP, "the button the newer lookup pressed is released")
		end)
	end
end)
