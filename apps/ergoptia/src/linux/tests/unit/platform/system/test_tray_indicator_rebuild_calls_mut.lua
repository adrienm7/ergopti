--- tests/unit/platform/system/test_tray_indicator_rebuild_calls_mut.lua

--- ==============================================================================
--- MODULE: Tray Indicator Rebuild Calls
--- DESCRIPTION:
--- The second half of the indicator tree suite: rebuilding rows and row images.
--- ==============================================================================

local helpers = require("tests.helpers")

local Trace = require("tests.support.menu.native_trace_mut")

local World = require("tests.support.menu.indicator_world_mut")

local Shared = require("tests.support.menu.indicator_tree_mut")
local APP = require("core.text._generated.identifiers").product_names.app
local APP_ID = APP:lower()
local TAG = Shared.TAG
local assert_trace = Shared.assert_trace
local connected = Shared.connected
local filled = Shared.filled
local marked = Shared.marked
local joined = Shared.joined
local action = Shared.action

-- ==============================================
-- ==============================================
-- ======= 3/ Patching in place =================
-- ==============================================
-- ==============================================

helpers.describe("tray indicator tree: patching rows", function()

	helpers.it("(indicator-tree) an unchanged tree makes no native call", function()
		World.live(nil, function(indicator, trace)
			local function tree()
				return { { title = "Row", fn = action(trace, "row") },
					{ separator = true, title = "a", image = "/ignored.png" },
					{ title = "On", checked = true }, { title = 5 }, {}, { title = "Greyed", disabled = true } }
			end
			indicator.set_menu(tree())
			trace.take()
			local changed = tree()
			changed[2].title, changed[4].title = "b", "5"
			helpers.assert_eq(indicator.set_menu(changed), true)
			assert_trace(trace.lines, {})
		end)
	end)

	helpers.it("(indicator-tree) a changed check, sensitivity or action touches its row only", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ { title = "Check", checked = true }, { title = "Row", fn = action(trace, "old") },
				{ title = "Inert" } })
			trace.take()
			indicator.set_menu({ { title = "Check", checked = false }, { title = "Row", disabled = true, fn = action(trace, "off") },
				{ title = "Inert", fn = action(trace, "late") } })
			assert_trace(trace.take(), joined(marked("check#3", 0, { 101 }), { "gtk_widget_set_sensitive(item#4, 0)",
				connected("item#5", "activate", 3) }))
			World.emit(trace.handles["item#4"], "activate")
			World.emit(trace.handles["item#5"], "activate")
			World.emit(trace.handles["check#3"], "activate")
			assert_trace(trace.take(), joined({ "ran late" }, marked("check#3", 0, { 101 }), marked("check#3", 1, { 101 }),
				marked("check#3", 0, { 101 })))
			indicator.set_menu({ { title = "Check", checked = false }, { title = "Row", fn = action(trace, "new") },
				{ title = "Inert" } })
			assert_trace(trace.take(), { "gtk_widget_set_sensitive(item#4, 1)" })
			World.emit(trace.handles["item#4"], "activate")
			World.emit(trace.handles["item#5"], "activate")
			assert_trace(trace.take(), { "ran new" })
		end)
	end)

	helpers.it("(indicator-tree) an open submenu is patched too, greyed with its parent", function()
		World.live(nil, function(indicator, trace)
			local function tree(disabled, checked)
				return { { title = "Top", disabled = disabled, menu = { { title = "Leaf", checked = checked,
					fn = action(trace, "leaf") } } } }
			end
			indicator.set_menu(tree(false, true))
			World.emit(trace.handles["item#3"], "activate")
			trace.take()
			indicator.set_menu(tree(true, false))
			assert_trace(trace.take(), joined({ "gtk_widget_set_sensitive(item#3, 0)" }, marked("check#6", 0, { 103 }),
				{ "gtk_widget_set_sensitive(check#6, 0)" }))
			World.emit(trace.handles["check#6"], "activate")
			helpers.assert_eq(trace.take()[9], "g_signal_handler_unblock(check#6, 103)", "greyed: marked, never run")
			indicator.set_menu(tree(false, false))
			assert_trace(trace.take(), { "gtk_widget_set_sensitive(item#3, 1)", "gtk_widget_set_sensitive(check#6, 1)" })
		end)
	end)

	helpers.it("(indicator-tree) a check on a parent blocks its opener while it changes", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ { title = "Top", checked = false, menu = { { title = "Leaf" } } } })
			trace.take()
			indicator.set_menu({ { title = "Top", checked = true, menu = { { title = "Leaf" } } } })
			assert_trace(trace.lines, marked("check#3", 1, { 103, 101 }))
		end)
	end)

