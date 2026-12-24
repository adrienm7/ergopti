--- tests/unit/layouts/adapters/input_source/test_keyboard_layout_refresh.lua

--- ==============================================================================
--- MODULE: Keyboard Layout — one resolution, step by step
--- DESCRIPTION:
--- Resolving the layout loads the capture, follows the desktop's active layout,
--- takes the injection table and proves it current. A step that fails must
--- leave no layout rather than the previous or a half-built one, and a layout
--- selected while a resolution runs must win over it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.layouts.adapters.keyboard_layout_scripted_fixture")

local with_session, take = Session.with_session, Session.take_trace
local X11_STEPS = { "load", "inverse_table true", "inverse_receipt_group", "inverse_current" }

--- The first `count` steps of an X11 resolution.
local function steps_until(count)
	local steps = {}
	for index = 1, count do steps[index] = X11_STEPS[index] end
	return steps
end

local function nothing_loaded(layout, label)
	helpers.assert_eq(layout.is_ready(), false, label)
	helpers.assert_eq(layout.resolve("A"), nil, label)
	helpers.assert_eq(layout.source(), nil, label)
	helpers.assert_eq(layout.layout_name(), nil, label)
	helpers.assert_eq(layout.base_symbol(16), nil, label)
end

local function success()
	helpers.it("publishes the table, the labels and the name of the active group", function()
		with_session({}, function(layout, state)
			helpers.assert_eq(layout.refresh(), true)
			helpers.assert_eq(take(state), X11_STEPS)
			helpers.assert_eq(layout.resolve("A"), { keycode = 65, level = 1, mods = {} })
			helpers.assert_eq(layout.source(), Session.NATIVE)
			helpers.assert_eq(layout.layout_name(), "French")
			helpers.assert_eq(layout.base_symbol(16), { text = "a", dead = false })
			state.answer.inverse_receipt_group = function() return 2 end
			helpers.assert_eq(layout.refresh(), true)
			helpers.assert_eq(layout.layout_name(), "English (US)")
			helpers.assert_eq(layout.base_symbol(16), { text = "q", dead = false })
			helpers.assert_eq({ state.logged.warn, state.logged.error }, { 0, 0 })
		end)
	end)

	helpers.it("names no layout once the desktop revoked its keymap", function()
		with_session({}, function(layout, state)
			layout.refresh()
			state.live = nil
			helpers.assert_eq(layout.layout_name(), nil)
			helpers.assert_eq(layout.source(), nil)
		end)
	end)

	helpers.it("asks nothing about what cannot be a character", function()
		with_session({}, function(layout, state)
			layout.refresh()
			take(state)
			helpers.assert_eq(layout.resolve(""), nil)
			helpers.assert_eq(layout.resolve(5), nil)
			helpers.assert_eq(take(state), {})
		end)
	end)

	helpers.it("requires the desktop's acknowledgement only for an X11 session's own keymap", function()
		local dump = { { "dump-keymap-wayland", Session.TEXT } }
		for _, case in ipairs({
			{ { "x11", "" }, nil, "inverse_table true" }, { { "wayland", "sway" }, nil, "inverse_table false" },
			{ { "x11", "" }, "/keymap", "inverse_table false" },
		}) do
			with_session({ session = case[1], answers = dump, files = { ["/keymap"] = Session.TEXT } }, function(layout, state)
				helpers.assert_eq(layout.refresh(case[2]), true)
				helpers.assert_eq(state.trace[2], case[3])
				helpers.assert_eq(state.closed, case[2] and 1 or 0, "the keymap file is closed")
			end)
		end
	end)
end

local function failures()
	local function answers(...)
		local results = { ... }
		return function() return results[1], results[2], results[3] end
	end
	local cases = {
		{ "the capture refuses the keymap", "load", answers(false, "bad"), 1 },
		{ "the table cannot be enumerated", "inverse_table", answers(nil, "bad"), 2 },
		{ "the table has no receipt", "inverse_table", answers(Session.rows(90), "bad"), 2 },
		{ "a receipt has no table", "inverse_table", answers(nil, "bad", {}), 2 },
		{ "the table is too small", "inverse_table", answers(Session.rows(59), nil, {}), 2 },
		{ "the group is unknown", "inverse_receipt_group", answers(nil, "unknown"), 3 },
		{ "the receipt is stale", "inverse_current", answers(false), 4 },
		{ "the receipt check is not a yes", "inverse_current", answers(1), 4 },
		{ "the receipt check raises", "inverse_current", function() error("gone") end, 4 },
	}

	helpers.it("leaves no layout when a step fails, and recovers at the next resolution", function()
		for _, case in ipairs(cases) do
			with_session({}, function(layout, state)
				helpers.assert_eq(layout.refresh(), true)
				take(state)
				state.answer[case[2]] = case[3]
				helpers.assert_eq(layout.refresh(), false, case[1])
				helpers.assert_eq(take(state), steps_until(case[4]), case[1] .. ": no step after the failed one")
				nothing_loaded(layout, case[1])
				state.answer[case[2]] = nil
				helpers.assert_eq(layout.refresh(), true, case[1])
			end)
		end
	end)

	helpers.it("refuses a capture whose issuing functions were replaced", function()
		for _, name in ipairs({ "inverse_table", "inverse_current" }) do
			with_session({}, function(layout, state, capture)
				local foreign = 0
				capture[name] = function() foreign = foreign + 1 return Session.rows(90), nil, {} end
				helpers.assert_eq(layout.refresh(), false, name)
				helpers.assert_eq(take(state), { "load" }, name)
				helpers.assert_eq(foreign, 0, name)
			end)
			with_session({}, function(layout, state, capture)
				state.on.inverse_receipt_group = function() capture[name] = function() return true end end
				helpers.assert_eq(layout.refresh(), name == "inverse_table", name .. " replaced after the enumeration")
				helpers.assert_eq(layout.is_ready(), false, name .. ": a foreign capture proves nothing")
			end)
		end
	end)

	helpers.it("says once that no keymap can be had, until one was", function()
		with_session({ native = false }, function(layout, state)
			helpers.assert_eq(layout.refresh(), false)
			helpers.assert_eq(layout.refresh(), false)
			helpers.assert_eq(state.logged.error, 1, "a daemon retrying must not fill the log")
			nothing_loaded(layout, "no keymap")
			helpers.assert_eq(state.trace, {}, "nothing to load")
			state.native = Session.TEXT
			helpers.assert_eq(layout.refresh(), true)
			state.native = false
			helpers.assert_eq(layout.refresh(), false)
			helpers.assert_eq(state.logged.error, 2, "a keymap lost again is news")
			for index, seam in ipairs({ "_set_table_for_test", "_load_keymap_for_test" }) do
				layout[seam](nil)
				helpers.assert_eq(layout.refresh(), false)
				helpers.assert_eq(state.logged.error, 2 + index, seam .. " starts afresh")
			end
		end)
	end)
