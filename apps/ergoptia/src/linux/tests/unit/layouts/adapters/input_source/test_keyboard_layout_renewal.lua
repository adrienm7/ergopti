--- tests/unit/layouts/adapters/input_source/test_keyboard_layout_renewal.lua

--- ==============================================================================
--- MODULE: Keyboard Layout — who owns the published table, and until when
--- DESCRIPTION:
--- The table injection types with is only good while the keymap it was taken
--- from is the desktop's. These cases revoke it, fail each step of its renewal
--- and of its republication after a capture reset, and replace the selection
--- between two steps: a doubt must end in "no layout" (the text then goes
--- through the clipboard), never in the characters of another one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.layouts.adapters.keyboard_layout_scripted_fixture")

local take = Session.take_trace
local RENEWAL = { "inverse_current", "inverse_retarget", "inverse_receipt_group", "inverse_current", "inverse_current true" }
local REPUBLICATION = { "inverse_current", "inverse_republish true", "inverse_current", "inverse_current true" }

--- Runs body over a resolved X11 session whose keymap has since been revoked.
--- @param options table
--- @param body function body(layout, state, capture, old) with the stale receipt.
local function with_revoked(options, body)
	Session.with_session(options, function(layout, state, capture)
		helpers.assert_eq(layout.refresh(), true)
		take(state)
		local old = state.live
		state.live, state.offset = nil, 100
		body(layout, state, capture, old)
	end)
end

local function answers(...)
	local results = { ... }
	return function() return results[1], results[2], results[3] end
end

--- Answers the n-th receipt check of a case with `answer`, the others as usual.
local function nth_check(state, position, answer)
	local seen = 0
	state.answer.inverse_current = function(receipt)
		seen = seen + 1
		if seen == position then return answer() end
		return receipt == state.live
	end
end

-- Every way the enumeration of a renewal or a republication can disappoint.
local BAD_TABLES = {
	{ "nothing", answers(nil, "refused") }, { "no receipt", answers(Session.rows(60), "refused") },
	{ "no table", answers(nil, nil, {}) }, { "one character too few", answers(Session.rows(59), nil, {}) },
	{ "an error", function() error("the server is gone") end },
}
local BAD_CHECKS = {
	{ "stale", answers(false) }, { "not a yes", answers(1) }, { "an error", function() error("the server is gone") end },
	{ "an error that says yes", function() error(true, 0) end },
}

local function currency()
	helpers.it("never trusts a table again once its receipt failed a check", function()
		for _, bad in ipairs(BAD_CHECKS) do
			Session.with_session({}, function(layout, state)
				helpers.assert_eq(layout.refresh(), true)
				local _, _, plan = layout.plan("A")
				state.answer.inverse_current = bad[2]
				helpers.assert_eq(layout.plan_current(plan), false, bad[1])
				state.answer.inverse_current = nil
				helpers.assert_eq(layout.plan_current(plan), false, bad[1] .. ": a later yes revives nothing")
				helpers.assert_eq(layout.plan_view(plan), nil, bad[1])
			end)
		end
	end)

	helpers.it("passes on whether only the cached state may be read", function()
		Session.with_session({}, function(layout, state)
			layout.refresh()
			local _, _, plan = layout.plan("A")
			take(state)
			helpers.assert_eq(layout.plan_current(plan, true), true)
			helpers.assert_eq(layout.plan_current(plan), true)
			helpers.assert_eq(take(state), { "inverse_current true", "inverse_current" })
		end)
	end)

	helpers.it("refuses a table whose capture was replaced, or that was replaced during its check", function()
		for _, name in ipairs({ "inverse_table", "inverse_current" }) do
			Session.with_session({}, function(layout, state, capture)
				layout.refresh()
				take(state)
				local own = capture[name]
				capture[name] = function() return true end
				helpers.assert_eq(layout.source(), nil, name)
				helpers.assert_eq(take(state), {}, "a foreign capture is not asked")
				capture[name] = own
				helpers.assert_eq(layout.source(), nil, name .. ": its return revives nothing")
			end)
		end
		Session.with_session({}, function(layout, state)
			layout.refresh()
			local _, _, plan = layout.plan("A")
			state.on.inverse_current = function() layout._set_table_for_test(Session.rows(60)) end
			helpers.assert_eq(layout.plan_current(plan), false)
			helpers.assert_eq(layout.is_ready(), true, "the newer table is untouched")
		end)
	end)

	helpers.it("asks no capture about a table given directly", function()
		Session.with_session({}, function(layout, state)
			layout._set_table_for_test(Session.rows(3))
			helpers.assert_eq(layout.resolve("!").keycode, 33)
			helpers.assert_eq(state.trace, {})
		end)
	end)