end)

-- ==============================================
-- ==============================================
-- ======= 4/ Rebuilding ========================
-- ==============================================
-- ==============================================

--- Opens « Top » under two rows, reshapes it, and gives the old widgets.
--- @param checked boolean|nil The mark of « Top ».
--- @param body function
local function reshape_open(checked, body)
	World.live(nil, function(indicator, trace)
		indicator.set_menu({ { title = "First" }, { title = "Top", checked = checked,
			menu = { { title = "Leaf", fn = action(trace, "leaf") } } }, { title = "Last" } })
		local top = checked == nil and "item#4" or "check#4"
		World.emit(trace.handles[top], "activate")
		local old = { top = trace.handles[top], menu = trace.handles["menu#5"], leaf = trace.handles["item#8"] }
		trace.take()
		indicator.set_menu({ { title = "First" }, { title = "Top", checked = checked,
			menu = { { title = "Leaf" }, { title = "More" } } }, { title = "Last" } })
		body(trace, old)
	end)
end

helpers.describe("tray indicator tree: rebuilding rows", function()
	helpers.it("(indicator-tree) a changed root shape destroys its rows and builds the new ones", function()
		local function row(name) return { title = name } end
		local cases = {
			{ row("A"), row("B"), row("C") },
			{ row("A") },
			{ row("A"), row("Z") },
			{ row("A"), { title = "B", checked = false } },
			{ row("A"), { title = "B", menu = { row("Leaf") } } },
			{ row("A"), { separator = true } },
			{ row("A"), {} },
		}
		for index, tree in ipairs(cases) do
			World.live(nil, function(indicator, trace)
				indicator.set_menu({ row("A"), row("B") })
				trace.take()
				indicator.set_menu(tree)
				assert_trace({ trace.lines[1], trace.lines[2], trace.lines[3] },
					{ "gtk_widget_destroy(item#3)", "gtk_widget_destroy(item#4)", 'perf.trace("tray.fill")' })
				helpers.assert_eq(trace.lines[#trace.lines],
					'perf.done("tray.fill", 42, "branch root, ' .. #tree .. ' row(s)")', "case " .. index)
			end)
		end
	end)

	helpers.it("(indicator-tree) a check row turned radio is a new widget", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ { title = "A", checked = true } })
			trace.take()
			indicator.set_menu({ { title = "A", checked = true, radio = true } })
			helpers.assert_eq(trace.lines[1], "gtk_widget_destroy(check#3)")
		end)
	end)

	helpers.it("(indicator-tree) no items at all empties the menu", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({ { title = "A" } })
			trace.take()
			helpers.assert_eq(indicator.set_menu(nil), true)
			assert_trace(trace.lines, joined({ "gtk_widget_destroy(item#3)" }, filled("root", 0, {})))
		end)
	end)

	helpers.it("(indicator-tree) every handler of a rebuilt tree is retired, at every depth", function()
		World.live(nil, function(indicator, trace)
			indicator.set_menu({
				{ title = "Act", fn = action(trace, "act") },
				{ title = "Top", menu = { { title = "Leaf", fn = action(trace, "leaf") },
					{ title = "Deep", menu = { { title = "Bottom" } } } } },
				{ title = "Closed", menu = { { title = "Never" } } },
			})
			World.emit(trace.handles["item#4"], "activate")
			local old = {}
			for name, handle in pairs(trace.handles) do old[name] = handle end
			indicator.set_menu({ { title = "New" } })
			trace.take()
			for _, name in ipairs({ "item#3", "item#4", "item#7", "item#10", "item#11" }) do
				World.emit(old[name], "activate")
			end
			for _, name in ipairs({ "menu#5", "menu#8", "menu#12" }) do World.emit(old[name], "map") end
			assert_trace(trace.lines, {})
		end)
	end)