end

local function overtaken()
	helpers.it("keeps a layout selected while a resolution runs, whatever step was running", function()
		for _, name in ipairs({ "load", "inverse_table", "inverse_receipt_group", "inverse_current" }) do
			for _, failing in ipairs({ false, true }) do
				with_session({}, function(layout, state)
					state.on[name] = function() layout._set_table_for_test(Session.rows(60, 100)) end
					if failing then state.answer[name] = function() return nil, "refused" end end
					helpers.assert_eq(layout.refresh(), false, name)
					helpers.assert_eq(layout.is_ready(), true, name)
					helpers.assert_eq(layout.resolve("A").keycode, 165, name .. ": the newer selection stays")
				end)
			end
		end
	end)

	helpers.it("lets the last of several nested selections win", function()
		local text = Session.TEXT
		for label, case in pairs({
			resolution = { function(layout) helpers.assert_eq(layout.refresh(), true) end, 65 },
			["resolution then table"] = { function(layout)
				layout.refresh()
				layout._set_table_for_test(Session.rows(60, 100))
			end, 165 },
			["keymap text"] = { function(layout) layout._load_keymap_for_test(text) end, 16 },
			["resolution then keymap text"] = { function(layout)
				layout.refresh()
				layout._load_keymap_for_test(text)
			end, 16 },
		}) do
			with_session({}, function(layout, state)
				state.on.load = function() case[1](layout) end
				helpers.assert_eq(layout.refresh(), false, label .. ": the outer resolution is over")
				helpers.assert_eq(layout.resolve("A").keycode, case[2], label)
			end)
		end
	end)

	helpers.it("runs no further step once overtaken", function()
		for index, name in ipairs({ "load", "inverse_table" }) do
			with_session({}, function(layout, state)
				state.on[name] = function() layout._set_table_for_test(nil) end
				helpers.assert_eq(layout.refresh(), false)
				helpers.assert_eq(take(state), steps_until(index))
			end)
		end
	end)

	helpers.it("keeps a layout selected while the dump tools find nothing", function()
		with_session({ session = { "wayland", "sway" } }, function(layout, state)
			state.answers = { { "dump-keymap-wayland", "", hook = function()
				layout._set_table_for_test(Session.rows(60, 100))
			end } }
			helpers.assert_eq(layout.refresh(), false)
			helpers.assert_eq(layout.resolve("A").keycode, 165)
		end)
	end)
end

local function reuse()
	helpers.it("does not resolve again a layout the desktop proves current", function()
		with_session({}, function(layout, state)
			helpers.assert_eq(layout.refresh(), true)
			take(state)
			helpers.assert_eq(layout.refresh_unless_current(), true)
			helpers.assert_eq(take(state), { "inverse_current", "inverse_receipt_watched" })
		end)
	end)

	helpers.it("resolves again whenever currency is not proven or an override is involved", function()
		local function resolved(path)
			return function(layout) helpers.assert_eq(layout.refresh(path), true) end
		end
		for _, case in ipairs({
			{ "nothing resolved yet", function() end },
			{ "a table without a receipt", function(layout) layout._set_table_for_test(Session.rows(60)) end },
			{ "a revoked receipt", function(layout, state) resolved()(layout); state.live = nil end },
			{ "an unwatched source", function(layout, state)
				resolved()(layout)
				state.answer.inverse_receipt_watched = function() return false end
			end },
			{ "a new override", resolved(), "/keymap" }, { "the same override", resolved("/keymap"), "/keymap" },
			{ "a removed override", resolved("/keymap") },
		}) do
			with_session({ files = { ["/keymap"] = Session.TEXT } }, function(layout, state)
				case[2](layout, state)
				take(state)
				helpers.assert_eq(layout.refresh_unless_current(case[3]), true, case[1])
				local loads = 0
				for _, step in ipairs(take(state)) do if step == "load" then loads = loads + 1 end end
				helpers.assert_eq(loads, 1, case[1])
				helpers.assert_eq(layout.source(), case[3] and "override" or Session.NATIVE, case[1])
			end)
		end
	end)

	helpers.it("reports a resolution it had to run and that failed", function()
		with_session({ native = false }, function(layout)
			helpers.assert_eq(layout.refresh_unless_current(), false)
		end)
	end)
end

helpers.describe("keyboard_layout: a resolution that succeeds", success)
helpers.describe("keyboard_layout: a resolution that fails", failures)
helpers.describe("keyboard_layout: a resolution overtaken", overtaken)
helpers.describe("keyboard_layout: a layout still current", reuse)

return true
