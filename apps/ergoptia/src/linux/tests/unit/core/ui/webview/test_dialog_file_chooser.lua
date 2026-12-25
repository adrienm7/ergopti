--- tests/unit/core/ui/webview/test_dialog_file_chooser.lua

--- ==============================================================================
--- MODULE: Owned Dialog File Chooser
--- DESCRIPTION:
--- The GTK calls of the file, folder and save panels, over a recording GTK: no
--- window opens.
--- ==============================================================================

local h = require("tests.helpers")
local Chooser = h.load_module("core.ui.ui.dialog_file_chooser")

local OK, CANCEL = -5, -6

--- Runs one panel over a recording GTK.
--- @param options table The panel's options.
--- @param script table|nil { response, filename } the user's answer.
--- @return table calls Each native call as { name, arguments... }.
--- @return string|nil path The panel's answer.
local function run(options, script)
	script = script or { response = OK, filename = "/picked" }
	local calls = {}
	local function record(name, result)
		return function(...)
			calls[#calls + 1] = { name, ... }
			return result
		end
	end
	local gtk = setmetatable({}, { __index = function(_, name)
		if name == "gtk_file_chooser_dialog_new" then return record(name, "dialog") end
		if name == "gtk_file_filter_new" then return record(name, "filter") end
		if name == "gtk_dialog_run" then return record(name, script.response) end
		if name == "gtk_file_chooser_get_filename" then return record(name, script.filename) end
		return record(name)
	end })
	local lib = {
		gtk = gtk,
		glib = { g_free = record("g_free") },
		ffi = {
			cast = function(kind, value) return value == nil and kind .. " null" or kind .. " " .. value end,
			string = function(value) return "copy of " .. value end,
		},
	}
	local host = {
		label = function(own_lib, own, stock)
			h.assert_true(own_lib == lib)
			return own or stock
		end,
		frame = record("frame"),
		response_ok = OK,
		response_cancel = CANCEL,
	}
	local path = Chooser.run(lib, options, host)
	return calls, path
end

--- The call of a name, or nil when it was not made.
local function call(calls, name)
	for _, entry in ipairs(calls) do
		if entry[1] == name then return entry end
	end
end

h.describe("owned file chooser", function()
	h.it("opens a panel, answers the chosen path and releases GTK's memory", function()
		local calls, path = run({ title = "Open" })
		h.assert_eq(path, "copy of /picked")
		h.assert_eq(calls, {
			{ "gtk_file_chooser_dialog_new", "Open", nil, 0, "_Cancel", "int -6", "_Open", "int -5", "void * null" },
			{ "frame", "dialog" },
			{ "gtk_dialog_set_default_response", "dialog", OK },
			{ "gtk_dialog_run", "dialog" },
			{ "gtk_file_chooser_get_filename", "dialog" },
			{ "g_free", "/picked" },
			{ "gtk_widget_destroy", "dialog" },
		})
	end)

	h.it("answers nil when closed or when GTK names no file", function()
		for _, response in ipairs({ CANCEL, -4 }) do
			local calls, path = run({ title = "t" }, { response = response, filename = "/picked" })
			h.assert_nil(path)
			h.assert_nil(call(calls, "gtk_file_chooser_get_filename"))
			h.assert_eq(calls[#calls], { "gtk_widget_destroy", "dialog" })
		end
		local calls, path = run({ title = "t" }, { response = OK })
		h.assert_nil(path)
		h.assert_nil(call(calls, "g_free"))
		h.assert_eq(calls[#calls], { "gtk_widget_destroy", "dialog" })
	end)

	h.it("picks the GTK action and the accept label of the panel kind", function()
		local cases = {
			{ {}, 0, "_Open" },
			{ { save = true }, 1, "_Save" },
			{ { folder = true }, 2, "_Select" },
			{ { folder = true, save = true }, 2, "_Select" },
			{ { save = true, ok_label = "Keep", cancel_label = "Drop" }, 1, "Keep", "Drop" },
		}
		for index, case in ipairs(cases) do
			local new = call(run(case[1]), "gtk_file_chooser_dialog_new")
			h.assert_eq({ new[4], new[5], new[7] }, { case[2], case[4] or "_Cancel", case[3] }, "case " .. index)
		end
	end)

	h.it("asks before overwriting only in a save panel that wants it", function()
		local name = "gtk_file_chooser_set_do_overwrite_confirmation"
		h.assert_eq(call(run({ save = true, confirm_overwrite = true }), name), { name, "dialog", 1 })
		h.assert_eq(call(run({ save = true }), name), { name, "dialog", 0 })
		h.assert_nil(call(run({ confirm_overwrite = true }), name))
	end)

	h.it("opens where the seed path says", function()
		local folder, file, typed = "gtk_file_chooser_set_current_folder", "gtk_file_chooser_set_filename",
			"gtk_file_chooser_set_current_name"
		local cases = {
			{ {}, {} },
			{ { seed = "" }, {} },
			{ { seed = "/a/b/" }, { { folder, "dialog", "/a/b/" } } },
			{ { seed = "/a/b/", save = true }, { { folder, "dialog", "/a/b/" } } },
			{ { seed = "/a/b.txt" }, { { file, "dialog", "/a/b.txt" } } },
			{ { seed = "/a/b.txt", save = true }, { { folder, "dialog", "/a/" }, { typed, "dialog", "b.txt" } } },
			{ { seed = "b.txt", save = true }, { { typed, "dialog", "b.txt" } } },
		}
		for index, case in ipairs(cases) do
			local seeded = {}
			for _, entry in ipairs(run(case[1])) do
				if entry[1] == folder or entry[1] == file or entry[1] == typed then seeded[#seeded + 1] = entry end
			end
			h.assert_eq(seeded, case[2], "case " .. index)
		end
	end)
end)

h.describe("owned file chooser (2)", function()
	h.it("offers only the files of the patterns, under their name", function()
		local calls = run({ patterns = { "*.json", "*.toml" }, filter_name = "Presets" })
		local filtered = {}
		for _, entry in ipairs(calls) do
			if entry[1]:find("filter", 1, true) then filtered[#filtered + 1] = entry end
		end
		h.assert_eq(filtered, {
			{ "gtk_file_filter_new" },
			{ "gtk_file_filter_set_name", "filter", "Presets" },
			{ "gtk_file_filter_add_pattern", "filter", "*.json" },
			{ "gtk_file_filter_add_pattern", "filter", "*.toml" },
			{ "gtk_file_chooser_add_filter", "dialog", "filter" },
		})
		h.assert_nil(call(run({}), "gtk_file_filter_new"))
	end)
end)
