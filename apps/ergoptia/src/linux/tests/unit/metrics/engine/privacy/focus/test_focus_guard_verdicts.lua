--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_verdicts.lua

--- ==============================================================================
--- MODULE: What The Guard Withholds And Why
--- DESCRIPTION:
--- Every focus movement closes recording, the pending text and the prediction;
--- a title change keeps them only while the privacy rules answer alike. These
--- cases state the verdict given to the metrics, the reason shown to the user
--- and what is thrown away, on each kind of desktop.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.privacy.guard_world")

local function joined(options)
	local guard, state = World.new(options)
	if options and options.mode == "sync" then guard.refresh(true) else state.join() end
	state.take()
	state.cancels, state.resets, state.invalidations = 0, 0, 0
	return guard, state
end

--- What a withdrawal threw away: cancellations, buffer resets, detector epochs.
local function lost(state)
	return state.cancels .. "/" .. state.resets .. "/" .. state.invalidations
end

local function reason_of(guard, budget)
	local allowed, mode, reason = guard.text_automation(budget)
	return mode .. ":" .. reason, allowed
end

helpers.describe("A movement of the focus", function()
	for _, mode in ipairs({ "async", "sync" }) do
		it("withdraws everything once when another field is announced (" .. mode .. ")", function()
			local guard, state = joined({ mode = mode })
			helpers.assert_eq(state.listener(World.field("/b")), false)
			helpers.assert_eq(state.take(), "true/false")
			helpers.assert_eq(lost(state), "1/1/1")
			helpers.assert_nil(guard.current_context())
			helpers.assert_nil(guard.admitted_text_identity())
		end)

		it("keeps the field when the same one is announced again (" .. mode .. ")", function()
			local guard, state = joined({ mode = mode })
			state.listener(World.field("/a"))
			helpers.assert_eq(lost(state), "0/0/0")
			helpers.assert_eq(guard.current_context().app_id, "editor")
		end)

		it("withdraws when the field is lost (" .. mode .. ")", function()
			local guard, state = joined({ mode = mode })
			state.listener(nil)
			helpers.assert_eq(state.take(), "true/false")
			helpers.assert_eq(lost(state), "1/1/1")
			helpers.assert_nil(guard.current_context())
		end)

		it("closes at once on navigation and ignores the watcher's own echo (" .. mode .. ")", function()
			local guard, state = joined({ mode = mode })
			local epoch = guard.invalidate()
			helpers.assert_eq(epoch, state.epoch)
			helpers.assert_eq(state.take(), "true")
			helpers.assert_eq(lost(state), "1/1/1")
			helpers.assert_eq(state.watch_invalidations, 1)
			helpers.assert_true(guard.is_pending())
			helpers.assert_nil(guard.current_context())
			helpers.assert_nil(guard.admitted_text_identity())
		end)
	end

	it("says a password field was read as soon as it is announced", function()
		local _, state = joined()
		state.listener(World.field("/pw", World.PASSWORD))
		helpers.assert_eq(state.take(), "true/true true/false")
	end)

	it("announces a password field before the window mode is asked for", function()
		local guard, state = World.new({ opts = { window_policy = function() return true end } })
		state.listener(World.field("/pw", World.PASSWORD))
		state.field, state.authority = nil, "unanswered"
		helpers.assert_eq(reason_of(guard), "closed:password_field")
		state.listener(World.field("/text"))
		helpers.assert_eq(reason_of(guard), "window:no_focus_answer")
	end)

	it("forgets a password field when the window changes", function()
		local guard, state = World.new({ opts = { window_policy = function() return true end } })
		state.listener(World.field("/pw", World.PASSWORD))
		state.field, state.authority = nil, "unanswered"
		guard.window_changed()
		helpers.assert_eq(reason_of(guard), "window:no_focus_answer")
	end)

	it("forgets a password field once its window is on no application of the bus", function()
		local guard, state = World.new({ opts = { window_policy = function() return true end } })
		state.listener(World.field("/pw", World.PASSWORD))
		state.field, state.authority = nil, "absent"
		helpers.assert_eq(reason_of(guard), "window:no_accessible_window")
		state.authority = "unanswered"
		helpers.assert_eq(reason_of(guard), "window:no_focus_answer")
	end)
end)

