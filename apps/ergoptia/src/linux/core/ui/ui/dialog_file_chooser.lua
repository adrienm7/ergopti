--- core/ui/ui/dialog_file_chooser.lua

--- ==============================================================================
--- MODULE: Owned Dialog File Chooser (Linux)
--- DESCRIPTION:
--- The file, folder and save panels of Ergopti's own dialog program
--- (dialog_host.lua, which binds GTK and owns the command line).
--- ==============================================================================

local M = {}

local GTK_FILE_CHOOSER_ACTION_OPEN, GTK_FILE_CHOOSER_ACTION_SAVE, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER = 0, 1, 2

--- The GTK action and the stock label of a panel's accepting button.
--- @return number action, string stock_label
local function action_of(options)
	if options.folder then return GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER, "_Select" end
	if options.save then return GTK_FILE_CHOOSER_ACTION_SAVE, "_Save" end
	return GTK_FILE_CHOOSER_ACTION_OPEN, "_Open"
end

--- Opens the panel where its seed path says.
local function seed_path(gtk, dialog, options)
	local seed = options.seed
	if seed == nil or seed == "" then return end
	-- A trailing slash names a folder to open in, as zenity reads it.
	if seed:sub(-1) == "/" then return gtk.gtk_file_chooser_set_current_folder(dialog, seed) end
	if not options.save then return gtk.gtk_file_chooser_set_filename(dialog, seed) end
	-- set_filename selects a file that exists; the one to write usually does not
	local parent, name = seed:match("^(.*/)([^/]+)$")
	if parent then gtk.gtk_file_chooser_set_current_folder(dialog, parent) end
	gtk.gtk_file_chooser_set_current_name(dialog, name or seed)
end

--- Offers only the files of a pattern.
local function add_filter(gtk, dialog, options)
	if not options.patterns then return end
	local native = gtk.gtk_file_filter_new()
	gtk.gtk_file_filter_set_name(native, options.filter_name)
	for _, pattern in ipairs(options.patterns) do gtk.gtk_file_filter_add_pattern(native, pattern) end
	gtk.gtk_file_chooser_add_filter(dialog, native)
end

--- The path chosen, freed on GTK's side.
local function chosen_path(lib, dialog)
	local chosen = lib.gtk.gtk_file_chooser_get_filename(dialog)
	if chosen == nil then return nil end
	local path = lib.ffi.string(chosen)
	lib.glib.g_free(chosen)
	return path
end

--- Runs one panel.
--- @param lib table The GTK binding of dialog_host.lua.
--- @param options table { title, folder, save, confirm_overwrite, ok_label, cancel_label, seed, filter_name, patterns }
--- @param host table { label = function(lib, own, stock), frame = function(dialog), response_ok, response_cancel }
--- @return string|nil path nil when it was closed.
function M.run(lib, options, host)
	local ffi, gtk = lib.ffi, lib.gtk
	local action, stock_label = action_of(options)
	local dialog = gtk.gtk_file_chooser_dialog_new(options.title, nil, action,
		host.label(lib, options.cancel_label, "_Cancel"), ffi.cast("int", host.response_cancel),
		host.label(lib, options.ok_label, stock_label), ffi.cast("int", host.response_ok), ffi.cast("void *", nil))
	host.frame(dialog)
	gtk.gtk_dialog_set_default_response(dialog, host.response_ok)
	seed_path(gtk, dialog, options)
	if options.save then
		gtk.gtk_file_chooser_set_do_overwrite_confirmation(dialog, options.confirm_overwrite and 1 or 0)
	end
	add_filter(gtk, dialog, options)
	local path = gtk.gtk_dialog_run(dialog) == host.response_ok and chosen_path(lib, dialog) or nil
	gtk.gtk_widget_destroy(dialog)
	return path
end

return M