end)

helpers.describe("tray indicator tree: rebuilding rows", function()
	helpers.it("(indicator-tree) a reshaped open submenu gets a new parent row at the same place", function()
		reshape_open(nil, function(trace, old)
			assert_trace(trace.take(), {
				'gtk_menu_item_new_with_label("Top")', "gtk_menu_new()", 'gtk_menu_item_new_with_label("")',
				"gtk_menu_shell_append(menu#10, item#11)", connected("item#9", "activate", 4), connected("menu#10", "map", 5),
				"gtk_menu_item_set_submenu(item#9, menu#10)", "gtk_menu_shell_insert(menu#2, item#9, 1)",
				"gtk_widget_show(item#9)", "gtk_widget_destroy(item#4)", 'perf.count("tray.row_replacements", nil)',
			})
			World.emit(old.top, "activate")
			World.emit(old.menu, "map")
			World.emit(old.leaf, "activate")
			assert_trace(trace.take(), {})
			World.emit(trace.handles["item#9"], "activate")
			helpers.assert_eq(trace.lines[#trace.lines], 'perf.done("tray.fill", 42, "branch root/2, 2 row(s)")')
		end)
	end)

	helpers.it("(indicator-tree) the mark handler of a replaced checked parent is retired", function()
		reshape_open(true, function(trace, old)
			trace.take()
			World.emit(old.top, "activate")
			assert_trace(trace.lines, {})
		end)
	end)

	helpers.it("(indicator-tree) a reshape two levels down replaces the top-level row, a patch does not", function()
		World.live(nil, function(indicator, trace)
			local function tree(bottom, mark)
				return { { title = "Top", menu = { { title = "Deep", menu = bottom }, { title = "Mark", checked = mark } } } }
			end
			indicator.set_menu(tree({ { title = "One" } }, true))
			World.emit(trace.handles["item#3"], "activate")
			trace.take()
			indicator.set_menu(tree({ { title = "One" }, { title = "Two" } }, true))
			-- « Deep » was never opened: its rows wait.
			assert_trace(trace.take(), {})
			World.emit(trace.handles["item#6"], "activate")
			helpers.assert_eq(trace.take()[1], 'perf.trace("tray.fill")')
			indicator.set_menu(tree({ { title = "One" }, { title = "Two" } }, false))
			assert_trace(trace.take(), marked("check#9", 0, { 105 }))
			indicator.set_menu(tree({ { title = "One" } }, false))
			helpers.assert_eq(trace.lines[#trace.lines], 'perf.count("tray.row_replacements", nil)')
			helpers.assert_eq(trace.lines[#trace.lines - 1], "gtk_widget_destroy(item#3)")
		end)
	end)
end)

-- ==============================================
-- ==============================================
-- ======= 5/ Row images ========================
-- ==============================================
-- ==============================================

local PNG = "\137PNG\r\n\26\n"

--- Runs a body over a live icon and a set of image files.
--- @param world table|nil
--- @param files table path -> content, or false for one that cannot be opened.
--- @param body function
local function with_files(world, files, body)
	World.live(world, function(indicator, trace, given)
		local doubles = {}
		for path, content in pairs(files) do
			doubles[path] = content and Trace.file(trace, content ~= true and content or nil) or path .. ": denied"
		end
		doubles["/silent.png"] = ""
		Trace.with(io, { open = Trace.opener(trace, doubles) }, function() body(indicator, trace, given) end)
	end)
end

--- The lines from the first one after the row is shown, perf ones left out.
--- @param trace table
--- @return table
local function image_lines(trace)
	local lines = {}
	for _, line in ipairs(trace.take()) do
		if not line:find("^perf%.") and not line:find("^gtk_") then lines[#lines + 1] = line end
	end
	return lines
end

helpers.describe("tray indicator tree: row images", function()
	helpers.it("(indicator-tree) binds libdbusmenu once and sends the file's bytes", function()
		with_files(nil, { ["/a.png"] = PNG .. "abc", ["/b.png"] = PNG }, function(indicator, trace)
			indicator.set_menu({ { title = "A", image = "/a.png" }, { title = "Again", image = "/a.png" } })
			local sent = '"icon-data", "' .. PNG:gsub("\n", "\\n") .. 'abc", 11)'
			assert_trace(image_lines(trace), {
				"cdef", 'load("dbusmenu-gtk3.so.4")', 'load("dbusmenu-glib.so.4")',
				"dbusmenu_gtk_parse_get_cached_item(item#3)", 'io.open("/a.png", "rb")', 'file:read("*a")', "file:close()",
				"dbusmenu_menuitem_property_set_byte_array(exported:item#3, " .. sent,
				"dbusmenu_gtk_parse_get_cached_item(item#4)",
				"dbusmenu_menuitem_property_set_byte_array(exported:item#4, " .. sent,
			})
			indicator.set_menu({ { title = "A", image = "/b.png" }, { title = "Again", image = "/a.png" } })
			assert_trace(image_lines(trace), {
				"dbusmenu_gtk_parse_get_cached_item(item#3)", 'io.open("/b.png", "rb")', 'file:read("*a")', "file:close()",
				"dbusmenu_menuitem_property_set_byte_array(exported:item#3, \"icon-data\", \"" .. PNG:gsub("\n", "\\n") .. '", 8)',
			})
			indicator.set_menu({ { title = "A" }, { title = "Again", image = "/a.png" } })
			assert_trace(image_lines(trace), { "dbusmenu_gtk_parse_get_cached_item(item#3)",
				'dbusmenu_menuitem_property_remove(exported:item#3, "icon-data")' })
		end)
	end)

	helpers.it("(indicator-tree) an image that cannot be shown is said once and its row has none", function()
		local function refusal(path, reason)
			return "error " .. TAG .. "Menu row image " .. path .. " cannot be shown (" .. reason .. "); its row is shown without it."
		end
		with_files(nil, { ["/denied.png"] = false, ["/gif.png"] = "GIF89a", ["/unread.png"] = true },
			function(indicator, trace)
				local images = { "/denied.png", "/silent.png", "/gif.png", "/unread.png", "/denied.png" }
				local rows = {}
				for index, image in ipairs(images) do rows[index] = { title = "Row " .. index, image = image } end
				indicator.set_menu(rows)
				local function removed(item)
					return 'dbusmenu_menuitem_property_remove(exported:' .. item .. ', "icon-data")'
				end
				local lines = image_lines(trace)
				for _ = 1, 3 do table.remove(lines, 1) end
				assert_trace(lines, {
					"dbusmenu_gtk_parse_get_cached_item(item#3)", 'io.open("/denied.png", "rb")',
					refusal("/denied.png", "/denied.png: denied"), removed("item#3"),
					"dbusmenu_gtk_parse_get_cached_item(item#4)", 'io.open("/silent.png", "rb")',
					refusal("/silent.png", "it cannot be opened"), removed("item#4"),
					"dbusmenu_gtk_parse_get_cached_item(item#5)", 'io.open("/gif.png", "rb")', 'file:read("*a")', "file:close()",
					refusal("/gif.png", "it is not a PNG image"), removed("item#5"),
					"dbusmenu_gtk_parse_get_cached_item(item#6)", 'io.open("/unread.png", "rb")', 'file:read("*a")', "file:close()",
					refusal("/unread.png", "it is not a PNG image"), removed("item#6"),
					"dbusmenu_gtk_parse_get_cached_item(item#7)", removed("item#7"),
				})
			end)
	end)

	helpers.it("(indicator-tree) an image that is no path is said once per kind of value", function()
		local function refusal(label, kind)
			return "error " .. TAG .. "Menu row '" .. label .. "' carries a " .. kind
				.. " image, not a PNG path; it is shown without it."
		end
		with_files(nil, {}, function(indicator, trace)
			indicator.set_menu({ { title = "One", image = 5 }, { title = "Two", image = 6 }, { title = "Three", image = true },
				{ title = "Four", image = false } })
			assert_trace(image_lines(trace), { refusal("One", "number"), refusal("Three", "boolean") })
		end)
	end)
end)

helpers.describe("tray indicator tree: row images", function()
	helpers.it("(indicator-tree) a row libdbusmenu did not export is said once per label", function()
		local function refusal(label)
			return "error " .. TAG .. "Menu row '" .. label .. "' has no dbusmenu item to carry its image; it is shown without it."
		end
		with_files({ unexported = true }, { ["/a.png"] = PNG }, function(indicator, trace)
			indicator.set_menu({ { title = "One", image = "/a.png" }, { title = "One", image = "/a.png" },
				{ title = "Two", image = "/a.png" } })
			local lines = image_lines(trace)
			for _ = 1, 3 do table.remove(lines, 1) end
			assert_trace(lines, {
				"dbusmenu_gtk_parse_get_cached_item(item#3)", refusal("One"),
				"dbusmenu_gtk_parse_get_cached_item(item#4)",
				"dbusmenu_gtk_parse_get_cached_item(item#5)", refusal("Two"),
			})
		end)
	end)

	helpers.it("(indicator-tree) a file or a label named like another failure is still said", function()
		-- The once-only record is keyed by what failed: a relative path or a label
		-- spelled « type:number » is not the number an earlier row carried.
		local first = { title = "One", image = 5 }
		with_files(nil, { ["type:number"] = false }, function(indicator, trace)
			indicator.set_menu({ first, { title = "Two", image = "type:number" } })
			local lines = image_lines(trace)
			helpers.assert_eq(lines[#lines - 1], "error " .. TAG .. "Menu row image type:number cannot be shown"
				.. " (type:number: denied); its row is shown without it.")
		end)
		with_files({ unexported = true }, { ["/a.png"] = PNG }, function(indicator, trace)
			indicator.set_menu({ first, { title = "type:number", image = "/a.png" } })
			local lines = image_lines(trace)
			helpers.assert_eq(lines[#lines], "error " .. TAG .. "Menu row 'type:number' has no dbusmenu item to carry its image;"
				.. " it is shown without it.")
		end)
	end)

	helpers.it("(indicator-tree) a machine without libdbusmenu is said once, naming the missing half", function()
		local function refusal(library)
			return "error " .. TAG .. "Menu row images unavailable — libdbusmenu-" .. library
				.. " could not be loaded; rows are shown without them."
		end
		local rows = { { title = "One", image = "/a.png" }, { title = "Two", image = "/a.png" } }
		with_files({ absent = { dbusmenu_gtk = true } }, {}, function(indicator, trace)
			indicator.set_menu(rows)
			assert_trace(image_lines(trace), { "cdef", 'load("dbusmenu-gtk3.so.4")', 'load("dbusmenu-gtk3")',
				'load("dbusmenu-glib.so.4")', refusal("gtk3") })
		end)
		with_files({ absent = { dbusmenu_glib = true } }, {}, function(indicator, trace)
			indicator.set_menu(rows)
			assert_trace(image_lines(trace), { "cdef", 'load("dbusmenu-gtk3.so.4")', 'load("dbusmenu-glib.so.4")',
				'load("dbusmenu-glib")', refusal("glib") })
		end)
	end)

	helpers.it("(indicator-tree) refused image declarations are said once for the process", function()
		local rows = { { title = "One", image = "/a.png" }, { title = "Two", image = "/a.png" } }
		local line = "error " .. TAG .. "Menu row images unavailable — ffi.cdef failed: syntax error; rows are shown without them."
		with_files({ cdef_errors = { [2] = "syntax error" } }, {}, function(indicator, trace, world)
			indicator.set_menu(rows)
			assert_trace(image_lines(trace), { "cdef", line })
			-- A second binding of the same process fails on the library instead.
			indicator.destroy()
			indicator._set_binding_for_test(nil)
			world.absent = { dbusmenu_gtk = true }
			indicator.create(APP_ID, "logo", "", "")
			trace.take()
			indicator.set_menu(rows)
			assert_trace(image_lines(trace), { "cdef", 'load("dbusmenu-gtk3.so.4")', 'load("dbusmenu-gtk3")',
				'load("dbusmenu-glib.so.4")' })
		end)
		with_files({ cdef_errors = { [2] = "redefinition of 'DbusmenuMenuitem'" } }, { ["/a.png"] = PNG },
			function(indicator, trace)
				indicator.set_menu(rows)
				helpers.assert_eq(image_lines(trace)[2], 'load("dbusmenu-gtk3.so.4")')
			end)
	end)
end)