helpers.describe("A movement of the focus, continued", function()
	it("runs on a detector that cannot name its epochs", function()
		local guard, state = World.new({ without = { "invalidateFocus" } })
		helpers.assert_nil(guard.invalidate())
		state.listener(World.field("/b"))
		helpers.assert_true(guard.blocks_text())
		local bare, without = World.new({ no_detector = true })
		helpers.assert_nil(bare.invalidate())
		without.listener(World.field("/b"))
		helpers.assert_eq(select(3, bare.text_automation()), "context_pending")
	end)

	it("works without a prediction engine or a text buffer to reset", function()
		for _, mode in ipairs({ "async", "watch" }) do
			local guard, state = World.new({ mode = mode, opts = { prediction = false, reset_text = false } })
			guard.invalidate()
			state.listener(World.field("/b"))
			helpers.assert_eq(state.verdicts[#state.verdicts] ~= nil, true)
		end
		local guard = World.new({ opts = { prediction = {} } })
		guard.invalidate()
	end)
end)

local function retitle(state, title, field)
	return state.listener(field or World.field("/a"), title)
end

local withdrawals = {
	{ "the rules now protect it", function(state) state.judge = function(_, title) return title == "Private" end end },
	{ "the rules stop protecting it", function(state) state.judge = function(_, title) return title ~= "Private" end end },
	{ "the rules throw", function(state) state.judge = function() error("no") end end },
	{ "the rules answer nothing", function(state) state.judge = function() return nil end end },
	{ "the publisher throws", function(state) state.publish = function() error("no") end end },
	{ "the publisher refuses", function(state) state.publish = function() return false end end },
}

helpers.describe("A new title of the focused window", function()
	for _, mode in ipairs({ "async", "sync" }) do
		it("keeps the field and shows the new title while the rules answer alike (" .. mode .. ")", function()
			local guard, state = joined({ mode = mode })
			helpers.assert_eq(retitle(state, "Notes *"), false)
			helpers.assert_eq(lost(state), "0/0/0")
			helpers.assert_eq(state.take(), "")
			helpers.assert_eq(guard.current_context().title, "Notes *")
			helpers.assert_eq(state.published[#state.published].title, "Notes *")
			helpers.assert_eq(state.published[#state.published].native_identity, "window:1")
		end)
	end

	for _, case in ipairs(withdrawals) do
		it("withdraws the field when " .. case[1], function()
			local guard, state = joined()
			case[2](state)
			retitle(state, "Private")
			helpers.assert_eq(state.take(), "true/false")
			helpers.assert_eq(lost(state), "1/1/1")
			helpers.assert_nil(guard.current_context())
		end)
	end

	it("leaves a navigation that happened during publication in charge", function()
		local guard, state = joined()
		state.publish = function() guard.invalidate(); return true end
		retitle(state, "Private")
		helpers.assert_eq(state.take(), "true")
		helpers.assert_eq(lost(state), "1/1/1")
	end)

	it("restarts the join when the title changes before the field is joined, or for another field", function()
		local guard, state = World.new()
		guard.refresh(true)
		state.take()
		state.listener(World.field("/a"), "Other")
		helpers.assert_eq(state.take(), "true/false")
		helpers.assert_true(state.requests[1].cancels > 0)
		local other, two = joined()
		two.listener(World.field("/b"), "Other")
		helpers.assert_eq(two.take(), "true/false")
		helpers.assert_eq(#two.published, 1)
		helpers.assert_nil(other.current_context())
	end)

	it("cannot be refreshed from inside its own publication", function()
		local guard, state = joined()
		local inner
		state.publish = function()
			local pumps = state.pumps
			inner = { guard.refresh(true), state.pumps - pumps }
			return true
		end
		retitle(state, "Notes *")
		helpers.assert_eq(inner[1], false)
		helpers.assert_eq(inner[2], 0)
		state.publish = nil
		state.listener(World.field("/b"))
		helpers.assert_eq(state.join(), true, "the guard is free again afterwards")
	end)
end)

helpers.describe("A new title of the focused window, continued", function()
	it("cannot be refreshed from inside a withdrawal the watcher announced", function()
		local guard, state = joined()
		local inner
		state.on_reset = function()
			local pumps = state.pumps
			inner = { guard.refresh(true), state.pumps - pumps }
			state.on_reset = nil
		end
		state.listener(World.field("/b"))
		helpers.assert_eq(inner[2], 0)
		helpers.assert_eq(state.join(), true, "the guard is free again afterwards")
	end)
end)

helpers.describe("The reason shown for withheld text", function()
	it("starts closed", function()
		local guard = World.new()
		local state = guard.automation_state()
		helpers.assert_eq(state.mode .. ":" .. state.reason, "closed:starting")
	end)

	it("admits an ordinary joined field, and closes it when the rules change", function()
		for _, mode in ipairs({ "async", "sync" }) do
			local guard, state = joined({ mode = mode })
			local shown, allowed = reason_of(guard)
			helpers.assert_eq(shown, "field:field_admitted")
			helpers.assert_eq(allowed, true)
			helpers.assert_eq(state.take(), "false/true")
			state.protected = true
			helpers.assert_eq(reason_of(guard), "closed:protected_context")
			helpers.assert_eq(state.take(), "true/true")
			helpers.assert_nil(guard.admitted_text_identity())
		end
	end)

	it("closes a role that is no password while it is admitted as one of its own", function()
		local guard, state = World.new()
		state.field.role = 41
		state.join()
		state.take()
		helpers.assert_eq(reason_of(guard), "field:field_admitted")
		helpers.assert_eq(state.take(), "false/true")
	end)

	it("names a password field whether it is announced or only answered", function()
		local guard, state = joined()
		state.field = World.field("/pw", World.PASSWORD)
		helpers.assert_eq(reason_of(guard), "closed:password_field")
		helpers.assert_eq(reason_of(guard), "closed:password_field")
		state.notify = false
		local silent, two = joined()
		two.field = World.field("/pw", World.PASSWORD)
		two.notify = false
		helpers.assert_eq(reason_of(silent, 5), "closed:password_field")
		helpers.assert_eq(two.take(), "true")
		local pending, three = World.new()
		three.field = World.field("/pw", World.PASSWORD)
		helpers.assert_eq(reason_of(pending), "closed:password_field")
		helpers.assert_eq(reason_of(pending), "closed:password_field")
	end)

	it("withdraws once for a field that moved unannounced", function()
		local guard, state = joined()
		state.field.path = "/b"
		helpers.assert_eq(reason_of(guard), "closed:context_pending")
		helpers.assert_eq(state.take(), "true")
		helpers.assert_eq(lost(state), "1/1/1")
		helpers.assert_eq(reason_of(guard), "closed:context_pending")
		helpers.assert_eq(lost(state), "1/1/1")
	end)

	it("names why no field is known", function()
		for _, case in ipairs({ { "unavailable", "atspi_unavailable" }, { "absent", "no_accessible_window" },
			{ "unanswered", "no_focus_answer" } }) do
			local guard, state = World.new()
			state.field, state.authority = nil, case[1]
			helpers.assert_eq(reason_of(guard), "closed:" .. case[2])
			local plain, two = World.new({ mode = "watch" })
			two.field, two.authority = nil, case[1]
			helpers.assert_eq(reason_of(plain), "closed:" .. case[2])
		end
		local guard, state = World.new({ opts = { window_policy = false } })
		state.field, state.watch.authority = nil, nil
		helpers.assert_eq(reason_of(guard), "closed:atspi_unavailable")
	end)
end)

helpers.describe("The reason shown for withheld text, continued", function()
	it("withdraws when the rules fail or the detector refuses at a text check", function()
		for _, broken in ipairs({
			function(state) state.judge = function() error("no") end end,
			function(state) state.judge = function() return nil end end,
			function(state) state.accept_focus = false end,
			function(state) state.accept_focus = function() error("no") end end,
		}) do
			local guard, state = joined()
			broken(state)
			local shown, allowed = reason_of(guard)
			helpers.assert_eq(shown, "closed:context_pending")
			helpers.assert_eq(allowed, false)
			helpers.assert_eq(state.take(), "true")
			helpers.assert_nil(guard.current_context())
		end
	end)

	it("needs a detector to admit anything", function()
		local guard, state = World.new({ mode = "probe", no_detector = true })
		helpers.assert_eq(reason_of(guard), "closed:no_detector")
		local blind = World.new({ mode = "probe", without = { "isSecureField" } })
		helpers.assert_eq(reason_of(blind), "closed:no_detector")
		helpers.assert_eq(state.take(), "")
	end)

	it("names an unknown field when the detector does not clear it", function()
		local guard, state = World.new({ mode = "probe" })
		helpers.assert_eq(reason_of(guard), "closed:field_unknown")
		state.secure_answer = function() error("no") end
		helpers.assert_eq(reason_of(guard), "closed:field_unknown")
		state.secure_answer = function() return nil end
		helpers.assert_eq(reason_of(guard), "closed:field_unknown")
		local other, two = joined()
		two.secure_answer = function() return true end
		helpers.assert_eq(reason_of(other), "closed:field_unknown")
	end)

	it("reports each change of mode or reason once", function()
		local guard, state = World.new({ opts = { window_policy = false } })
		state.field, state.authority = nil, "absent"
		guard.blocks_text()
		guard.text_automation()
		guard.text_automation()
		state.authority = "unanswered"
		guard.text_automation()
		helpers.assert_eq(table.concat(state.states, " "), "closed:no_accessible_window closed:no_focus_answer")
		local quiet = World.new({ opts = { on_state = false } })
		quiet.text_automation()
	end)

	it("says why the window policy refused", function()
		local answers = { { false, "private_window", "private_window" }, { nil, nil, "protected_context" },
			{ false, 7, "protected_context" } }
		for _, case in ipairs(answers) do
			local guard, state = World.new({ opts = { window_policy = function() return case[1], case[2] end } })
			state.field = nil
			helpers.assert_eq(reason_of(guard), "closed:" .. case[3])
		end
	end)
end)

helpers.describe("The reason shown for withheld text, continued 2", function()
	it("says stopped, and reports it", function()
		local guard, state = joined()
		reason_of(guard)
		helpers.assert_eq(guard.stop(), true)
		helpers.assert_eq(state.states[#state.states], "closed:stopped")
		helpers.assert_eq(state.verdicts[#state.verdicts], "true")
		helpers.assert_eq(reason_of(guard), "closed:stopped")
		helpers.assert_eq(guard.blocks_text(), true)
		local probe, two = World.new({ mode = "probe" })
		probe.stop()
		helpers.assert_eq(two.take(), "true")
		helpers.assert_eq(lost(two), "0/0/0")
	end)
end)
