--- tests/unit/platform/system/test_tray_indicator.lua

--- ==============================================================================
--- MODULE: Tray — the widget tree an indicator is actually given
--- DESCRIPTION:
--- What the tray backend builds, recorded from a stand-in for GTK and
--- libayatana.
---
--- WHY THIS IS THE FIRST REAL TEST OF THIS SURFACE:
--- The tray had a suite before. It asserted that setIcon did not raise, that
--- destroy was idempotent, and that getBackend returned "a valid mode string" —
--- against an implementation in which the bus name was released the instant it
--- was acquired, the menu XML was written to a file nothing read, the icon
--- resolved to "" and was assigned to an unused local, and pump() blocked on a
--- pipe from the daemon's idle callback. Every one of those tests passed. None
--- of them could distinguish a working tray from a tray that had never existed,
--- because none of them looked at what was BUILT.
---
--- The backend is replaceable wholesale here, so the assertions are on the calls
--- themselves: which widget kind per row, which label, which parent, in which
--- order. That is the only level at which "the submenu is attached to its item"
--- is a statement rather than a hope — and the previous tray lost every submenu
--- to a shape mismatch between its builder and its serialiser.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A stand-in for GTK, GObject and libayatana that records every call.
--- @return table binding, table log
local function fake_binding()
	local log = { widgets = {}, calls = {}, appends = {}, submenus = {}, signals = {} }
	local next_id = 0

	--- Creates a recorded widget handle.
	--- @param kind string
	--- @param label string|nil
	--- @return table
	local function widget(kind, label)
		next_id = next_id + 1
		local w = { id = next_id, kind = kind, label = label }
		log.widgets[#log.widgets + 1] = w
		return w
	end

	--- One "activate" emission: GTK's class handler toggles a check item once,
	--- then every unblocked handler runs in connection order.
	--- @param instance table
	--- @return function
	local function activation(instance)
		return function()
			if instance.kind == "check" then instance.active = instance.active == 1 and 0 or 1 end
			local handlers = {}
			for index, connected in ipairs(instance.handlers or {}) do handlers[index] = connected end
			for _, connected in ipairs(handlers) do
				if not connected.blocked then connected.handler(instance, connected.data) end
			end
		end
	end

	--- Adds a child to a menu shell: at a 0-based position, as gtk_menu_shell_insert
	--- does, or last, as gtk_menu_shell_append does.
	--- @param shell table
	--- @param child table
	--- @param position integer|nil
	local function attach(shell, child, position)
		log.appends[#log.appends + 1] = { shell = shell, child = child, position = position }
		-- libdbusmenu-gtk exports a check item when it is added to a menu:
		-- toggle-type from draw-as-radio, toggle-state from active, and an
		-- activate handler connected after the row's own that publishes
		-- toggle-state only when it changes (parser.c).
		if child.kind == "check" then
			local export = { toggle_type = child.draw_as_radio and "radio" or "checkmark",
				toggle_state = child.active, updates = 0 }
			child.export = export
			child.handlers = child.handlers or {}
			child.handlers[#child.handlers + 1] = { handler = function()
				if export.toggle_state ~= child.active then
					export.toggle_state, export.updates = child.active, export.updates + 1
				end
			end }
			child.activate = activation(child)
		end
		shell.children = shell.children or {}
		table.insert(shell.children, position and position + 1 or #shell.children + 1, child)
		child.parent = shell
	end

	local gtk = {
		gtk_menu_new = function() return widget("menu") end,
		gtk_menu_item_new_with_label = function(label) return widget("item", label) end,
		gtk_check_menu_item_new_with_label = function(label) return widget("check", label) end,
		gtk_separator_menu_item_new = function() return widget("separator") end,
		gtk_check_menu_item_set_active = function(w, active)
			-- GTK implements a changed programmatic check through activate too.
			if w.active ~= active and w.activate then w.activate() else w.active = active end
		end,
		gtk_check_menu_item_set_draw_as_radio = function(w, radio) w.draw_as_radio = radio == 1 end,
		gtk_menu_item_set_submenu = function(item, submenu)
			log.submenus[#log.submenus + 1] = { item = item, submenu = submenu }
			item.submenu = submenu
		end,
		gtk_menu_shell_append = function(shell, child) attach(shell, child, nil) end,
		gtk_menu_shell_insert = function(shell, child, position) attach(shell, child, position) end,
		gtk_widget_set_sensitive = function(w, sensitive) w.sensitive = sensitive end,
		gtk_widget_show_all = function() log.calls[#log.calls + 1] = "show_all" end,
		gtk_widget_show = function(w) w.shown = true end,
		gtk_widget_destroy = function(w)
			-- GTK destroys a row's submenu and a menu's rows along with it.
			local function release(node)
				node.destroyed = true
				if node.submenu then release(node.submenu) end
				for _, child in ipairs(node.children or {}) do release(child) end
			end
			release(w)
			local siblings = w.parent and w.parent.children or {}
			for index, child in ipairs(siblings) do
				if child == w then table.remove(siblings, index) break end
			end
		end,
		gtk_init_check = function() return 1 end,
		-- The status window: one window and its label, recorded.
		gtk_window_new = function() return widget("window") end,
		gtk_window_set_title = function(w, title) w.title = title end,
		gtk_window_set_position = function() end,
		gtk_window_set_default_size = function() end,
		gtk_container_set_border_width = function() end,
		gtk_label_new = function(text) return widget("label", text) end,
		gtk_label_set_text = function(w, text) w.label = text end,
		gtk_label_set_line_wrap = function() end,
		gtk_label_set_max_width_chars = function() end,
		gtk_label_set_selectable = function() end,
		gtk_container_add = function(window, child) window.child = child end,
		gtk_window_present = function() end,
		gtk_widget_hide_on_delete = function() end,
		gtk_events_pending = function()
			log.pending_polls = (log.pending_polls or 0) + 1
			-- Two events then quiet, so the drain both runs and terminates.
			return (log.pending_polls <= 2) and 1 or 0
		end,
		gtk_main_iteration_do = function(blocking)
			log.iterations = (log.iterations or 0) + 1
			log.last_blocking = blocking
			return 0
		end,
	}

	local gobject = {
		g_signal_handler_block = function(instance, id)
			local entry = assert(log.signals[id])
			assert(entry.widget == instance)
			entry.blocked = true
		end,
		g_signal_handler_unblock = function(instance, id)
			local entry = assert(log.signals[id])
			assert(entry.widget == instance)
			entry.blocked = false
		end,
		g_object_unref = function(instance)
			log.unrefs = log.unrefs or {}
			log.unrefs[#log.unrefs + 1] = instance
		end,
		g_signal_connect_data = function(instance, signal, handler, data)
			local entry = { widget = instance, signal = signal, handler = handler, data = data }
			-- Fired the way GTK fires "activate": (the item, the user data).
			entry.id = #log.signals + 1
			entry.fire = function()
				if signal == "activate" and instance.kind == "check" then
					instance.active = instance.active == 1 and 0 or 1
				end
				if not entry.blocked then return handler(instance, data) end
			end
			if signal == "activate" then
				instance.handlers = instance.handlers or {}
				instance.handlers[#instance.handlers + 1] = entry
				instance.activate = activation(instance)
			else
				instance[signal] = entry.fire
			end
			log.signals[#log.signals + 1] = entry
			return entry.id
		end,
	}

	local indicator = {
		app_indicator_new = function(id, icon, category)
			log.created = { id = id, icon = icon, category = category }
			return { indicator = true }
		end,
		app_indicator_set_status = function(_, status)
			log.status = status
		end,
		app_indicator_set_menu = function(_, menu) log.menu = menu end,
		app_indicator_set_icon_full = function(_, icon) log.icon = icon end,
		app_indicator_set_title = function(_, title) log.title = title end,
	}

	-- The only FFI facility the module uses is cast(). A recorded callback is
	-- just the function itself, and every function cast is counted once: each is
	-- a LuaJIT callback slot, which is never garbage-collected.
	local slots = {}
	local ffi = { cast = function(_, value)
		-- Re-casting an existing callback (to GCallback) reuses its slot.
		if type(value) == "function" and not slots[value] then
			slots[value] = true
			log.callback_casts = (log.callback_casts or 0) + 1
		end
		return value
	end }

	return { ffi = ffi, gtk = gtk, gobject = gobject, indicator = indicator }, log
end

--- Loads the indicator with a recording backend.
--- @return table indicator, table log
local function with_fake()
	local ind = helpers.load_module("tray.adapters.appindicator")
	local binding, log = fake_binding()
	ind._set_binding_for_test(binding)
	return ind, log
end

--- Finds the recorded widget for a label.
--- @param log table
--- @param label string
--- @return table|nil
local function widget_named(log, label)
	for _, w in ipairs(log.widgets) do
		if w.label == label and not w.destroyed then return w end
	end
	return nil
end

--- Opens a submenu row as a panel does: libdbusmenu-gtk turns AboutToShow
--- into the parent row's "activate".
--- @param log table
--- @param label string
local function open(log, label)
	local row = assert(widget_named(log, label), "no row " .. label)
	assert(row.activate, label .. " has no open handler")
	row.activate()
end

--- The live rows of a menu, the hidden placeholder of an unopened submenu
--- left out.
--- @param menu table
--- @return table
local function rows_of(menu)
	local rows = {}
	for _, child in ipairs(menu.children or {}) do
		if child.shown then rows[#rows + 1] = child end
	end
	return rows
end





-- =================================================================
-- =================================================================
-- ======= 1/ Creating the icon ====================================
-- =================================================================
-- =================================================================

helpers.describe("tray indicator: creation", function()

	helpers.it("creates the item and makes it visible", function()
		local ind, log = with_fake()
		helpers.assert_eq(ind.create("ergopti-plus", "input-keyboard", "Ergopti+"), true,
			"creation must report success")
		helpers.assert_eq(log.created.id, "ergopti-plus",
			"the id is how a panel remembers the icon's position between sessions")
		helpers.assert_eq(log.created.icon, "input-keyboard", "and the icon it draws")
		helpers.assert_eq(log.status, 1,
			"an indicator left PASSIVE is registered and not displayed, which looks "
				.. "exactly like a tray that failed to start")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("attaches a menu immediately, because an empty one is not shown", function()
		local ind, log = with_fake()
		ind.create("ergopti-plus", "input-keyboard", "Ergopti+")
		helpers.assert_true(log.menu ~= nil,
			"most panels hide an indicator with no menu, so waiting for the first "
				.. "setMenu() means the icon appears late or not at all")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("shows each problem's own text in the one status window", function()
		-- Two tray problem rows share the window; the second opened with the
		-- first one's explanation.
		local ind, log = with_fake()
		ind.create("ergopti-plus", "input-keyboard", "Ergopti+")
		helpers.assert_true(ind.show_window("Windows", "Install lua51-lgi"))
		helpers.assert_true(ind.show_window("Keyboard", "Log out and back in"))
		local windows = {}
		for _, w in ipairs(log.widgets) do if w.kind == "window" then windows[#windows + 1] = w end end
		helpers.assert_eq(#windows, 1, "the window is reused")
		helpers.assert_eq(windows[1].title, "Keyboard")
		helpers.assert_eq(windows[1].child.label, "Log out and back in")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("is idempotent", function()
		local ind, log = with_fake()
		ind.create("ergopti-plus", "input-keyboard", "Ergopti+")
		local first = log.created
		ind.create("ergopti-plus", "input-keyboard", "Ergopti+")
		helpers.assert_eq(log.created, first, "a second create must not make a second icon")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("reports unavailability instead of pretending", function()
		local ind = helpers.load_module("tray.adapters.appindicator")
		ind._set_binding_for_test(false)
		helpers.assert_eq(ind.is_available(), false, "no library means no tray")
		helpers.assert_eq(ind.create("x", "y", "z"), false,
			"and create must say so, so the caller can log the package to install "
				.. "rather than leaving the user with a missing icon and no reason")
		helpers.assert_eq(ind.is_live(), false, "and nothing may be marked live")
	end)

end)





-- =================================================================
-- =================================================================
-- ======= 2/ The menu tree ========================================
-- =================================================================
-- =================================================================

helpers.describe("tray indicator: the widget tree", function()

	helpers.it("builds one widget per row, in order", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.set_menu({
			{ title = "Ergopti 3.0" },
			{ separator = true },
			{ title = "Quitter", fn = function() end },
		})

		local root = log.menu
		helpers.assert_eq(#root.children, 3, "three rows in, three widgets out")
		helpers.assert_eq(root.children[1].label, "Ergopti 3.0", "in the order given")
		helpers.assert_eq(root.children[2].kind, "separator", "a separator is its own widget kind")
		helpers.assert_eq(root.children[3].label, "Quitter", "and the last is last")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("attaches a submenu to its own item", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.set_menu({
			{ title = "Hotstrings", menu = {
				{ title = "Rolls", checked = true },
				{ title = "Autocorrection", checked = false },
			} },
		})

		-- The defect this replaces lost every submenu to a shape mismatch: the
		-- builder emitted `item.menu` and the serialiser read `item.items`, so a
		-- nested tree serialised to nothing and no test could see it.
		helpers.assert_eq(#log.submenus, 1, "exactly one submenu was attached")
		local pair = log.submenus[1]
		helpers.assert_eq(pair.item.label, "Hotstrings", "to the row that declared it")
		helpers.assert_eq(#rows_of(pair.submenu), 0, "its rows are built when it is opened")
		open(log, "Hotstrings")
		helpers.assert_eq(#rows_of(pair.submenu), 2, "carrying both of its rows")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("nests to any depth", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.set_menu({
			{ title = "A", menu = { { title = "B", menu = { { title = "C" } } } } },
		})
		open(log, "A")
		open(log, "B")
		helpers.assert_eq(#log.submenus, 2,
			"categories contain sections; a builder that only handled one level "
				.. "would drop every section row")
		helpers.assert_true(widget_named(log, "C") ~= nil, "including the deepest one")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("uses a check item when the row carries a checked state", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.set_menu({
			{ title = "On",  checked = true },
			{ title = "Off", checked = false },
			{ title = "Plain" },
		})
		helpers.assert_eq(widget_named(log, "On").kind, "check",
			"a togglable row must be drawn as a checkbox, or the user cannot see "
				.. "which categories are active")
		helpers.assert_eq(widget_named(log, "On").active, 1, "and reflect its state")
		helpers.assert_eq(widget_named(log, "Off").active, 0, "in both directions")
		helpers.assert_eq(widget_named(log, "Plain").kind, "item",
			"a row with no checked field is an action, not an unchecked box")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("greys a disabled row instead of hiding it", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.set_menu({ { title = "Unavailable", disabled = true } })
		helpers.assert_eq(widget_named(log, "Unavailable").sensitive, 0,
			"a disabled row must stay visible and greyed, not vanish from the menu")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("connects a callback only where there is one", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.set_menu({
			{ title = "Acts", fn = function() end },
			{ title = "Inert" },
			{ title = "Parent", menu = { { title = "Child", fn = function() end } } },
		})
		local function signals_on(label, signal)
			local count = 0
			for _, entry in ipairs(log.signals) do
				if entry.widget.label == label and entry.signal == signal then count = count + 1 end
			end
			return count
		end
		helpers.assert_eq(signals_on("Acts", "activate"), 1, "one per actionable row")
		helpers.assert_eq(signals_on("Inert", "activate"), 0, "none for a row with nothing to run")
		helpers.assert_eq(signals_on("Parent", "activate"), 1,
			"a parent row's only handler opens its submenu: it must not also fire an action")
		open(log, "Parent")
		helpers.assert_eq(signals_on("Child", "activate"), 1, "the child is armed once its submenu is opened")
		helpers.assert_eq(#log.signals, 4, "Acts, the parent's open, its submenu's map, and Child")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("runs the row's function when the signal fires", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local fired = 0
		ind.set_menu({ { title = "Reload", fn = function() fired = fired + 1 end } })
		log.signals[1].fire()
		helpers.assert_eq(fired, 1, "the handler must reach the row's own function")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("uses one callback slot however large the menu and however often rebuilt", function()
		-- LuaJIT never frees an FFI callback slot and has only a few hundred.
		-- One callback per row per rebuild exhausted them during boot: the live
		-- daemon died with "too many callbacks" before its first keystroke.
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local rows = {}
		for i = 1, 500 do rows[i] = { title = "Row " .. i, fn = function() end } end
		for _ = 1, 10 do ind.set_menu(rows) end
		helpers.assert_eq(log.callback_casts, 1,
			"5 000 actionable rows over ten rebuilds must share one callback")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("ignores a click on a row of a menu that was replaced", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local old_fired, new_fired = 0, 0
		ind.set_menu({ { title = "Old", fn = function() old_fired = old_fired + 1 end } })
		local stale = log.signals[1]
		ind.set_menu({ { title = "New", fn = function() new_fired = new_fired + 1 end } })
		stale.fire()
		helpers.assert_eq(old_fired + new_fired, 0,
			"a stale row must run nothing, least of all whatever took its place")
		log.signals[#log.signals].fire()
		helpers.assert_eq(new_fired, 1)
		ind._set_binding_for_test(nil)
	end)

	helpers.it("survives a handler that raises, and keeps working afterwards", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local after = 0
		ind.set_menu({
			{ title = "Broken", fn = function() error("boom") end },
			{ title = "Fine",   fn = function() after = after + 1 end },
		})

		-- Called directly, not through pcall: an exception escaping here IS the
		-- failure, and wrapping it would turn the assertion into "pcall reported
		-- something", which is true of every possible implementation.
		log.signals[1].fire()

		-- The claim is not that nothing crashed — it is that the tray is still a
		-- tray. An exception escaping into GTK takes the icon down and the user
		-- loses the menu for the rest of the session over one broken row.
		log.signals[2].fire()
		helpers.assert_eq(after, 1,
			"the row after the broken one must still fire")
		ind.set_menu({ { title = "Rebuilt" } })
		helpers.assert_true(widget_named(log, "Rebuilt") ~= nil,
			"and the menu must still be rebuildable")
		ind._set_binding_for_test(nil)
	end)

end)





-- =================================================================
-- =================================================================
-- ======= 3/ Pumping ==============================================
-- =================================================================
-- =================================================================

helpers.describe("tray indicator: pump", function()

	helpers.it("never blocks", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.pump()
		-- THE defect. The previous tray read a pipe from the daemon's idle
		-- callback, so the keystroke path stalled until someone clicked the icon.
		helpers.assert_eq(log.last_blocking, 0,
			"gtk_main_iteration_do must be called with blocking = FALSE; a blocking "
				.. "drain on the idle callback stops the daemon between keystrokes")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("stops when there is nothing pending", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local done = ind.pump()
		helpers.assert_eq(done, 2,
			"the fake has two events; a drain that kept iterating past them would "
				.. "spin the loop forever")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("is bounded even when events never stop arriving", function()
		local ind = helpers.load_module("tray.adapters.appindicator")
		local binding, log = fake_binding()
		binding.gtk.gtk_events_pending = function() return 1 end
		ind._set_binding_for_test(binding)
		ind.create("id", "icon", "title")
		helpers.assert_eq(ind.pump(5), 5,
			"a busy tray must not starve the keystroke path; the budget is the bound")
		helpers.assert_true(log ~= nil, "and the recording backend was in use")
		ind._set_binding_for_test(nil)
	end)

end)





-- =================================================================
-- =================================================================
-- ======= 4/ Teardown =============================================
-- =================================================================
-- =================================================================

helpers.describe("tray indicator: destroy", function()
	helpers.it("(tray-native-release) releases each main indicator constructor reference exactly once", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.destroy()
		ind.destroy()
		helpers.assert_eq(#(log.unrefs or {}), 1,
			"PASSIVE hides an icon but does not retire its native menu or bus registration")
		ind.create("id", "icon", "title")
		ind.destroy()
		helpers.assert_eq(#log.unrefs, 2, "reloading must release the replacement too")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("(tray-native-release) releases an extra indicator and drops its stale menu pointer once", function()
		local ind, log = with_fake()
		local handle = ind.new_item("wpm", "icon", {})
		local pointer = handle.ptr
		helpers.assert_eq(ind.remove_item(handle), true)
		helpers.assert_eq(log.unrefs, { pointer })
		helpers.assert_eq(handle.menu, nil, "a released menu must not remain available through the handle")
		helpers.assert_eq(ind.remove_item(handle), true)
		helpers.assert_eq(#log.unrefs, 1, "a repeated removal cannot unref an already finalized object")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("extra-item removal returns a terminal receipt and can be repeated", function()
		local ind = with_fake()
		local handle = ind.new_item("wpm", "icon", {})
		helpers.assert_not_nil(handle)
		helpers.assert_eq(ind.remove_item(handle), true)
		helpers.assert_eq(handle.ptr, nil)
		helpers.assert_eq(ind.remove_item(handle), true)
		ind._set_binding_for_test(nil)
	end)

	helpers.it("refused extra-item removal retains its native handle and actions for retry", function()
		local ind = helpers.load_module("tray.adapters.appindicator")
		local binding, log = fake_binding()
		ind._set_binding_for_test(binding)
		local clicks = 0
		local handle = ind.new_item("wpm", "icon", { { title = "Action", fn = function() clicks = clicks + 1 end } })
		local pointer, owned = handle.ptr, handle.owned
		helpers.assert_eq(#owned, 1)
		log.signals[1].fire()
		helpers.assert_eq(clicks, 1)
		local original = binding.indicator.app_indicator_set_status
		binding.indicator.app_indicator_set_status = function() error("native removal failed") end
		local called, removed = pcall(ind.remove_item, handle)
		helpers.assert_eq(called, true)
		helpers.assert_eq(removed, false)
		helpers.assert_eq(handle.ptr, pointer)
		helpers.assert_eq(handle.owned, owned)
		log.signals[1].fire()
		helpers.assert_eq(clicks, 2)
		binding.indicator.app_indicator_set_status = original
		helpers.assert_eq(ind.remove_item(handle), true)
		helpers.assert_eq(handle.ptr, nil)
		log.signals[1].fire()
		helpers.assert_eq(clicks, 2, "retired actions must stop dispatching")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("sets the item passive, which is what removes it", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.destroy()
		helpers.assert_eq(log.status, 0,
			"there is no destroy call in the library; dropping the reference alone "
				.. "leaves the icon on the panel until the process exits")
		helpers.assert_eq(ind.is_live(), false, "and nothing is live afterwards")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("can be created again after being destroyed", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		ind.destroy()
		helpers.assert_eq(ind.create("id", "icon", "title"), true,
			"the reload path tears the tray down and rebuilds it; a destroy that "
				.. "poisoned the module would leave the menu gone until restart")
		helpers.assert_eq(log.status, 1, "and the new one is active")
		ind._set_binding_for_test(nil)
	end)

	helpers.it("is safe to call twice", function()
		local ind = with_fake()
		ind.create("id", "icon", "title")
		ind.destroy()
		ind.destroy()
		helpers.assert_eq(ind.is_live(), false, "a second teardown is a no-op")
		ind._set_binding_for_test(nil)
	end)

end)

helpers.describe("tray indicator: lazy submenus and in-place rows", function()
	--- A tree shaped like the real one: a few top rows, large submenus.
	local function big_tree(checked, counter)
		local rows = { { title = "Toggle", checked = checked, fn = function() counter.toggled = counter.toggled + 1 end } }
		for section = 1, 3 do
			local children = {}
			for slot = 1, 100 do
				children[slot] = { title = "Slot " .. section .. "." .. slot, fn = function() counter.slot = counter.slot + 1 end }
			end
			rows[#rows + 1] = { title = "Section " .. section, menu = children }
		end
		return rows
	end

	helpers.it("(tray-lazy) builds only the top rows until a submenu is opened", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local counter = { toggled = 0, slot = 0 }
		local before = #log.widgets
		ind.set_menu(big_tree(false, counter))
		local built = #log.widgets - before
		helpers.assert_true(built <= 10, "304 rows must not build 304 widgets before any open: built " .. built)
		open(log, "Section 2")
		helpers.assert_eq(#rows_of(log.submenus[2].submenu), 100, "the opened submenu has all its rows")
		helpers.assert_nil(widget_named(log, "Slot 1.1"), "an unopened sibling stays unbuilt")
		widget_named(log, "Slot 2.7").activate()
		helpers.assert_eq(counter.slot, 1, "a lazily built row runs its own action")
		local after_open = #log.widgets
		open(log, "Section 2")
		helpers.assert_eq(#log.widgets, after_open, "opening again builds nothing")
		ind.destroy(); ind._set_binding_for_test(nil)
	end)

	helpers.it("(tray-lazy) a toggle updates its row in place, with no new widget", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local old = { toggled = 0, slot = 0 }
		ind.set_menu(big_tree(false, old))
		open(log, "Section 1")
		local toggle_row = widget_named(log, "Toggle")
		local slot = widget_named(log, "Slot 1.3")
		local widgets = #log.widgets
		local new = { toggled = 0, slot = 0 }
		ind.set_menu(big_tree(true, new))
		helpers.assert_eq(#log.widgets, widgets, "a same-shaped tree builds no widget")
		helpers.assert_true(widget_named(log, "Toggle") == toggle_row, "the toggled row is the same widget")
		helpers.assert_eq(toggle_row.active, 1, "showing the new check")
		helpers.assert_eq(old.toggled + new.toggled, 0, "publishing the check runs no action")
		slot.activate()
		toggle_row.activate()
		helpers.assert_eq(old.slot + old.toggled, 0, "a row runs the current tree's action, never the replaced one's")
		helpers.assert_eq(new.slot, 1)
		helpers.assert_eq(new.toggled, 1)
		helpers.assert_eq(toggle_row.active, 1, "the click left the published check to the owner")
		ind.destroy(); ind._set_binding_for_test(nil)
	end)

	-- libdbusmenu-glib announces every layout change on the root (parent 0) and
	-- KDE Plasma then refetches the root's own rows only: a submenu it already
	-- holds is fetched again only under a NEW row id. The field report of
	-- 2026-11-25 (Arch, Plasma 6, Wayland): after one click the next ones did
	-- nothing until Reload, because the submenu was rebuilt under its old row.
	helpers.it("(tray-stale-submenu) a reshaped open submenu replaces its top-level row in place", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local counter = { toggled = 0, slot = 0 }
		local tree = big_tree(false, counter)
		ind.set_menu(tree)
		open(log, "Section 1")
		open(log, "Section 3")
		local renamed_slot = widget_named(log, "Slot 1.5")
		local kept = widget_named(log, "Slot 3.5")
		local top, sibling = widget_named(log, "Section 1"), widget_named(log, "Section 3")
		tree = big_tree(false, counter)
		tree[2].menu[5].title = "Renamed slot"
		ind.set_menu(tree)
		local replaced = widget_named(log, "Section 1")
		helpers.assert_true(top.destroyed and replaced ~= top,
			"the top-level row holding the reshaped submenu is a new row: a new id for the panel's root refresh")
		helpers.assert_true(log.menu.children[2] == replaced, "at the same place in the root menu")
		helpers.assert_eq(#rows_of(log.menu), 4, "no row is added or lost")
		helpers.assert_true(renamed_slot.destroyed, "the stale submenu went with its row")
		helpers.assert_nil(widget_named(log, "Renamed slot"), "the new submenu is built when it is opened")
		open(log, "Section 1")
		helpers.assert_eq(widget_named(log, "Renamed slot").shown, true)
		helpers.assert_true(not kept.destroyed and widget_named(log, "Section 3") == sibling,
			"an unchanged submenu keeps its row and its widgets")
		renamed_slot.activate()
		helpers.assert_eq(counter.slot, 0, "a destroyed row runs nothing")
		widget_named(log, "Renamed slot").activate()
		helpers.assert_eq(counter.slot, 1, "the new row runs its action")
		ind.destroy(); ind._set_binding_for_test(nil)
	end)

	helpers.it("(tray-stale-submenu) a reshape two submenus deep replaces the top-level ancestor", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local function tree(label)
			return { { title = "Group", menu = { { title = "Inner", menu = { { title = label, fn = function() end } } } } },
				{ title = "Other", menu = { { title = "Other child", fn = function() end } } } }
		end
		ind.set_menu(tree("Before"))
		open(log, "Group")
		open(log, "Inner")
		open(log, "Other")
		local group, inner, other = widget_named(log, "Group"), widget_named(log, "Inner"), widget_named(log, "Other")
		ind.set_menu(tree("After"))
		helpers.assert_true(group.destroyed and inner.destroyed,
			"a panel refreshes no submenu it holds under an unchanged id, at any depth")
		helpers.assert_true(widget_named(log, "Other") == other, "the sibling top-level row stays")
		helpers.assert_true(log.menu.children[1] == widget_named(log, "Group"), "the new row takes the old one's place")
		ind.destroy(); ind._set_binding_for_test(nil)
	end)

	helpers.it("(tray-stale-submenu) a check change in an open submenu keeps every row", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local function tree(on)
			return { { title = "Group", checked = on, menu = { { title = "Switch", checked = on, fn = function() end },
				{ title = "Child", disabled = not on, fn = function() end } } } }
		end
		ind.set_menu(tree(true))
		open(log, "Group")
		local group, switch, child = widget_named(log, "Group"), widget_named(log, "Switch"), widget_named(log, "Child")
		ind.set_menu(tree(false))
		helpers.assert_true(widget_named(log, "Group") == group and widget_named(log, "Switch") == switch
			and widget_named(log, "Child") == child, "a same-shaped submenu is updated in place")
		helpers.assert_eq(switch.active, 0)
		helpers.assert_eq(child.sensitive, 0)
		ind.destroy(); ind._set_binding_for_test(nil)
	end)

	helpers.it("(tray-lazy) disabling a row in place revokes its action and enabling grants it", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local runs = 0
		local function row(disabled) return { { title = "Row", disabled = disabled, fn = function() runs = runs + 1 end } } end
		ind.set_menu(row(false))
		local widget = widget_named(log, "Row")
		ind.set_menu(row(true))
		helpers.assert_true(widget_named(log, "Row") == widget, "updated in place")
		helpers.assert_eq(widget.sensitive, 0)
		widget.activate()
		helpers.assert_eq(runs, 0, "dbusmenu can activate an insensitive item: it must find no action")
		ind.set_menu(row(false))
		helpers.assert_eq(widget.sensitive, 1)
		widget.activate()
		helpers.assert_eq(runs, 1)
		ind.destroy(); ind._set_binding_for_test(nil)
	end)

	helpers.it("(tray-lazy) a changed check on a submenu row does not build that submenu", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local function tree(checked) return { { title = "Category", checked = checked, menu = { { title = "Inside" } } } } end
		ind.set_menu(tree(false))
		ind.set_menu(tree(true))
		helpers.assert_eq(widget_named(log, "Category").active, 1)
		helpers.assert_nil(widget_named(log, "Inside"), "GTK's set_active emits activate, which opens the submenu")
		ind.destroy(); ind._set_binding_for_test(nil)
	end)

	helpers.it("(tray-lazy) a disabled parent's rows are built disabled when opened", function()
		local ind, log = with_fake()
		ind.create("id", "icon", "title")
		local runs = 0
		ind.set_menu({ { title = "Off", disabled = true, menu = { { title = "Child", fn = function() runs = runs + 1 end } } } })
		open(log, "Off")
		local child = widget_named(log, "Child")
		helpers.assert_eq(child.sensitive, 0)
		if child.activate then child.activate() end
		helpers.assert_eq(runs, 0)
		ind.destroy(); ind._set_binding_for_test(nil)
	end)
end)

--- The indicator with a recording backend, a stand-in for libdbusmenu that
--- exports a row once it is in a menu (parser.c), and a logger keeping errors.
--- @param dbusmenu table|false|nil Replaces the stand-in: false is a machine
---   without the library, nil leaves it to the module to load.
--- @return table indicator, table log, table errors
local function with_images(dbusmenu)
	local errors = {}
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) errors[#errors + 1] = string.format(format, ...) end
	local ind = helpers.load_module_with_dependency("tray.adapters.appindicator", "core.logger.engine.shim", logger)
	local binding, log = fake_binding()
	if dbusmenu == nil then
		binding.dbusmenu = {
			gtk = { dbusmenu_gtk_parse_get_cached_item = function(widget)
				if not widget.parent then return nil end
				widget.exported = widget.exported or { properties = {} }
				return widget.exported
			end },
			glib = {
				dbusmenu_menuitem_property_set_byte_array = function(item, property, value, length)
					item.properties[property] = value:sub(1, length)
					return 1
				end,
				dbusmenu_menuitem_property_remove = function(item, property) item.properties[property] = nil end,
			},
		}
	elseif dbusmenu ~= "load" then
		binding.dbusmenu = dbusmenu
	end
	ind._set_binding_for_test(binding)
	return ind, log, errors
end

--- Writes a small PNG-signed file and returns its path and bytes.
--- @param tail string Distinguishes two images.
--- @return string path, string bytes
local function png_file(tail)
	local path = os.tmpname()
	local bytes = "\137PNG\r\n\26\n" .. tail
	local handle = assert(io.open(path, "wb"))
	handle:write(bytes)
	handle:close()
	return path, bytes
end

--- The icon-data a row's exported item carries, nil when none.
--- @param log table
--- @param label string
--- @return string|nil
local function icon_data(log, label)
	local row = assert(widget_named(log, label), "no row " .. label)
	return row.exported and row.exported.properties["icon-data"]
end

helpers.describe("tray indicator: row images (linux-menu-icons)", function()

	helpers.it("draws a row's PNG as its dbusmenu icon-data, a check row keeping its tick", function()
		-- The Applications rows and the language flags drew nothing on Linux:
		-- the tray built label and check items only.
		local ind, log = with_images()
		local path, bytes = png_file("app")
		ind.create("id", "icon", "title")
		ind.set_menu({
			{ title = "App", image = path, fn = function() end },
			{ title = "Français (fr)", checked = true, image = path, fn = function() end },
			{ title = "Plain", fn = function() end },
		})
		helpers.assert_eq(icon_data(log, "App"), bytes, "the PNG bytes are the row's icon-data")
		helpers.assert_eq(icon_data(log, "Français (fr)"), bytes, "a check row carries its image")
		helpers.assert_eq(widget_named(log, "Français (fr)").kind, "check", "and stays a check item")
		helpers.assert_eq(widget_named(log, "Français (fr)").active, 1, "ticked")
		helpers.assert_nil(icon_data(log, "Plain"), "a row without an image has none")
		ind.destroy(); ind._set_binding_for_test(nil)
		os.remove(path)
	end)

	helpers.it("gives a submenu row its image when the submenu is opened", function()
		local ind, log = with_images()
		local path, bytes = png_file("flag")
		ind.create("id", "icon", "title")
		ind.set_menu({ { title = "Language", menu = { { title = "English (en)", image = path, fn = function() end } } } })
		helpers.assert_nil(widget_named(log, "English (en)"), "not built before it is opened")
		open(log, "Language")
		helpers.assert_eq(icon_data(log, "English (en)"), bytes)
		ind.destroy(); ind._set_binding_for_test(nil)
		os.remove(path)
	end)

	helpers.it("changes or removes an image in place, on the same row", function()
		local ind, log = with_images()
		local first, first_bytes = png_file("one")
		local second, second_bytes = png_file("two")
		ind.create("id", "icon", "title")
		ind.set_menu({ { title = "Row", image = first, fn = function() end } })
		local row = widget_named(log, "Row")
		helpers.assert_eq(icon_data(log, "Row"), first_bytes)
		ind.set_menu({ { title = "Row", image = second, fn = function() end } })
		helpers.assert_true(widget_named(log, "Row") == row, "patched in place")
		helpers.assert_eq(icon_data(log, "Row"), second_bytes)
		ind.set_menu({ { title = "Row", fn = function() end } })
		helpers.assert_nil(icon_data(log, "Row"), "an image taken away leaves the row without one")
		ind.destroy(); ind._set_binding_for_test(nil)
		os.remove(first); os.remove(second)
	end)

	helpers.it("logs an image that cannot be read once, and still shows its row", function()
		local ind, log, errors = with_images()
		local missing = os.tmpname()
		os.remove(missing)
		local not_png = os.tmpname()
		local handle = assert(io.open(not_png, "wb")); handle:write("GIF89a"); handle:close()
		ind.create("id", "icon", "title")
		local function tree(suffix)
			return {
				{ title = "Missing" .. suffix, image = missing, fn = function() end },
				{ title = "Not a PNG" .. suffix, image = not_png, fn = function() end },
			}
		end
		ind.set_menu(tree(""))
		ind.set_menu(tree(" again"))
		for _, label in ipairs({ "Missing again", "Not a PNG again" }) do
			helpers.assert_true(widget_named(log, label).shown, label .. " is still shown")
			helpers.assert_nil(icon_data(log, label), label .. " has no image")
		end
		helpers.assert_eq(#errors, 2, "one line per unreadable file, not one per rebuild: " .. table.concat(errors, " | "))
		helpers.assert_true(errors[1]:find(missing, 1, true) ~= nil, "the line names the file")
		helpers.assert_true(errors[2]:find("not a PNG", 1, true) ~= nil, "and why")
		ind.destroy(); ind._set_binding_for_test(nil)
		os.remove(not_png)
	end)

	helpers.it("logs a machine without libdbusmenu once, and still shows the rows", function()
		local ind, log, errors = with_images("load")
		local binding = ind._set_binding_for_test(nil)
		binding.ffi.cdef = function() end
		binding.ffi.load = function(name) error("cannot open " .. name) end
		ind._set_binding_for_test(binding)
		local path = png_file("x")
		ind.create("id", "icon", "title")
		ind.set_menu({ { title = "A", image = path, fn = function() end }, { title = "B", image = path, fn = function() end } })
		helpers.assert_true(widget_named(log, "A").shown and widget_named(log, "B").shown, "the rows are shown")
		helpers.assert_eq(#errors, 1, "said once: " .. table.concat(errors, " | "))
		helpers.assert_true(errors[1]:find("libdbusmenu", 1, true) ~= nil, "naming the library")
		ind.destroy(); ind._set_binding_for_test(nil)
		os.remove(path)
	end)

	helpers.it("logs an image that is not a path instead of dropping it silently", function()
		local ind, log, errors = with_images()
		ind.create("id", "icon", "title")
		ind.set_menu({ { title = "Odd", image = { native = true }, fn = function() end } })
		helpers.assert_true(widget_named(log, "Odd").shown)
		helpers.assert_nil(icon_data(log, "Odd"))
		helpers.assert_eq(#errors, 1)
		ind.destroy(); ind._set_binding_for_test(nil)
	end)
end)

helpers.describe("tray-disabled-admission: protocol activation", function()
	for _, nested in ipairs({ false, true }) do
		helpers.it("tray-disabled-admission: native activation cannot dispatch disabled scope nested=" .. tostring(nested), function()
			local indicator, log = with_fake()
			helpers.assert_true(indicator.create("disabled-test", "icon", "title"))
			local denied, allowed = 0, 0
			local child = { title = "Blocked", checked = true, disabled = not nested, fn = function() denied = denied + 1 end }
			local row = nested and { title = "Unavailable parent", disabled = true, menu = {
				{ title = "Intermediate", disabled = false, menu = { child } },
			} } or child
			indicator.set_menu({ row, { title = "Allowed", fn = function() allowed = allowed + 1 end } })
			-- D-Bus Event reaches activate even for an insensitive GTK item.
			-- Dispatch every registered capability instead of trusting sensitivity.
			for _, signal in ipairs(log.signals) do signal.fire() end
			helpers.assert_eq(denied, 0, "A visible disabled reason must also revoke the action capability")
			helpers.assert_eq(allowed, 1, "Ordinary native activation remains available")
			helpers.assert_eq(widget_named(log, "Blocked").sensitive, 0)
			helpers.assert_eq(widget_named(log, "Blocked").active, 1, "Disabling does not rewrite the saved check state")
			indicator.destroy(); indicator._set_binding_for_test(nil)
		end)
	end
	helpers.it("tray-disabled-admission: rebuild can enable a successor without reviving retired callbacks", function()
		local indicator, log = with_fake()
		helpers.assert_true(indicator.create("disabled-test", "icon", "title"))
		local denied, current = 0, 0
		indicator.set_menu({ { title = "Old", fn = function() denied = denied + 1 end } })
		local old = log.signals[1]
		indicator.set_menu({ { title = "Blocked", disabled = true, fn = function() denied = denied + 1 end } })
		local blocked = {}
		for index = 2, #log.signals do blocked[#blocked + 1] = log.signals[index] end
		old.fire(); for _, signal in ipairs(blocked) do signal.fire() end
		helpers.assert_eq(denied, 0)
		indicator.set_menu({ { title = "Enabled", fn = function() current = current + 1 end } })
		log.signals[#log.signals].fire(); helpers.assert_eq(current, 1)
		indicator.destroy(); log.signals[#log.signals].fire()
		helpers.assert_eq(current, 1, "Stop retires the enabled successor capability too")
		indicator._set_binding_for_test(nil)
	end)
end)


helpers.describe("tray indicator: authoritative checks", function()
	for _, checked in ipairs({ false, true }) do
		helpers.it("(tray-authoritative-check) a refused change preserves " .. tostring(checked), function()
			local indicator, log = with_fake()
			indicator.create("id", "icon", "title")
			local calls = 0
			indicator.set_menu({ { title = "Refused", checked = checked, fn = function()
				calls = calls + 1
				return false
			end } })
			log.signals[1].fire()
			helpers.assert_eq(calls, 1, "Restoring a check must never invoke the action twice")
			helpers.assert_eq(widget_named(log, "Refused").active, checked and 1 or 0,
				"A GTK click must not publish a setting its owner refused")
			indicator.destroy()
		end)
	end

	helpers.it("(tray-authoritative-check) a throwing action preserves its saved check", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		indicator.set_menu({ { title = "Broken", checked = true, fn = function() error("write refused") end } })
		log.signals[1].fire()
		helpers.assert_eq(widget_named(log, "Broken").active, 1)
		indicator.destroy()
	end)

	helpers.it("(tray-authoritative-check) the acknowledged rebuild publishes the new check once", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		local calls = 0
		indicator.set_menu({ { title = "Toggle", checked = false, fn = function()
			calls = calls + 1
			indicator.set_menu({ { title = "Saved", checked = true } })
		end } })
		log.signals[1].fire()
		helpers.assert_eq(calls, 1)
		helpers.assert_eq(widget_named(log, "Saved").active, 1)
		indicator.destroy()
	end)

	helpers.it("(tray-authoritative-check) repeated clicks restore state without recursion or extra actions", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		local calls = 0
		indicator.set_menu({ { title = "Refused", checked = false, fn = function() calls = calls + 1 return false end } })
		for _ = 1, 100 do
			log.signals[1].fire()
			helpers.assert_eq(widget_named(log, "Refused").active, 0)
		end
		helpers.assert_eq(calls, 100)
		helpers.assert_eq(widget_named(log, "Refused").active, 0)
		indicator.destroy()
	end)
end)

helpers.describe("tray indicator: dbusmenu toggle export (tray-radio-export)", function()
	helpers.it("(tray-hover-keeps-check) hovering a checked submenu row keeps its tick", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		local runs = 0
		indicator.set_menu({ { title = "Hotstrings", checked = true, menu = {
			{ title = "Inside", fn = function() runs = runs + 1 end } } } })
		local parent = widget_named(log, "Hotstrings")
		-- Plasma sends AboutToShow on hover; libdbusmenu-gtk turns it into activate.
		for _ = 1, 3 do open(log, "Hotstrings") end
		helpers.assert_eq(parent.active, 1, "a hover is not a click: the feature must stay ticked")
		helpers.assert_eq(parent.export.toggle_state, 1, "the panel is told the published tick")
		helpers.assert_true(widget_named(log, "Inside") ~= nil, "the hover still opens the submenu")
		helpers.assert_eq(runs, 0)
		indicator.destroy(); indicator._set_binding_for_test(nil)
	end)

	helpers.it("(tray-hover-keeps-check) an activated disabled or inert check row keeps its mark", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		indicator.set_menu({ { title = "Input source", checked = true, disabled = true, fn = function() end },
			{ title = "Status", checked = false } })
		widget_named(log, "Input source").activate()
		widget_named(log, "Status").activate()
		helpers.assert_eq(widget_named(log, "Input source").active, 1)
		helpers.assert_eq(widget_named(log, "Status").active, 0)
		indicator.destroy(); indicator._set_binding_for_test(nil)
	end)

	helpers.it("(tray-stale-check) a click that changes nothing republishes the row's mark", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		indicator.set_menu({ { title = "None", checked = true, radio = true, fn = function() return true end } })
		local row = widget_named(log, "None")
		local before = row.export.updates
		row.activate()
		helpers.assert_eq(row.active, 1)
		helpers.assert_true(row.export.updates > before,
			"a panel that unticked the row locally must receive its toggle-state again")
		helpers.assert_eq(row.export.toggle_state, 1, "the last exported state is the published one")
		indicator.destroy(); indicator._set_binding_for_test(nil)
	end)

	helpers.it("(tray-radio-export) a single-choice group is exported as radio items", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		indicator.set_menu({ { title = "A", checked = true, radio = true, fn = function() end },
			{ title = "Switch", checked = true, fn = function() end } })
		helpers.assert_eq(widget_named(log, "A").export.toggle_type, "radio")
		helpers.assert_eq(widget_named(log, "Switch").export.toggle_type, "checkmark",
			"an independent switch stays a checkmark")
		indicator.destroy(); indicator._set_binding_for_test(nil)
	end)

	helpers.it("(tray-radio-export) exactly one row is ticked after any sequence of clicks", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		local current = "none"
		local function tree()
			local rows = {}
			for _, value in ipairs({ "none", "ergopti", "bepo" }) do
				rows[#rows + 1] = { title = value, checked = current == value, radio = true,
					fn = function() current = value end }
			end
			return { { title = "Layout to emulate: " .. current, menu = rows } }
		end
		-- The rows of the submenu the panel shows now (GTK destroys a replaced
		-- submenu with its parent row).
		local function choice(name)
			for _, child in ipairs(rows_of(widget_named(log, "Layout to emulate: " .. current).submenu)) do
				if child.label == name then return child end
			end
			error("no choice " .. name)
		end
		indicator.set_menu(tree())
		for _, value in ipairs({ "bepo", "bepo", "none", "ergopti", "none", "none" }) do
			open(log, "Layout to emulate: " .. current)
			choice(value).activate()
			indicator.set_menu(tree())
			open(log, "Layout to emulate: " .. current)
			local ticked = {}
			for _, name in ipairs({ "none", "ergopti", "bepo" }) do
				local widget = choice(name)
				if widget.active == 1 then ticked[#ticked + 1] = name end
				helpers.assert_eq(widget.export.toggle_state, widget.active, name .. " exported as drawn")
				helpers.assert_eq(widget.export.toggle_type, "radio")
			end
			helpers.assert_eq(table.concat(ticked, ","), value, "after choosing " .. value)
		end
		indicator.destroy(); indicator._set_binding_for_test(nil)
	end)

	helpers.it("(emulation-quick-picker) the recent layouts export as one radio group above « Others… »", function()
		local indicator, log = with_fake()
		indicator.create("id", "icon", "title")
		local EmulationRows = require("layouts.engine.emulation.menu")
		local ManifestMenu = require("menu.engine.manifest_menu")
		local index = { layouts = { { id = "ergopti", name = "Ergopti" }, { id = "bepo", name = "bépo" },
			{ id = "ergol", name = "Ergo-L" }, { id = "qwerty_lafayette", name = "Lafayette" } } }
		local current, recents, opened = "ergol", { "ergol", "bepo", "ergopti" }, 0
		local function tree()
			local data = EmulationRows.choice_rows({ t = function(key) return key end, saved = { list = function() return {} end, choose = function() return false end, composer_id = "composed" },
				settings = { id = current ~= "none" and current or nil, recents = recents },
				snapshot = { index = index },
				fold = require("core.text.engine.fold_collation").load(require("core.fs.adapters.file_system").read, require("core.fs.engine.paths").shared),
				choose = function(choice)
					current = choice
					recents = require("layouts.engine.emulation.recents").after(recents, choice)
				end,
				open_picker = function() opened = opened + 1 end, others_rows = function(open)
					return ManifestMenu.template_rows("layout_emulation_others_commands", { layout_emulation_others = open }, {}, {})
				end })
			return ManifestMenu.render_rows(data, "layout_emulation")
		end
		-- The rows of the « Layout to emulate » submenu the panel shows now.
		local function submenu()
			for _, widget in ipairs(log.widgets) do
				if widget.submenu and not widget.destroyed and type(widget.label) == "string"
						and widget.label:find("menu.layout.emulated_layout", 1, true) == 1 then
					widget.activate()
					return rows_of(widget.submenu)
				end
			end
			error("no « Layout to emulate » row")
		end
		indicator.set_menu(tree())
		for _, value in ipairs({ "bépo", "onboarding.layout.emulated_none", "onboarding.layout.emulated_ergopti", "Ergo-L" }) do
			local rows = submenu()
			local names, ticked, others = {}, {}, nil
			for _, child in ipairs(rows) do
				if child.kind == "check" then
					helpers.assert_eq(child.export.toggle_type, "radio", child.label .. " is one choice of the group")
					names[#names + 1] = child.label
					if child.active == 1 then ticked[#ticked + 1] = child.label end
				elseif child.kind == "item" then
					helpers.assert_eq(child.label, require("core.i18n.engine.i18n").get("menu.layout.emulation_others"))
					helpers.assert_nil(child.export, "« Others… » exports no toggle")
					others = child
				end
			end
			helpers.assert_true(#names <= 4, "None and the three layouts chosen last")
			helpers.assert_eq(names[1], "onboarding.layout.emulated_none")
			helpers.assert_eq(#ticked, 1, "exactly one row of the group is ticked")
			helpers.assert_true(others ~= nil and rows[#rows] == others, "« Others… » closes the submenu")
			helpers.assert_eq(rows[#rows - 1].kind, "separator", "after a separator")
			local target = nil
			for _, child in ipairs(rows) do if child.label == value then target = child end end
			assert(target, "no quick choice " .. value)
			target.activate()
			indicator.set_menu(tree())
			local after = {}
			for _, child in ipairs(submenu()) do
				if child.kind == "check" and child.active == 1 then after[#after + 1] = child.label end
			end
			helpers.assert_eq(table.concat(after, ","), value, "the click's choice is the one ticked")
		end
		submenu()[#submenu()].activate()
		helpers.assert_eq(opened, 1, "« Others… » opens the picker")
		indicator.destroy(); indicator._set_binding_for_test(nil)
	end)
end)

helpers.describe("tray indicator: GLib's timers in the idle wait (idle-quiet-wait)", function()
	helpers.it("(idle-quiet-wait) passes GLib's next timer on, floored to the short wait", function()
		local indicator = helpers.load_module("tray.adapters.appindicator")
		local short_ms = require("core.timing.engine.timings").ms("adapters", "idle_wait_ms")
		helpers.assert_eq(indicator.glib_limit_ms(40), 40, "a timer due in 40 ms is not late")
		helpers.assert_eq(indicator.glib_limit_ms(0), short_ms, "a source always ready does not make the loop spin")
		helpers.assert_eq(indicator.glib_limit_ms(-1), -1, "GLib's « never » stays never")
	end)
end)
