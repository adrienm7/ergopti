--- tests/unit/platform/system/test_tray_indicator_lifecycle_calls_mut.lua

--- ==============================================================================
--- MODULE: Tray indicator: the icon, the window and the extra item, call by call
--- DESCRIPTION:
--- The exact native conversation of the icon's creation and removal, of the
--- status window and of the second tray item (the WPM readout), on the accepted
--- path and on each refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Trace = require("tests.support.menu.native_trace_mut")
local World = require("tests.support.menu.indicator_world_mut")
local APP = require("core.text._generated.identifiers").product_names.app
local APP_ID = APP:lower()

local TAG = "[tray.adapters.appindicator] "

--- Compares two traces line by line.
--- @param actual table
--- @param expected table
local function assert_trace(actual, expected)
	helpers.assert_eq(Trace.difference(actual, expected), "none")
end

--- The lines building an empty root menu.
--- @param menu string
--- @return table
local function empty_menu(menu)
	return { "gtk_menu_new()", 'perf.trace("tray.fill")', 'perf.count("tray.rows", 0)', 'perf.count("tray.fills", nil)',
		'perf.done("tray.fill", 42, "branch root, 0 row(s)")', "gtk_widget_show(" .. menu .. ")" }
end

--- Joins lists of lines.
--- @param ... table
--- @return table
local function joined(...)
	local all = {}
	for _, lines in ipairs({ ... }) do
		for _, line in ipairs(lines) do all[#all + 1] = line end
	end
	return all
end




-- ==============================================
-- ==============================================
-- ======= 1/ The icon ==========================
-- ==============================================
-- ==============================================

helpers.describe("tray indicator lifecycle: the icon", function()
	helpers.it("(indicator-lifecycle) creates, shows, names and equips the icon once", function()
		World.run(nil, function(indicator, trace)
			helpers.assert_eq(indicator.is_live(), false)
			helpers.assert_eq(indicator.create(7, 8, 9, 10), true)
			assert_trace(trace.take(), joined(World.BIND_LINES, {
				'app_indicator_new("7", "8", 0)', "app_indicator_set_status(indicator#1, 1)",
				'app_indicator_set_icon_full(indicator#1, "8", "10")', 'app_indicator_set_title(indicator#1, "9")',
			}, empty_menu("menu#2"), { "app_indicator_set_menu(indicator#1, menu#2)",
				"success " .. TAG .. "Tray icon created (id=7)." }))
			helpers.assert_eq(indicator.is_live(), true)
			helpers.assert_eq(indicator.create("other", "icon", "title", "text"), true)
			assert_trace(trace.take(), {})
		end)
	end)

	helpers.it("(indicator-lifecycle) an empty or absent name and description are not sent", function()
		for _, text in ipairs({ "", false }) do
			World.run(nil, function(indicator, trace)
				indicator.create("id", "icon", text or nil, text or nil)
				helpers.assert_eq(trace.lines[#World.BIND_LINES + 3], "gtk_menu_new()")
			end)
		end
	end)

	helpers.it("(indicator-lifecycle) a refused icon is said and is not live", function()
		World.run({ refuse_indicator = true }, function(indicator, trace)
			helpers.assert_eq(indicator.create("id", "icon", "title", "text"), false)
			helpers.assert_eq(trace.lines[#trace.lines], "error " .. TAG .. "app_indicator_new returned nothing.")
			helpers.assert_eq(indicator.is_live(), false)
		end)
	end)

	helpers.it("(indicator-lifecycle) without an icon or a display nothing is sent", function()
		for _, world in ipairs({ {}, { no_display = true } }) do
			World.run(world, function(indicator, trace)
				indicator.is_available()
				trace.take()
				if world.no_display then helpers.assert_eq(indicator.create("id", "icon", "title", "text"), false) end
				helpers.assert_eq(indicator.set_menu({ { title = "Row" } }), false)
				helpers.assert_eq(indicator.set_icon("icon", "text"), false)
				indicator.destroy()
				assert_trace(trace.lines, {})
			end)
		end
	end)

	helpers.it("(indicator-lifecycle) a lost binding stops every call on a live icon", function()
		World.live(nil, function(indicator, trace)
			local handle = indicator.new_item("wpm", "icon", {})
			trace.take()
			indicator._set_binding_for_test(false)
			helpers.assert_eq(indicator.set_menu({}), false)
			helpers.assert_eq(indicator.set_icon("icon"), false)
			helpers.assert_eq(indicator.show_window("t", "x"), false)
			helpers.assert_nil(indicator.new_item("wpm", "icon", {}))
			helpers.assert_eq(indicator.update_item(handle, { icon = "a" }), false)
			helpers.assert_eq(indicator.remove_item(handle), false)
			helpers.assert_eq(indicator.wait_companion().begin(), nil)
			indicator.destroy()
			helpers.assert_eq(indicator.is_live(), true)
			assert_trace(trace.lines, {})
		end)
	end)

	helpers.it("(indicator-lifecycle) replaces the icon and its description", function()
		World.live(nil, function(indicator, trace)
			helpers.assert_eq(indicator.set_icon("paused.png", APP .. " (paused)"), true)
			helpers.assert_eq(indicator.set_icon(5, nil), true)
			helpers.assert_eq(indicator.set_icon("x", 6), true)
			assert_trace(trace.lines, { 'app_indicator_set_icon_full(indicator#1, "paused.png", "' .. APP .. ' (paused)")',
				'app_indicator_set_icon_full(indicator#1, "5", "")', 'app_indicator_set_icon_full(indicator#1, "x", "6")' })
		end)
	end)
end)

helpers.describe("tray indicator lifecycle: the icon", function()
	helpers.it("(indicator-lifecycle) destroy hides, releases and forgets the icon and its menu", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ { title = "Row", fn = function() trace.say("ran") end } })
			local row = trace.handles["item#3"]
			trace.take()
			indicator.destroy()
			assert_trace(trace.take(), { "app_indicator_set_status(indicator#1, 0)", "g_object_unref(indicator#1)",
				"info " .. TAG .. "Tray icon removed." })
			helpers.assert_eq(indicator.is_live(), false)
			World.emit(row, "activate")
			indicator.destroy()
			assert_trace(trace.take(), {})
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(trace.handles["menu#2"], "the released menu is not kept")
			helpers.assert_eq(indicator.create(APP_ID, "logo", "", ""), true)
			helpers.assert_eq(trace.lines[1], 'app_indicator_new("' .. APP_ID .. '", "logo", 0)')
		end)
	end)
end)




-- ==============================================
-- ==============================================
-- ======= 2/ The status window =================
-- ==============================================
-- ==============================================

helpers.describe("tray indicator lifecycle: the status window", function()

	--- The lines presenting an existing window.
	--- @param window string
	--- @param label string
	--- @param title string
	--- @param text string
	--- @return table
	local function presented(window, label, title, text)
		return { "gtk_window_set_title(" .. window .. ', "' .. title .. '")', "gtk_label_set_text(" .. label .. ', "' .. text .. '")',
			"gtk_widget_show_all(" .. window .. ")", "gtk_window_present(" .. window .. ")",
			"info " .. TAG .. "Status window shown (" .. title .. ")." }
	end

	helpers.it("(indicator-lifecycle) builds one centred, readable window and reuses it", function()
		World.live(nil, function(indicator, trace)
			helpers.assert_eq(indicator.show_window(1, 2), true)
			assert_trace(trace.take(), joined({
				"gtk_window_new(0)", 'gtk_window_set_title(window#3, "1")', "gtk_window_set_position(window#3, 1)",
				"gtk_window_set_default_size(window#3, 420, -1)", "gtk_container_set_border_width(window#3, 18)",
				'gtk_label_new("2")', "gtk_label_set_line_wrap(label#4, 1)", "gtk_label_set_max_width_chars(label#4, 60)",
				"gtk_label_set_selectable(label#4, 1)", "gtk_container_add(window#3, label#4)",
				'g_signal_connect_data(window#3, "delete-event", hide-on-delete, nil, nil, 0)',
			}, presented("window#3", "label#4", "1", "2")))
			helpers.assert_eq(indicator.show_window("Keyboard", "Log in again"), true)
			assert_trace(trace.take(), presented("window#3", "label#4", "Keyboard", "Log in again"))
			indicator.destroy()
			assert_trace(trace.take(), { "app_indicator_set_status(indicator#1, 0)", "g_object_unref(indicator#1)",
				"gtk_widget_destroy(window#3)", "info " .. TAG .. "Tray icon removed." })
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(trace.handles["label#4"], "the destroyed label is not kept")
			indicator.show_window("Again", "Text")
			helpers.assert_eq(trace.lines[1], "gtk_window_new(0)", "a destroyed window is never presented")
		end)
	end)

	helpers.it("(indicator-lifecycle) a window GTK refuses is said", function()
		World.live({ refuse_window = true }, function(indicator, trace)
			helpers.assert_eq(indicator.show_window("Keyboard", "Log in again"), false)
			assert_trace(trace.lines, { "gtk_window_new(0)", "error " .. TAG
				.. "gtk_window_new returned nothing — no status window." })
		end)
	end)

end)




-- ==============================================
-- ==============================================
-- ======= 3/ The extra item ====================
-- ==============================================
-- ==============================================

helpers.describe("tray indicator lifecycle: the extra item", function()

	helpers.it("(indicator-lifecycle) is created hidden, with its menu", function()
		World.live(nil, function(indicator, trace)
			local handle = indicator.new_item(7, 8, nil)
			helpers.assert_eq(handle.active, false)
			assert_trace(trace.lines, joined({ 'app_indicator_new("7", "8", 0)' }, empty_menu("menu#4"),
				{ "app_indicator_set_menu(indicator#3, menu#4)", "app_indicator_set_status(indicator#3, 0)" }))
		end)
		World.run({ refuse_indicator = true }, function(indicator, trace)
			helpers.assert_nil(indicator.new_item(7, "icon", {}))
			helpers.assert_eq(trace.lines[#trace.lines], "error " .. TAG .. "app_indicator_new returned nothing for '7'.")
		end)
	end)

	helpers.it("(indicator-lifecycle) sends only what an update names, and a presence once", function()
		World.live(nil, function(indicator, trace)
			local handle = indicator.new_item("wpm", "icon", {})
			trace.take()
			local function updated(opts)
				helpers.assert_eq(indicator.update_item(handle, opts), true)
				return trace.take()
			end
			assert_trace(updated({ icon = 5, title = 85, active = true }), { 'app_indicator_set_icon_full(indicator#3, "5", "")',
				'app_indicator_set_title(indicator#3, "85")', "app_indicator_set_status(indicator#3, 1)" })
			helpers.assert_eq(handle.active, true)
			assert_trace(updated({ active = true }), {})
			assert_trace(updated({}), {})
			assert_trace(updated({ active = false }), { "app_indicator_set_status(indicator#3, 0)" })
			assert_trace(updated({ active = false }), {})
			helpers.assert_eq(indicator.update_item(nil, {}), false)
			helpers.assert_eq(indicator.update_item({}, { icon = "x" }), false)
			assert_trace(trace.lines, {})
		end)
	end)

	helpers.it("(indicator-lifecycle) its rows outlive the main menu and end with it", function()
		World.live(nil, function(indicator, trace)
			local handle = indicator.new_item("wpm", "icon", { { title = "Open", fn = function() trace.say("ran") end } })
			local row = trace.handles["item#5"]
			indicator.set_menu({ { title = "Other" } })
			indicator.destroy()
			trace.take()
			World.emit(row, "activate")
			assert_trace(trace.take(), { "ran" })
			indicator.update_item(handle, { active = true })
			trace.take()
			helpers.assert_eq(indicator.remove_item(handle), true)
			assert_trace(trace.take(), { "app_indicator_set_status(indicator#3, 0)", "g_object_unref(indicator#3)" })
			helpers.assert_eq(handle, { owned = {}, active = false })
			World.emit(row, "activate")
			helpers.assert_eq(indicator.remove_item(handle), true)
			assert_trace(trace.lines, {})
			helpers.assert_eq(indicator.remove_item("wpm"), false)
		end)
	end)

	helpers.it("(indicator-lifecycle) a removal the panel does not acknowledge keeps the item", function()
		World.live(nil, function(indicator, trace, world)
			local handle = indicator.new_item("wpm", "icon", { { title = "Open", fn = function() trace.say("ran") end } })
			local answers = { function() return false end, function() error("bus gone", 0) end }
			for _, answer in ipairs(answers) do
				world.status_answer = answer
				trace.take()
				helpers.assert_eq(indicator.remove_item(handle), false)
				assert_trace(trace.take(), { "app_indicator_set_status(indicator#3, 0)",
					"error " .. TAG .. "The extra tray item did not acknowledge removal." })
				World.emit(trace.handles["item#5"], "activate")
				assert_trace(trace.take(), { "ran" })
			end
			world.status_answer = nil
			helpers.assert_eq(indicator.remove_item(handle), true)
		end)
	end)

end)
