--- tests/unit/platform/system/test_tray_indicator_tree_calls_mut.lua

--- ==============================================================================
--- MODULE: Tray indicator: the menu tree, native call by native call
--- DESCRIPTION:
--- test_tray_indicator.lua covers what the menu looks like after each change.
--- These cases state the exact calls that build, open, patch, replace and
--- retire its rows, so a call dropped, doubled, reordered or aimed at another
--- widget is seen even when the final tree looks right.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.support.menu.indicator_world_mut")

local Shared = require("tests.support.menu.indicator_tree_mut")
local TAG = Shared.TAG
local assert_trace = Shared.assert_trace
local connected = Shared.connected
local filled = Shared.filled
local marked = Shared.marked
local joined = Shared.joined
local action = Shared.action

-- ==============================================
-- ==============================================
-- ======= 1/ Building ==========================
-- ==============================================
-- ==============================================

helpers.describe("tray indicator tree: building rows", function()
	helpers.it("(indicator-tree) builds each kind of row with its own calls", function()
		World.live(nil, function(indicator, trace)
			local function run() end
			helpers.assert_eq(indicator.set_menu({
				{ title = "Plain" },
				{ title = "Act", fn = run },
				{ separator = true, title = "ignored", image = "/ignored.png" },
				{ title = "-" },
				{ title = "On", checked = true, fn = run },
				{ title = "Pick", checked = false, radio = true },
				{ title = "Sub", checked = true, radio = "yes", menu = { { title = "Child" } } },
				{ title = "Off", disabled = true, fn = run },
			}), true)
			assert_trace(trace.lines, filled("root", 8, {
				'gtk_menu_item_new_with_label("Plain")',
				"gtk_menu_shell_append(menu#2, item#3)", "gtk_widget_show(item#3)",
				'gtk_menu_item_new_with_label("Act")', connected("item#4", "activate", 1),
				"gtk_menu_shell_append(menu#2, item#4)", "gtk_widget_show(item#4)",
				"gtk_separator_menu_item_new()", "gtk_menu_shell_append(menu#2, separator#5)", "gtk_widget_show(separator#5)",
				"gtk_separator_menu_item_new()", "gtk_menu_shell_append(menu#2, separator#6)", "gtk_widget_show(separator#6)",
				'gtk_check_menu_item_new_with_label("On")', "gtk_check_menu_item_set_active(check#7, 1)",
				connected("check#7", "activate", 2), "gtk_menu_shell_append(menu#2, check#7)", "gtk_widget_show(check#7)",
				'gtk_check_menu_item_new_with_label("Pick")', "gtk_check_menu_item_set_draw_as_radio(check#8, 1)",
				"gtk_check_menu_item_set_active(check#8, 0)", connected("check#8", "activate", 3),
				"gtk_menu_shell_append(menu#2, check#8)", "gtk_widget_show(check#8)",
				'gtk_check_menu_item_new_with_label("Sub")', "gtk_check_menu_item_set_active(check#9, 1)",
				"gtk_menu_new()", 'gtk_menu_item_new_with_label("")', "gtk_menu_shell_append(menu#10, item#11)",
				connected("check#9", "activate", 4), connected("menu#10", "map", 5),
				"gtk_menu_item_set_submenu(check#9, menu#10)", connected("check#9", "activate", 6),
				"gtk_menu_shell_append(menu#2, check#9)", "gtk_widget_show(check#9)",
				'gtk_menu_item_new_with_label("Off")', "gtk_widget_set_sensitive(item#12, 0)",
				"gtk_menu_shell_append(menu#2, item#12)", "gtk_widget_show(item#12)",
			}))
		end)
	end)

	helpers.it("(indicator-tree) odd rows are drawn plain, never with an action they lack", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ {}, { title = 5, menu = {} }, { title = "Text menu", menu = "rows", fn = "run" },
				{ title = "Kept on", disabled = "yes", checked = "yes" } })
			assert_trace(trace.lines, filled("root", 4, {
				'gtk_menu_item_new_with_label("")', "gtk_menu_shell_append(menu#2, item#3)", "gtk_widget_show(item#3)",
				'gtk_menu_item_new_with_label("5")', "gtk_menu_shell_append(menu#2, item#4)", "gtk_widget_show(item#4)",
				'gtk_menu_item_new_with_label("Text menu")', "gtk_menu_shell_append(menu#2, item#5)",
				"gtk_widget_show(item#5)",
				'gtk_check_menu_item_new_with_label("Kept on")', "gtk_check_menu_item_set_active(check#6, 0)",
				connected("check#6", "activate", 1), "gtk_menu_shell_append(menu#2, check#6)", "gtk_widget_show(check#6)",
			}))
		end)
	end)

	helpers.it("(indicator-tree) a click runs its action, and a raising one is logged", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({
				{ title = "Good", fn = action(trace, "good") },
				{ title = "Bad", fn = function() error("no network", 0) end },
			})
			trace.take()
			World.emit(trace.handles["item#3"], "activate")
			World.emit(trace.handles["item#4"], "activate")
			assert_trace(trace.lines, { "ran good", "error " .. TAG .. "Menu action failed — no network" })
		end)
	end)
end)

