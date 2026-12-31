--- tests/unit/core/ui/webview/test_dialog_host_widgets.lua

--- ==============================================================================
--- MODULE: Dialog Host Widgets
--- DESCRIPTION:
--- Every GTK call each dialog kind makes and what it answers, over a recording
--- GTK: no display is opened.
--- ==============================================================================

local h = require("tests.helpers")
local Host = h.load_module("core.ui.ui.dialog_host")
--- The product's display name, as the app folders spell it.
local PRODUCT = require("core.fs._generated.app_dirs").macos.folder_name

local OK, CANCEL, EXTRA, DELETED = -5, -6, 1, -4

--- Constructors and the widget each returns.
local MADE = {
	gtk_message_dialog_new = "dialog", gtk_dialog_new = "dialog", gtk_dialog_get_content_area = "content",
	gtk_label_new = "label", gtk_entry_new = "entry", gtk_combo_box_text_new_with_entry = "combo",
	gtk_bin_get_child = "child", gtk_list_store_newv = "store", gtk_tree_view_new_with_model = "view",
	gtk_cell_renderer_text_new = "cell", gtk_scrolled_window_new = "scrolled",
	gtk_tree_view_get_selection = "selection", gtk_file_chooser_dialog_new = "chooser",
}

--- A recording GTK.
--- @param script table { response, typed, selected, value, filename } the user's answer.
--- @return table world { calls, lib, signals }
local function recorder(script)
	local world = { calls = {}, signals = {}, casts = {}, made = {}, columns = 0, typed = script.typed }
	local function record(name, ...)
		world.calls[#world.calls + 1] = { name, ... }
	end
	local gtk = setmetatable({}, { __index = function(_, name)
		return function(...)
			record(name, ...)
			if name == "gtk_dialog_run" then return script.response end
			if name == "gtk_entry_get_text" then return world.typed end
			if name == "gtk_tree_view_column_new_with_attributes" then
				world.columns = world.columns + 1
				return "column" .. world.columns
			end
			if name == "gtk_tree_selection_get_selected" then
				select(2, ...)[0] = "model"
				return script.selected or 1
			end
			if name == "gtk_tree_model_get" then
				local value = select(4, ...)
				value[0] = script.value
			end
			if name == "gtk_file_chooser_get_filename" then return script.filename end
			return MADE[name]
		end
	end })
	local ffi = {
		cast = function(kind, value)
			if type(value) == "function" then
				world.casts[#world.casts + 1] = kind
				return value
			end
			return kind .. ":" .. tostring(value)
		end,
		new = function(kind)
			world.made[#world.made + 1] = kind
			return { kind = kind }
		end,
		string = function(value) return value end,
	}
	world.lib = {
		gtk = gtk,
		ffi = ffi,
		glib = {
			g_dgettext = function(domain, id) return domain .. ":" .. id end,
			g_free = function(value) record("g_free", value) end,
		},
		gobject = { g_signal_connect_data = function(instance, signal, handler, ...)
			record("g_signal_connect_data", instance, signal, select("#", ...), (select(3, ...)))
			world.signals[signal] = handler
		end },
	}
	return world
end

--- Runs a command line over a recording GTK.
--- @return number status
--- @return string out What was written to stdout.
--- @return table world
local function run(argv, script)
	local world = recorder(script or { response = OK })
	local out = { text = "" }
	function out:write(...) self.text = self.text .. table.concat({ ... }); return self end
	function out:flush() return self end
	local status = Host.main(argv, out, out, function() return world.lib end)
	return status, out.text, world
end

--- The exit status and output of one run.
local function answered(argv, script)
	local status, out = run(argv, script)
	return { status, out }
end

--- The calls of one name, in order.
local function calls_of(world, name)
	local found = {}
	for _, call in ipairs(world.calls) do
		if call[1] == name then found[#found + 1] = call end
	end
	return found
end

--- The calls without the listed names, for a readable sequence.
local function sequence(world)
	local names = {}
	for index, call in ipairs(world.calls) do names[index] = call[1] end
	return names
end

h.describe("dialog host: questions and messages", function()
	h.it("builds a question with plain text, a safe default and a third answer", function()
		local status, out, world = run({ "--question", "--no-markup", "--default-cancel", "--title=T", "--text=a<b",
			"--extra-button=Later" }, { response = OK })
		h.assert_eq({ status, out }, { 0, "" })
		h.assert_eq(world.calls, {
			{ "gtk_message_dialog_new", nil, 1, 2, 0, "%s", "a<b" },
			{ "gtk_window_set_title", "dialog", "T" },
			{ "gtk_window_set_position", "dialog", 1 },
			{ "gtk_dialog_add_button", "dialog", "gtk30:_No", CANCEL },
			{ "gtk_dialog_add_button", "dialog", "Later", EXTRA },
			{ "gtk_dialog_add_button", "dialog", "gtk30:_Yes", OK },
			{ "gtk_dialog_set_default_response", "dialog", CANCEL },
			{ "gtk_dialog_run", "dialog" },
			{ "gtk_widget_destroy", "dialog" },
		})
	end)

	h.it("takes the caller's labels and markup, OK the default", function()
		local _, _, world = run({ "--question", "--text=<b>x</b>", "--ok-label=Go", "--cancel-label=Stop",
			"--width=300" })
		h.assert_eq(world.calls[1], { "gtk_message_dialog_new", nil, 1, 2, 0, "%s", "" })
		h.assert_eq(world.calls[2], { "gtk_message_dialog_set_markup", "dialog", "<b>x</b>" })
		h.assert_eq(calls_of(world, "gtk_window_set_default_size"), { { "gtk_window_set_default_size", "dialog", 300, -1 } })
		h.assert_eq(calls_of(world, "gtk_dialog_add_button"), {
			{ "gtk_dialog_add_button", "dialog", "Stop", CANCEL }, { "gtk_dialog_add_button", "dialog", "Go", OK } })
		h.assert_eq(calls_of(world, "gtk_dialog_set_default_response")[1][3], OK)
		_, _, world = run({ "--question", "--height=50", "--ok-label=" })
		h.assert_eq(calls_of(world, "gtk_window_set_default_size")[1], { "gtk_window_set_default_size", "dialog", -1, 50 })
		h.assert_eq(calls_of(world, "gtk_message_dialog_set_markup")[1][3], "")
		h.assert_eq(calls_of(world, "gtk_dialog_add_button")[2][3], "gtk30:_Yes", "an empty label is the stock word")
		_, _, world = run({ "--question", "--no-markup" })
		h.assert_eq(world.calls[1][7], "")
	end)

	h.it("answers a question by its button", function()
		local argv = { "--question", "--extra-button=Later" }
		h.assert_eq(answered(argv, { response = OK }), { 0, "" })
		h.assert_eq(answered(argv, { response = CANCEL }), { 1, "" })
		h.assert_eq(answered(argv, { response = DELETED }), { 1, "" })
		h.assert_eq(answered(argv, { response = EXTRA }), { 1, "Later\n" })
	end)

	h.it("shows a message with one button, acknowledged however it closes", function()
		for kind, message_type in pairs({ info = 0, warning = 1, error = 3 }) do
			local status, out, world = run({ "--" .. kind, "--text=x" }, { response = DELETED })
			h.assert_eq({ status, out }, { 0, "" }, kind)
			h.assert_eq(world.calls[1][4], message_type, kind)
			h.assert_eq(calls_of(world, "gtk_dialog_add_button"),
				{ { "gtk_dialog_add_button", "dialog", "gtk30:_OK", OK } }, kind)
			h.assert_eq(calls_of(world, "gtk_dialog_set_default_response"),
				{ { "gtk_dialog_set_default_response", "dialog", OK } }, kind)
			h.assert_eq(#calls_of(world, "gtk_widget_destroy"), 1, kind)
		end
		local _, _, world = run({ "--info", "--ok-label=Fine" })
		h.assert_eq(calls_of(world, "gtk_dialog_add_button"), { { "gtk_dialog_add_button", "dialog", "Fine", OK } })
	end)
end)

h.describe("dialog host: text entry", function()
	h.it("builds a masked, seeded entry under its caption and answers the text", function()
		local status, out, world = run({ "--entry", "--text=Key?", "--no-markup", "--entry-text=seed", "--hide-text" },
			{ response = OK, typed = "typed" })
		h.assert_eq({ status, out }, { 0, "typed\n" })
		h.assert_eq(world.calls, {
			{ "gtk_dialog_new" },
			{ "gtk_window_set_title", "dialog", PRODUCT },
			{ "gtk_window_set_position", "dialog", 1 },
			{ "gtk_dialog_get_content_area", "dialog" },
			{ "gtk_container_set_border_width", "content", 12 },
			{ "gtk_box_set_spacing", "content", 8 },
			{ "gtk_label_new", "Key?" },
			{ "gtk_label_set_line_wrap", "label", 1 },
			{ "gtk_label_set_xalign", "label", 0 },
			{ "gtk_box_pack_start", "content", "label", 0, 0, 0 },
			{ "gtk_entry_new" },
			{ "gtk_entry_set_text", "entry", "seed" },
			{ "gtk_entry_set_visibility", "entry", 0 },
			{ "gtk_entry_set_activates_default", "entry", 1 },
			{ "gtk_label_set_mnemonic_widget", "label", "entry" },
			{ "gtk_box_pack_start", "content", "entry", 0, 0, 0 },
			{ "gtk_dialog_add_button", "dialog", "gtk30:_Cancel", CANCEL },
			{ "gtk_dialog_add_button", "dialog", "gtk30:_OK", OK },
			{ "gtk_dialog_set_default_response", "dialog", OK },
			{ "gtk_widget_show_all", "dialog" },
			{ "gtk_widget_grab_focus", "entry" },
			{ "gtk_dialog_run", "dialog" },
			{ "gtk_entry_get_text", "entry" },
			{ "gtk_widget_destroy", "dialog" },
		})
	end)

	h.it("offers the values in a combo and renders a markup caption", function()
		local status, out, world = run({ "--entry", "--text=<i>q</i>", "--ok-label=Keep", "--cancel-label=Drop",
			"--", "a", "b" }, { response = OK, typed = "b" })
		h.assert_eq({ status, out }, { 0, "b\n" })
		h.assert_eq(calls_of(world, "gtk_combo_box_text_append_text"), {
			{ "gtk_combo_box_text_append_text", "combo", "a" }, { "gtk_combo_box_text_append_text", "combo", "b" } })
		h.assert_eq(calls_of(world, "gtk_bin_get_child"), { { "gtk_bin_get_child", "combo" } })
		h.assert_eq(calls_of(world, "gtk_label_set_markup"), { { "gtk_label_set_markup", "label", "<i>q</i>" } })
		h.assert_eq(calls_of(world, "gtk_box_pack_start")[2], { "gtk_box_pack_start", "content", "combo", 0, 0, 0 })
		h.assert_eq(calls_of(world, "gtk_label_set_mnemonic_widget")[1][3], "child")
		h.assert_eq(calls_of(world, "gtk_entry_set_text"), { { "gtk_entry_set_text", "child", "" } })
		h.assert_eq(calls_of(world, "gtk_entry_set_visibility"), {})
		h.assert_eq(calls_of(world, "gtk_dialog_add_button")[1][3], "Drop")
		h.assert_eq(calls_of(world, "gtk_dialog_add_button")[2][3], "Keep")
	end)

	h.it("offers a single value in a combo too", function()
		local _, _, world = run({ "--entry", "--", "only" }, { response = OK, typed = "only" })
		h.assert_eq(calls_of(world, "gtk_combo_box_text_append_text"), { { "gtk_combo_box_text_append_text", "combo", "only" } })
	end)
end)

h.describe("dialog host: text entry answers", function()
	h.it("shows no caption without a text", function()
		for _, argv in ipairs({ { "--entry" }, { "--entry", "--text=" } }) do
			local _, _, world = run(argv, { response = OK, typed = "" })
			h.assert_eq(calls_of(world, "gtk_label_new"), {})
			h.assert_eq(calls_of(world, "gtk_label_set_mnemonic_widget"), {})
		end
	end)

	h.it("keeps an accepted empty text apart from a cancellation", function()
		h.assert_eq(answered({ "--entry" }, { response = OK, typed = "" }), { 0, "\n" })
		h.assert_eq(answered({ "--entry" }, { response = CANCEL, typed = "x" }), { 1, "" })
		h.assert_eq(answered({ "--entry" }, { response = DELETED, typed = "x" }), { 1, "" })
	end)

	h.it("enables OK only while the field satisfies the answer rule", function()
		local status, _, world = run({ "--entry", "--accept=symbol" }, { response = OK, typed = "ab" })
		h.assert_eq(status, 1, "a refused answer never leaves")
		h.assert_eq(calls_of(world, "g_signal_connect_data"), { { "g_signal_connect_data", "entry", "changed", 3, 0 } })
		h.assert_eq(world.casts, { "ErgoptiDialogEntryChanged", "GCallback" })
		h.assert_eq(calls_of(world, "gtk_dialog_set_response_sensitive"),
			{ { "gtk_dialog_set_response_sensitive", "dialog", OK, 0 } })
		local names = sequence(world)
		h.assert_eq(names[#names - 5], "gtk_dialog_set_response_sensitive", "OK is set before the window shows")
		world.typed = "é"
		world.signals.changed()
		h.assert_eq(calls_of(world, "gtk_dialog_set_response_sensitive")[2][4], 1)
		status = run({ "--entry", "--accept=symbol" }, { response = OK, typed = "é" })
		h.assert_eq(status, 0)
		_, _, world = run({ "--entry" }, { response = OK, typed = "ab" })
		h.assert_eq(calls_of(world, "g_signal_connect_data"), {})
	end)
end)

h.describe("dialog host: list", function()
	local ARGV = { "--list", "--column=Id", "--column=Name", "--text=Pick", "--no-markup", "a", "A", "b", "B" }

	h.it("fills a store, shows the table and answers the chosen row's column", function()
		local status, out, world = run(ARGV, { response = OK, value = "a" })
		h.assert_eq({ status, out }, { 0, "a\n" })
		local newv = calls_of(world, "gtk_list_store_newv")[1]
		h.assert_eq({ newv[2], newv[3][0], newv[3][1], newv[3][2] }, { 2, 64, 64 }, "one type for each column")
		h.assert_eq(#calls_of(world, "gtk_list_store_append"), 2)
		local cells = {}
		for index, call in ipairs(calls_of(world, "gtk_list_store_set")) do
			h.assert_eq(call[2], "store")
			cells[index] = { call[4], call[5], call[6] }
		end
		h.assert_eq(cells, { { "int:0", "a", "int:-1" }, { "int:1", "A", "int:-1" }, { "int:0", "b", "int:-1" },
			{ "int:1", "B", "int:-1" } })
		h.assert_eq(calls_of(world, "gtk_tree_view_column_new_with_attributes"), {
			{ "gtk_tree_view_column_new_with_attributes", "Id", "cell", "text", "int:0", "void *:nil" },
			{ "gtk_tree_view_column_new_with_attributes", "Name", "cell", "text", "int:1", "void *:nil" } })
		h.assert_eq(calls_of(world, "gtk_tree_view_append_column"), {
			{ "gtk_tree_view_append_column", "view", "column1" }, { "gtk_tree_view_append_column", "view", "column2" } })
		h.assert_eq(calls_of(world, "gtk_tree_view_column_set_visible"), {})
		h.assert_eq(calls_of(world, "gtk_tree_view_set_headers_visible")[1], { "gtk_tree_view_set_headers_visible",
			"view", 1 })
		h.assert_eq(calls_of(world, "gtk_window_set_default_size"),
			{ { "gtk_window_set_default_size", "dialog", 420, 360 } })
		h.assert_eq(calls_of(world, "gtk_label_set_mnemonic_widget")[1], { "gtk_label_set_mnemonic_widget",
			"label", "view" })
		h.assert_eq(calls_of(world, "gtk_container_add"), { { "gtk_container_add", "scrolled", "view" } })
		h.assert_eq(calls_of(world, "gtk_box_pack_start")[2], { "gtk_box_pack_start", "content", "scrolled", 1, 1, 0 })
		h.assert_eq(#calls_of(world, "gtk_dialog_add_button"), 2)
		h.assert_eq(calls_of(world, "gtk_widget_show_all"), { { "gtk_widget_show_all", "dialog" } })
		h.assert_eq(calls_of(world, "gtk_widget_grab_focus"), { { "gtk_widget_grab_focus", "view" } })
		h.assert_eq(calls_of(world, "gtk_tree_view_get_selection"), { { "gtk_tree_view_get_selection", "view" } })
		local get = calls_of(world, "gtk_tree_model_get")[1]
		h.assert_eq({ get[2], get[4], get[6] }, { "model", "int:0", "int:-1" })
		h.assert_eq(calls_of(world, "g_free"), { { "g_free", "a" } })
		h.assert_eq(#calls_of(world, "gtk_widget_destroy"), 1)
	end)

	h.it("hides the named column and headers, prints the asked column, keeps the asked size", function()
		local argv = { "--list", "--column=a", "--column=b", "--hide-header", "--hide-column=1", "--print-column=2",
			"--width=100" }
		local _, _, world = run(argv, { response = OK, value = "v" })
		h.assert_eq(calls_of(world, "gtk_tree_view_column_set_visible"),
			{ { "gtk_tree_view_column_set_visible", "column1", 0 } })
		h.assert_eq(calls_of(world, "gtk_tree_view_set_headers_visible")[1][3], 0)
		h.assert_eq(calls_of(world, "gtk_tree_model_get")[1][4], "int:1")
		h.assert_eq(calls_of(world, "gtk_window_set_default_size"),
			{ { "gtk_window_set_default_size", "dialog", 100, -1 } })
		_, _, world = run({ "--list", "--column=a", "--height=90" }, { response = OK })
		h.assert_eq(calls_of(world, "gtk_window_set_default_size"),
			{ { "gtk_window_set_default_size", "dialog", -1, 90 } })
	end)

	h.it("answers an activated row, and empty without a selection or a value", function()
		local _, _, world = run(ARGV, { response = OK })
		world.signals["row-activated"]()
		h.assert_eq(world.calls[#world.calls], { "gtk_dialog_response", "dialog", OK })
		h.assert_eq(calls_of(world, "g_signal_connect_data"), { { "g_signal_connect_data", "view",
			"row-activated", 3, 0 } })
		h.assert_eq(world.casts, { "ErgoptiDialogRowActivated", "GCallback" })
		h.assert_eq(world.made, { "GType[?]", "GtkTreeIter", "void *[1]", "char *[1]" })
		h.assert_eq(calls_of(world, "g_free"), {})
		h.assert_eq(answered(ARGV, { response = OK }), { 0, "\n" })
		h.assert_eq(answered(ARGV, { response = OK, selected = 0, value = "a" }), { 0, "\n" })
		h.assert_eq(answered(ARGV, { response = CANCEL, value = "a" }), { 1, "" })
	end)
end)

h.describe("dialog host: file panel", function()
	h.it("hands the chooser the whole request", function()
		local status, out, world = run({ "--file-selection", "--save", "--confirm-overwrite", "--title=Save",
			"--ok-label=Keep", "--cancel-label=Drop", "--filename=/a/b.json", "--file-filter=J | *.json",
			"--width=500" }, { response = OK, filename = "/a/c.json" })
		h.assert_eq({ status, out }, { 0, "/a/c.json\n" })
		h.assert_eq(world.calls[1], { "gtk_file_chooser_dialog_new", "Save", nil, 1, "Drop", "int:-6", "Keep",
			"int:-5", "void *:nil" })
		h.assert_eq(calls_of(world, "gtk_window_set_title")[1], { "gtk_window_set_title", "chooser", "Save" })
		h.assert_eq(calls_of(world, "gtk_window_set_default_size")[1],
			{ "gtk_window_set_default_size", "chooser", 500, -1 })
		h.assert_eq(calls_of(world, "gtk_file_chooser_set_do_overwrite_confirmation")[1][3], 1)
		h.assert_eq(calls_of(world, "gtk_file_chooser_set_current_name")[1][3], "b.json")
		h.assert_eq(calls_of(world, "gtk_file_filter_set_name")[1][3], "J")
		h.assert_eq(calls_of(world, "gtk_file_filter_add_pattern")[1][3], "*.json")
	end)

	h.it("opens a folder panel and answers one only when chosen", function()
		local status, out, world = run({ "--file-selection", "--directory" }, { response = CANCEL })
		h.assert_eq({ status, out }, { 1, "" })
		h.assert_eq(world.calls[1][4], 2)
		h.assert_eq(world.calls[1][2], PRODUCT)
		h.assert_eq(calls_of(world, "gtk_file_filter_new"), {})
		h.assert_eq(calls_of(world, "gtk_file_chooser_set_do_overwrite_confirmation"), {})
		_, _, world = run({ "--file-selection", "--save" }, { response = CANCEL })
		h.assert_eq(calls_of(world, "gtk_file_chooser_set_do_overwrite_confirmation")[1][3], 0)
	end)
end)
