--- tests/unit/core/ui/tooltip_behaviour/facade/test_facade_transactions.lua

--- ==============================================================================
--- MODULE: Tooltip Facade Surface Transactions
--- DESCRIPTION:
--- Drives core.ui.ui.tooltip over two recording owners of the shared canvas:
--- what each call asks of them, what it answers when one refuses, and what
--- happens when an owner calls back into the facade in the middle of a call.
---
--- WHY:
--- The facade's promise is its answer: a hide reported complete under a live
--- paint, or a stale tail painting over its successor, shows only in the exact
--- sequence of calls. test_facade_ownership.lua covers the reported incidents;
--- these are the remaining edges of the same transaction rules.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_facade_world")

local TAG = "tooltip"
local with_facade, once = World.run, World.once

helpers.describe("tooltip facade: hide", function()
	helpers.it("hides both owners and answers whether both are stopped", function()
		for _, case in ipairs({ { true, true, true }, { false, true, false }, { true, false, false }, { 1, true, false },
			{ true, 1, false } }) do
			with_facade(function(facade, world)
				world.answers["llm.hide"], world.answers["hot.hide"] = case[1], case[2]
				helpers.assert_eq(facade.hide(), case[3])
				helpers.assert_eq(world.take(), { "llm.hide", "hot.hide" })
			end)
		end
	end)

	helpers.it("hands a session's hide its identity and a live ownership predicate", function()
		with_facade(function(facade, world)
			local owned
			world.hooks["llm.hide_session"] = function(session, owns) owned = { session, owns(), type(owns) } end
			helpers.assert_eq(facade.hide("session"), true)
			helpers.assert_eq(owned, { "session", true, "function" })
			helpers.assert_eq(world.take(), { "llm.hide_session", "hot.hide" })
			world.answers["llm.hide_session"] = false
			helpers.assert_eq(facade.hide("session"), false)
			world.llm.hide_session = nil
			world.take()
			helpers.assert_eq(facade.hide("session"), false)
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("touches nothing for a caller that no longer owns its request", function()
		with_facade(function(facade, world)
			for _, guard in ipairs({ function() return false end, function() return 1 end, function() error("gone") end }) do
				helpers.assert_eq(facade.hide(nil, guard), false)
			end
			helpers.assert_eq(world.errors, {}, "a refused request is no failed surface")
			helpers.assert_eq(facade.hide(nil, function() facade.hide(); return true end), false,
				"a guard that let another operation in has lost its turn")
			helpers.assert_eq(world.take(), { "llm.hide", "hot.hide" })
			helpers.assert_eq(facade.hide(nil, "guard"), true, "only a function is a guard")
			world.take()
			local asked = 0
			helpers.assert_eq(facade.hide(nil, function() asked = asked + 1; return asked == 1 end), false)
			helpers.assert_eq(world.take(), {}, "a request lost right after its admission touches nothing")
		end)
	end)

	helpers.it("stops at the owner during which the request was lost", function()
		for _, case in ipairs({ { "llm.hide", { "llm.hide" } }, { "hot.hide", { "llm.hide", "hot.hide" } } }) do
			with_facade(function(facade, world)
				local live = true
				world.hooks[case[1]] = function() live = false end
				helpers.assert_eq(facade.hide(nil, function() return live end), false)
				helpers.assert_eq(world.take(), case[2])
				helpers.assert_eq(#world.errors, 1, "an unrepaired surface is reported")
				helpers.assert_eq(world.errors[1][1], TAG)
			end)
		end
	end)

	helpers.it("answers false and reports an owner that raises", function()
		with_facade(function(facade, world)
			world.hooks["llm.hide"] = function() error("native hide") end
			helpers.assert_eq(facade.hide(), false)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_contains(world.errors[1][3], "native hide")
			world.hooks["llm.hide"] = nil
			helpers.assert_eq(facade.hide(), true, "the boundary is left again")
		end)
	end)
end)

helpers.describe("tooltip facade: hide (2)", function()
	helpers.it("refuses a second plain hide from inside an operation, not a session's", function()
		with_facade(function(facade, world)
			local answers = {}
			once(world, "llm.hide", function()
				answers[1] = facade.hide()
				answers[2] = facade.hide("session")
			end)
			helpers.assert_eq(facade.hide(), false)
			helpers.assert_eq(answers, { false, true })
			-- The session's hide committed last, so it is what the outer tail replays.
			helpers.assert_eq(world.take(), { "llm.hide", "llm.hide_session", "hot.hide", "llm.hide_session", "hot.hide" })
			helpers.assert_eq(world.errors, {})
		end)
	end)
end)

helpers.describe("tooltip facade: show", function()
	local shows = {
		{ method = "show", call = "hot.show", args = { "text", false, true, "tint" } },
		{ method = "show_stacked", call = "hot.show_stacked", args = { { "row" }, true } },
	}

	for _, case in ipairs(shows) do
		helpers.it(case.method .. " replaces the predictions and publishes only an exact success", function()
			with_facade(function(facade, world)
				local published = 0
				facade.set_on_show_callback(function() published = published + 1; return true end)
				helpers.assert_eq(facade[case.method](table.unpack(case.args)), true)
				helpers.assert_eq(world.last, table.pack(table.unpack(case.args)))
				helpers.assert_eq(world.take(), { "llm.hide", case.call })
				world.answers[case.call] = 1
				helpers.assert_eq(facade[case.method](table.unpack(case.args)), false)
				helpers.assert_eq(published, 1)
				world.answers["llm.hide"] = false
				world.take()
				helpers.assert_eq(facade[case.method](table.unpack(case.args)), false)
				helpers.assert_eq(world.take(), { "llm.hide" })
			end)
		end)
	end

	helpers.it("takes the surface back when its callback does not commit", function()
		for _, callback in ipairs({ function() return false end, function() return 1 end, function() error("no trap") end }) do
			with_facade(function(facade, world)
				facade.set_on_show_callback(callback)
				helpers.assert_eq(facade.show("a", false, true), false)
				helpers.assert_eq(world.take(), { "llm.hide", "hot.show", "llm.hide", "hot.hide_forced" })
				helpers.assert_eq(#world.errors, 1)
				world.answers["hot.hide_forced"] = false
				helpers.assert_eq(facade.show("a", false, true), false)
				helpers.assert_eq(#world.errors, 3, "a cleanup that did not commit is reported too")
			end)
		end
	end)

	helpers.it("leaves alone what its failing callback showed in its place", function()
		for _, answer in ipairs({ true, false }) do
			with_facade(function(facade, world)
				local nested = false
				facade.set_on_show_callback(function()
					if nested then return true end
					nested = true
					helpers.assert_eq(facade.show("next", false, true), true)
					return answer
				end)
				helpers.assert_eq(facade.show("a", false, true), false)
				helpers.assert_eq(world.take(), { "llm.hide", "hot.show", "llm.hide", "hot.show" })
			end)
		end
	end)

	helpers.it("is no longer current once its callback hid or replaced the surface", function()
		with_facade(function(facade, world)
			facade.set_on_show_callback(function() return facade.hide() end)
			helpers.assert_eq(facade.show("a", false, true), false)
			facade.set_on_show_callback(function() facade.hide(); return false end)
			world.take()
			helpers.assert_eq(facade.show("a", false, true), false)
			helpers.assert_eq(world.take(), { "llm.hide", "hot.show", "llm.hide", "hot.hide" })
		end)
	end)

	helpers.it("forgets a callback that is no function", function()
		with_facade(function(facade)
			facade.set_on_show_callback(function() return false end)
			facade.set_on_show_callback(nil)
			helpers.assert_eq(facade.show("a", false, true), true)
			facade.set_on_show_callback("callback")
			helpers.assert_eq(facade.show("a", false, true), true)
		end)
	end)
end)

helpers.describe("tooltip facade: loading and predictions", function()
	helpers.it("show_loading replaces the predictions in the exact owner order", function()
		with_facade(function(facade, world)
			local published = 0
			facade.set_on_show_callback(function() published = published + 1; return true end)
			helpers.assert_eq(facade.show_loading("wait", true, "tint"), true)
			helpers.assert_eq(world.take(), { "llm.hide", "hot.show_loading" })
			helpers.assert_eq(world.last, table.pack("wait", true, "tint"))
			helpers.assert_eq(published, 1)
			world.answers["hot.show_loading"] = 1
			helpers.assert_eq(facade.show_loading("wait", true), false)
			world.take()
			world.answers["llm.hide"] = false
			helpers.assert_eq(facade.show_loading("wait", true), false)
			helpers.assert_eq(world.take(), { "llm.hide" })
			helpers.assert_eq(published, 1)
		end)
	end)

	helpers.it("show_loading is no success once its callback showed a preview instead", function()
		with_facade(function(facade)
			local nested = false
			facade.set_on_show_callback(function()
				if not nested then nested = true; facade.show("preview", false, true) end
				return true
			end)
			helpers.assert_eq(facade.show_loading("wait", true), false)
		end)
	end)

	helpers.it("show_predictions keeps the loading pixels and hides what failed to draw", function()
		with_facade(function(facade, world)
			helpers.assert_eq(facade.show_predictions({ "p" }, 1, true), true)
			helpers.assert_eq(world.take(), { "hot.dismiss_silent", "llm.show_predictions" })
			world.answers["llm.show_predictions"] = 1
			helpers.assert_eq(facade.show_predictions({ "p" }, 1, true), false)
			helpers.assert_eq(world.take(), { "hot.dismiss_silent", "llm.show_predictions", "hot.hide_forced" })
			world.answers["hot.dismiss_silent"] = false
			helpers.assert_eq(facade.show_predictions({ "p" }, 1, true), false)
			helpers.assert_eq(world.take(), { "hot.dismiss_silent" })
		end)
	end)

	helpers.it("a request lost while its predictions draw hides nothing of its successor", function()
		for _, case in ipairs({
			{ "hot.dismiss_silent", { "hot.dismiss_silent" } },
			{ "llm.show_predictions", { "hot.dismiss_silent", "llm.show_predictions" } },
		}) do
			with_facade(function(facade, world)
				local live = true
				world.answers["llm.show_predictions"] = false
				world.hooks[case[1]] = function() live = false end
				helpers.assert_eq(facade.show_predictions({ "p" }, 1, true, nil, nil, nil, nil, nil, nil, 1, "id",
					function() return live end), false)
				helpers.assert_eq(world.take(), case[2])
			end)
		end
	end)

	helpers.it("a request lost while it is published is no success", function()
		with_facade(function(facade)
			local live = true
			facade.set_on_show_callback(function() live = false; return true end)
			local args = { { "p" }, 1, true, nil, nil, nil, nil, nil, nil, 1, "id", function() return live end }
			helpers.assert_eq(facade.show_predictions(table.unpack(args, 1, 12)), false)
			live = true
			facade.set_on_show_callback(function() return false end)
			helpers.assert_eq(facade.show_predictions(table.unpack(args, 1, 12)), false)
			facade.set_on_show_callback(nil)
			helpers.assert_eq(facade.show_predictions(table.unpack(args, 1, 12)), true)
		end)
	end)
end)

helpers.describe("tooltip facade: loading and predictions (2)", function()
	helpers.it("keeps the hotstring rows while the two are shown together", function()
		with_facade(function(facade, world)
			facade.set_shared_hotstring_stack(true)
			world.take()
			helpers.assert_eq(facade.show_loading("wait", true), true)
			helpers.assert_eq(world.take(), { "hot.has_visible_rows" }, "the rows stand for the spinner")
			helpers.assert_eq(facade.show_predictions({ "p" }, 1, true), true)
			helpers.assert_eq(world.take(), { "hot.has_visible_rows", "llm.show_predictions" })
			world.answers["hot.has_visible_rows"] = false
			helpers.assert_eq(facade.show_loading("wait", true), true)
			helpers.assert_eq(world.take(), { "hot.has_visible_rows", "llm.hide", "hot.show_loading" })
			world.answers["hot.has_visible_rows"] = nil
			facade.set_shared_hotstring_stack(false)
			world.take()
			helpers.assert_eq(facade.show_predictions({ "p" }, 1, true), true)
			helpers.assert_eq(world.take(), { "hot.dismiss_silent", "llm.show_predictions" })
		end)
	end)

	helpers.it("places the suggestions and lends the canvas only while shared for an exact true", function()
		with_facade(function(facade, world)
			local below, owner
			world.hooks["renderer.set_stack_below_hotstring"] = function(value) below = value end
			world.hooks["hot.set_standard_canvas_owner"] = function(predicate) owner = predicate end
			facade.set_shared_hotstring_stack(true)
			helpers.assert_eq(below, true)
			helpers.assert_eq(owner(), true)
			for _, answer in ipairs({ false, 1 }) do
				world.answers["llm.is_visible"] = answer
				helpers.assert_eq(owner(), false)
			end
			facade.set_shared_hotstring_stack(1)
			helpers.assert_eq({ below, owner }, { false, nil })
		end)
	end)
end)

helpers.describe("tooltip facade: the runtime guard", function()
	helpers.it("closes every interactive call for anything but an exact true", function()
		for _, guard in ipairs({ function() return false end, function() return 1 end, function() error("stale") end }) do
			with_facade(function(facade, world)
				facade.set_runtime_guard(guard)
				helpers.assert_true(rawequal(world.last[1], guard))
				helpers.assert_eq(world.take(), { "llm.set_runtime_guard" })
				helpers.assert_eq({ facade.navigate(1), facade.reset_llm_timer(), facade.set_chain_start(1),
					facade.mark_chain_complete(), facade.show_loading("a", true), facade.show_predictions({}, 1, true) },
					{ false, false, false, false, false, false })
				helpers.assert_nil(facade.get_current_index())
				helpers.assert_eq(world.take(), {})
				helpers.assert_eq(facade.show("a", false, true), true, "a hotstring preview is not guarded")
			end)
		end
	end)

	helpers.it("opens again for no guard, and works without the prediction owner's own", function()
		with_facade(function(facade, world)
			facade.set_runtime_guard(function() return false end)
			facade.set_runtime_guard("guard")
			helpers.assert_eq(world.last[1](), true, "the prediction owner gets the open default")
			helpers.assert_eq(facade.navigate(1), true)
			world.llm.set_runtime_guard = nil
			facade.set_runtime_guard(function() return false end)
			helpers.assert_eq(facade.navigate(1), false)
		end)
	end)
end)

helpers.describe("tooltip facade: a captured cleanup", function()
	helpers.it("hides what was on screen when it was captured", function()
		with_facade(function(facade, world)
			facade.show("a", false, true)
			local cleanup = facade.capture_cleanup()
			world.take()
			helpers.assert_eq(cleanup(), true)
			helpers.assert_eq(world.take(), { "llm.hide", "hot.hide" })
			helpers.assert_eq(cleanup(), false, "the hide it made is a newer surface")
			helpers.assert_eq(world.take(), {})
		end)
	end)

	helpers.it("leaves a surface published or hidden since", function()
		with_facade(function(facade, world)
			for _, change in ipairs({ function() facade.show("b", false, true) end, function() facade.hide() end }) do
				local cleanup = facade.capture_cleanup()
				change()
				world.take()
				helpers.assert_eq(cleanup(), false)
				helpers.assert_eq(world.take(), {})
			end
		end)
	end)

	helpers.it("stops when a show is published from inside it", function()
		with_facade(function(facade, world)
			local cleanup = facade.capture_cleanup()
			once(world, "llm.hide", function() facade.show("b", false, true) end)
			helpers.assert_eq(cleanup(), false)
			helpers.assert_eq(world.take(), { "llm.hide", "llm.hide", "hot.show" })
		end)
	end)
end)

helpers.describe("tooltip facade: what it only passes on", function()
	helpers.it("hands arguments and answers through unchanged", function()
		local cases = {
			{ "setup", "config.setup", { "p" }, false }, { "set_timeout", "config.set_timeout", { 3 }, false },
			{ "set_llm_timeout", "config.set_llm_timeout", { 4 }, false },
			{ "set_colorization_enabled", "config.set_colorization_enabled", { true }, false },
			{ "set_category_glyphs_enabled", "config.set_category_glyphs_enabled", { true }, false },
			{ "set_announcements_enabled", "config.set_announcements_enabled", { true }, false },
			{ "set_accent_color", "config.set_accent_color", { "key", "color" }, false },
			{ "tint", "config.tint", { "key" }, true }, { "glyph", "config.glyph", { "key" }, true },
			{ "navigate", "llm.navigate", { -1 }, true }, { "get_current_index", "llm.get_current_index", {}, true },
			{ "reset_llm_timer", "llm.reset_timer", {}, true }, { "set_chain_start", "llm.set_chain_start", { 5 }, true },
			{ "mark_chain_complete", "llm.mark_chain_complete", {}, true },
			{ "set_navigate_callback", "llm.set_navigate_callback", { "cb" }, false },
			{ "set_accept_callback", "llm.set_accept_callback", { "cb" }, false },
			{ "set_cancel_callback", "llm.set_cancel_callback", { "cb" }, false },
			{ "set_enter_validates", "llm.set_enter_validates", { true }, false },
			{ "make_diff_styled", "llm.make_diff_styled", { "a", "b", "c" }, true },
			{ "is_llm_visible", "llm.is_visible", {}, true }, { "is_hotstring_visible", "hot.is_visible", {}, true },
			{ "has_visible_hotstring_lease", "hot.has_visible_lease", { "token" }, true },
			{ "has_visible_hotstring_rows", "hot.has_visible_rows", {}, true },
		}
		with_facade(function(facade, world)
			for _, case in ipairs(cases) do
				local method, call, args, answers = table.unpack(case)
				world.answers[call] = "answer"
				local results = table.pack(facade[method](table.unpack(args)))
				helpers.assert_eq(world.take(), { call }, method)
				helpers.assert_eq(world.last, table.pack(table.unpack(args)), method)
				helpers.assert_eq(results, answers and table.pack("answer") or table.pack(), method)
			end
		end)
	end)

	helpers.it("is visible as soon as one owner is", function()
		for _, case in ipairs({ { true, true, true }, { true, false, true }, { false, true, true }, { false, false, false } }) do
			with_facade(function(facade, world)
				world.answers["llm.is_visible"], world.answers["hot.is_visible"] = case[1], case[2]
				helpers.assert_eq(facade.is_visible(), case[3])
			end)
		end
	end)
end)

return true