end

local function renewal()
	helpers.it("renews a revoked X11 table through a fresh, twice checked receipt", function()
		with_revoked({}, function(layout, state)
			helpers.assert_eq(layout.resolve("A").keycode, 165)
			helpers.assert_eq(take(state), RENEWAL)
			helpers.assert_eq(layout.resolve("A").keycode, 165)
			helpers.assert_eq(take(state), { "inverse_current" }, "a current table is not renewed again")
		end)
	end)

	helpers.it("answers no lookup made inside a renewal, and finishes it", function()
		with_revoked({}, function(layout, state)
			local nested = "not asked"
			state.on.inverse_receipt_group = function()
				state.on.inverse_receipt_group = nil
				nested = layout.resolve("A")
			end
			helpers.assert_eq(layout.resolve("A").keycode, 165)
			helpers.assert_nil(nested)
		end)
	end)

	helpers.it("types nothing when a renewal fails, and renews at the next request", function()
		local cases = {}
		for _, bad in ipairs(BAD_TABLES) do
			cases[#cases + 1] = { "table: " .. bad[1], function(state) state.answer.inverse_retarget = bad[2] end, 2 }
		end
		cases[#cases + 1] = { "table: a proxy", function(state)
			state.answer.inverse_retarget = function() return setmetatable(Session.rows(60), {}), nil, {} end
		end, 2 }
		cases[#cases + 1] = { "table: a text", function(state) state.answer.inverse_retarget = answers("rows", nil, {}) end, 2 }
		for _, bad in ipairs(BAD_CHECKS) do
			cases[#cases + 1] = { "check: " .. bad[1], function(state) nth_check(state, 2, bad[2]) end, 4 }
			cases[#cases + 1] = { "last check: " .. bad[1], function(state) nth_check(state, 3, bad[2]) end, 5 }
		end
		for _, case in ipairs(cases) do
			with_revoked({}, function(layout, state)
				case[2](state)
				helpers.assert_eq(layout.resolve("A"), nil, case[1])
				helpers.assert_eq(#take(state), case[3], case[1] .. ": no step after the failed one")
				state.answer = {}
				helpers.assert_eq(layout.resolve("A").keycode, 165, case[1] .. ": the next request renews")
			end)
		end
	end)

	helpers.it("never renews outside an automatic X11 selection", function()
		with_revoked({}, function(layout, state)
			require("core.ui.engine.display_server")._set_for_test("wayland", "")
			helpers.assert_eq(layout.resolve("A"), nil)
			helpers.assert_eq(take(state), { "inverse_current" })
		end)
		Session.with_session({ files = { ["/keymap"] = Session.TEXT } }, function(layout, state)
			helpers.assert_eq(layout.refresh("/keymap"), true)
			take(state)
			state.live = nil
			helpers.assert_eq(layout.resolve("A"), nil, "an override is the user's choice")
			helpers.assert_eq(take(state), { "inverse_current" })
		end)
		Session.with_session({}, function(layout, state)
			helpers.assert_eq(layout.resolve("A"), nil)
			helpers.assert_eq(state.trace, {}, "nothing to renew before a first resolution")
		end)
	end)
end

--- Replacements of what a renewal relies on, each undone by the session.
local function replacements(layout, capture)
	local Display = require("core.ui.engine.display_server")
	local names = { "keyboard_layout", "xkb_capture" }
	local list = { { "the selection", function() layout._set_table_for_test(nil) end } }
	for _, name in ipairs(names) do
		local module = "layouts.adapters." .. name
		local old = package.loaded[module]
		list[#list + 1] = { module, function() package.loaded[module] = {} end, function() package.loaded[module] = old end }
	end
	local old_display, old_is_x11 = package.loaded["core.ui.engine.display_server"], Display.is_x11
	list[#list + 1] = { "the display module", function() package.loaded["core.ui.engine.display_server"] = {} end,
		function() package.loaded["core.ui.engine.display_server"] = old_display end }
	list[#list + 1] = { "is_x11", function() Display.is_x11 = function() return true end end,
		function() Display.is_x11 = old_is_x11 end }
	for _, name in ipairs({ "inverse_retarget", "inverse_table", "inverse_current" }) do
		list[#list + 1] = { name, function() capture[name] = function() return true end end }
	end
	return list
end

local function renewal_overtaken()
	helpers.it("drops a renewal when anything it relies on is replaced meanwhile", function()
		for position = 1, 8 do
			with_revoked({}, function(layout, state, capture)
				local replacement = replacements(layout, capture)[position]
				state.on.inverse_retarget = replacement[2]
				local hit = layout.resolve("A")
				local steps = take(state)
				if replacement[3] then replacement[3]() end
				helpers.assert_eq(hit, nil, replacement[1])
				helpers.assert_eq(steps, { RENEWAL[1], RENEWAL[2] }, replacement[1])
			end)
		end
	end)

	helpers.it("drops a renewal whose selection changes at any step", function()
		for step = 1, 3 do
			with_revoked({}, function(layout, state)
				local seen = 0
				state.answer.inverse_current = function(receipt)
					seen = seen + 1
					local current = receipt == state.live
					if seen == step then layout._set_table_for_test(Session.rows(60, 200)) end
					return current
				end
				helpers.assert_eq(layout.resolve("A"), nil, "step " .. step)
				helpers.assert_eq(#take(state), ({ 1, 4, 5 })[step], "nothing more is asked after step " .. step)
				helpers.assert_eq(layout.resolve("A").keycode, 265, "the newer selection stays")
			end)
		end
	end)
end

local function republication()
	helpers.it("publishes the reset capture's table through a fresh, twice checked receipt", function()
		with_revoked({}, function(layout, state)
			helpers.assert_eq(layout.publish_current_capture(), true)
			helpers.assert_eq(take(state), REPUBLICATION)
			helpers.assert_eq(layout.resolve("A").keycode, 165)
			helpers.assert_eq(take(state), { "inverse_current" }, "the published table needs no renewal")
			helpers.assert_eq(layout.publish_current_capture(), true)
			helpers.assert_eq(take(state), { "inverse_current" }, "a current table needs no republication")
		end)
	end)

	helpers.it("asks for the desktop's acknowledgement only on an automatic X11 source", function()
		for _, case in ipairs({ { { "x11", "" }, "/keymap" }, { { "wayland", "sway" }, nil } }) do
			Session.with_session({ session = case[1], files = { ["/keymap"] = Session.TEXT },
				answers = { { "dump-keymap-wayland", Session.TEXT } } }, function(layout, state)
				helpers.assert_eq(layout.refresh(case[2]), true)
				state.live = nil
				take(state)
				helpers.assert_eq(layout.publish_current_capture(case[2]), true)
				helpers.assert_eq(take(state)[2], "inverse_republish false")
			end)
		end
	end)

	helpers.it("keeps a current table when the capture cannot republish", function()
		Session.with_session({ missing = "inverse_republish" }, function(layout, state)
			helpers.assert_eq(layout.refresh(), true)
			take(state)
			helpers.assert_eq(layout.publish_current_capture(), false)
			helpers.assert_eq(take(state), {})
			helpers.assert_eq(layout.is_ready(), true)
		end)
	end)

	helpers.it("has nothing to publish without a table of its own, or for another override", function()
		Session.with_session({}, function(layout, state)
			helpers.assert_eq(layout.publish_current_capture(), false)
			layout._set_table_for_test(Session.rows(60))
			helpers.assert_eq(layout.publish_current_capture(), false)
			helpers.assert_eq(layout.is_ready(), true)
			helpers.assert_eq(state.trace, {})
		end)
		with_revoked({}, function(layout, state)
			helpers.assert_eq(layout.publish_current_capture("/other"), false)
			helpers.assert_eq(take(state), {})
		end)
	end)
end

local function republication_failures()
	helpers.it("drops the old table for good when the reset capture offers none", function()
		for _, bad in ipairs(BAD_TABLES) do
			with_revoked({}, function(layout, state, _, old)
				state.answer.inverse_republish = bad[2]
				helpers.assert_eq(layout.publish_current_capture(), false, bad[1])
				helpers.assert_eq(take(state), { REPUBLICATION[1], REPUBLICATION[2] }, bad[1])
				state.live = old
				helpers.assert_eq(layout.is_ready(), false, bad[1] .. ": the table before the reset is gone")
			end)
		end
	end)

	helpers.it("publishes nothing a check does not confirm", function()
		for position = 2, 3 do
			for _, bad in ipairs(BAD_CHECKS) do
				with_revoked({}, function(layout, state)
					nth_check(state, position, bad[2])
					helpers.assert_eq(layout.publish_current_capture(), false, bad[1])
					helpers.assert_eq(#take(state), position + 1, bad[1])
				end)
			end
		end
	end)

	helpers.it("goes on when the check of the old receipt raises", function()
		with_revoked({}, function(layout, state)
			nth_check(state, 1, function() error("retired") end)
			helpers.assert_eq(layout.publish_current_capture(), true)
			helpers.assert_eq(take(state), REPUBLICATION)
		end)
	end)

	helpers.it("leaves a selection made meanwhile alone, at any step", function()
		for step = 1, 3 do
			with_revoked({}, function(layout, state)
				nth_check(state, step, function()
					layout._set_table_for_test(Session.rows(60, 200))
					return step ~= 1
				end)
				helpers.assert_eq(layout.publish_current_capture(), false, "check " .. step)
				helpers.assert_eq(#take(state), ({ 1, 3, 4 })[step], "check " .. step)
				helpers.assert_eq(layout.resolve("A").keycode, 265, "check " .. step)
			end)
		end
		with_revoked({}, function(layout, state)
			state.on.logged_success = function() layout._set_table_for_test(Session.rows(60, 200)) end
			helpers.assert_eq(layout.publish_current_capture(), false, "selected by whoever reads the log")
			helpers.assert_eq(#take(state), 3, "the last check is not asked")
			helpers.assert_eq(layout.resolve("A").keycode, 265)
		end)
		with_revoked({}, function(layout, state)
			state.on.inverse_republish = function() layout._set_table_for_test(Session.rows(60, 200)) end
			state.answer.inverse_republish = answers(nil, "refused")
			helpers.assert_eq(layout.publish_current_capture(), false)
			helpers.assert_eq(layout.resolve("A").keycode, 265, "a refusal does not erase the newer table")
		end)
	end)

	helpers.it("refuses a capture whose issuing functions were replaced", function()
		for _, name in ipairs({ "inverse_table", "inverse_current", "inverse_republish" }) do
			with_revoked({}, function(layout, state, capture)
				capture[name] = function() return true end
				helpers.assert_eq(layout.publish_current_capture(), false, name)
				helpers.assert_eq(take(state), {}, name)
			end)
		end
	end)
end

helpers.describe("keyboard_layout: currency of the table", currency)
helpers.describe("keyboard_layout: renewal of a revoked table", renewal)
helpers.describe("keyboard_layout: a renewal overtaken", renewal_overtaken)
helpers.describe("keyboard_layout: republication after a capture reset", republication)
helpers.describe("keyboard_layout: a republication that fails", republication_failures)

return true