helpers.describe("tray indicator tree: building rows", function()
	helpers.it("(indicator-tree) a clicked check row gets its published mark back, then runs", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({
				{ title = "On", checked = true, fn = action(trace, "on") },
				{ title = "Off", checked = false },
			})
			trace.take()
			World.emit(trace.handles["check#3"], "activate")
			assert_trace(trace.take(), joined(marked("check#3", 1, { 101 }), marked("check#3", 0, { 101 }),
				marked("check#3", 1, { 101 }), { "ran on" }))
			World.emit(trace.handles["check#4"], "activate")
			assert_trace(trace.take(), joined(marked("check#4", 0, { 102 }), marked("check#4", 1, { 102 }),
				marked("check#4", 0, { 102 })))
		end)
	end)

	helpers.it("(indicator-tree) a mark GTK refuses is an error, with the handlers restored", function()
		World.live(nil, function(indicator, trace, world)
			indicator.set_menu({ { title = "On", checked = true } })
			trace.take()
			world.refuse_active = true
			local ok, err = pcall(indicator.set_menu, { { title = "On", checked = false } })
			helpers.assert_eq({ ok, err }, { false, "GTK refused the mark" })
			assert_trace(trace.lines, marked("check#3", 0, { 101 }))
		end)
	end)
end)

-- ==============================================
-- ==============================================
-- ======= 2/ Opening a submenu =================
-- ==============================================
-- ==============================================

helpers.describe("tray indicator tree: opening a submenu", function()

	--- The rows of one submenu fill holding a child and its own parent row.
	local TREE = {
		{ separator = true },
		{ title = "Top", menu = { { title = "Leaf" }, { title = "Deep", menu = { { title = "Bottom" } } } } },
	}

	helpers.it("(indicator-tree) fills it once, by its branch, whichever signal opens it", function()
		for _, opener in ipairs({ { handle = "item#4", signal = "activate" }, { handle = "menu#5", signal = "map" } }) do
			World.live(nil, function(indicator, trace)
				indicator.set_menu(TREE)
				trace.take()
				World.emit(trace.handles[opener.handle], opener.signal)
				assert_trace(trace.take(), filled("root/2", 2, {
					"gtk_widget_destroy(item#6)",
					'gtk_menu_item_new_with_label("Leaf")', "gtk_menu_shell_append(menu#5, item#7)", "gtk_widget_show(item#7)",
					'gtk_menu_item_new_with_label("Deep")', "gtk_menu_new()", 'gtk_menu_item_new_with_label("")',
					"gtk_menu_shell_append(menu#9, item#10)", connected("item#8", "activate", 3), connected("menu#9", "map", 4),
					"gtk_menu_item_set_submenu(item#8, menu#9)",
					"gtk_menu_shell_append(menu#5, item#8)", "gtk_widget_show(item#8)",
				}))
				World.emit(trace.handles["item#4"], "activate")
				World.emit(trace.handles["menu#5"], "map")
				assert_trace(trace.take(), {})
				collectgarbage()
				collectgarbage()
				helpers.assert_nil(trace.handles["item#6"], "the destroyed placeholder is not kept")
				World.emit(trace.handles["item#8"], "activate")
				helpers.assert_eq(trace.lines[#trace.lines], 'perf.done("tray.fill", 42, "branch root/2/2, 1 row(s)")')
			end)
		end
	end)

	helpers.it("(indicator-tree) opening a checked parent fills it, then restores its mark", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ { title = "Top", checked = true, fn = action(trace, "parent"), menu = { { title = "Leaf" } } } })
			trace.take()
			World.emit(trace.handles["check#3"], "activate")
			assert_trace(trace.take(), joined(filled("root/1", 1, {
				"gtk_widget_destroy(item#5)", 'gtk_menu_item_new_with_label("Leaf")', "gtk_menu_shell_append(menu#4, item#6)",
				"gtk_widget_show(item#6)",
			}), marked("check#3", 1, { 103, 101 }), marked("check#3", 0, { 103, 101 }), marked("check#3", 1, { 103, 101 })))
		end)
	end)

	helpers.it("(indicator-tree) the rows of a disabled parent are greyed and inert", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ { title = "Top", disabled = true, menu = { { title = "Leaf", fn = action(trace, "leaf") } } } })
			trace.take()
			World.emit(trace.handles["item#3"], "activate")
			assert_trace(trace.lines, filled("root/1", 1, {
				"gtk_widget_destroy(item#5)", 'gtk_menu_item_new_with_label("Leaf")', "gtk_widget_set_sensitive(item#6, 0)",
				"gtk_menu_shell_append(menu#4, item#6)", "gtk_widget_show(item#6)",
			}))
		end)
	end)

	helpers.it("(indicator-tree) a submenu never opened takes its new rows and its parent's state silently", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ { title = "Top", menu = { { title = "Old" } } } })
			trace.take()
			indicator.set_menu({ { title = "Top", disabled = true, menu = { { title = "New" }, { title = "Two" } } } })
			assert_trace(trace.take(), { "gtk_widget_set_sensitive(item#3, 0)" })
			World.emit(trace.handles["item#3"], "activate")
			assert_trace(trace.lines, filled("root/1", 2, {
				"gtk_widget_destroy(item#5)",
				'gtk_menu_item_new_with_label("New")', "gtk_widget_set_sensitive(item#6, 0)",
				"gtk_menu_shell_append(menu#4, item#6)", "gtk_widget_show(item#6)",
				'gtk_menu_item_new_with_label("Two")', "gtk_widget_set_sensitive(item#7, 0)",
				"gtk_menu_shell_append(menu#4, item#7)", "gtk_widget_show(item#7)",
			}))
		end)
	end)

end)
