--- tests/unit/core/fs/adapters/test_file_manager_folder_reads.lua

--- ==============================================================================
--- MODULE: File Manager Folder Reads and Refusals Tests (Linux)
--- DESCRIPTION:
--- Completes tests/unit/platform/system/test_file_manager_folder.lua, which
--- replays recorded Nautilus answers. Here the answers are the ones that must
--- not be believed: a window without a usable owner, a D-Bus reply cut or
--- followed by junk, a window that changed between two reads, a native port
--- that fails.
---
--- FEATURES & RATIONALE:
--- 1. The desktop is scripted at the port seam (exec), so the command lines
---    the adapter composes are asserted whole: they name the window and the
---    process the answer is trusted for.
--- 2. The default ports run against the real shell runner, luv and a private
---    folder, never against the session's own windows.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")

local MODULE = "core.fs.adapters.file_manager_folder"
local Folder = helpers.fresh_module(MODULE)

local NAUTILUS_ID = "org.gnome.Nautilus"
local WINDOW_PATH = "/org/gnome/Nautilus/window/1"

--- The xprop text of a window that publishes the given properties.
--- @param overrides table|nil Property name -> value; false leaves it out.
--- @return string
local function window_props(overrides)
	local values = {
		_GTK_APPLICATION_ID = NAUTILUS_ID,
		_GTK_UNIQUE_BUS_NAME = ":1.9",
		_GTK_WINDOW_OBJECT_PATH = WINDOW_PATH,
	}
	for name, value in pairs(overrides or {}) do values[name] = value end
	local lines = {}
	for _, name in ipairs({ "_GTK_APPLICATION_ID", "_GTK_UNIQUE_BUS_NAME", "_GTK_WINDOW_OBJECT_PATH" }) do
		lines[#lines + 1] = values[name] and (name .. ' = "' .. values[name] .. '"') or (name .. ":  not found.")
	end
	if values.WM_CLASS then lines[#lines + 1] = 'WM_CLASS = "main", "' .. values.WM_CLASS .. '"' end
	return table.concat(lines, "\n") .. "\n"
end

--- The gdbus reply listing one window.
--- @param uris string[] The window's tabs.
--- @param path string|nil Window object path.
--- @return string
local function reply(uris, path)
	return "(<{'" .. (path or WINDOW_PATH) .. "': ['" .. table.concat(uris, "', '") .. "']}>,)\n"
end

--- Runs a callback on a scripted desktop; each window read takes the next state.
--- @param folder table The adapter.
--- @param states table List of { xid, props, locations }; the last repeats.
--- @param callback function
--- @return table calls Every command run.
--- @return any ... What the callback returned.
local function on_desktop(folder, states, callback)
	local calls, reads = {}, 0
	folder._set_deps({
		exec = function(command)
			calls[#calls + 1] = command
			if command:find("getactivewindow", 1, true) then
				reads = reads + 1
				return states[math.min(reads, #states)].xid
			end
			local state = states[math.min(reads, #states)]
			if command:find("/xprop ", 1, true) then return state.props end
			return state.locations
		end,
		is_directory = function() return true end,
	})
	local ok, first, second, third = pcall(callback)
	folder._reset_deps()
	if not ok then error(first, 0) end
	return calls, first, second, third
end

--- One healthy Nautilus window, with some fields replaced.
--- @param overrides table|nil
--- @return table state
local function nautilus(overrides)
	local state = { xid = "7\n", props = window_props(), locations = reply({ "file:///home/ana/a" }) }
	for name, value in pairs(overrides or {}) do state[name] = value end
	return state
end

helpers.describe("file manager folder: names and window properties", function()
	helpers.it("names each known file manager by its class and by its reverse-DNS id", function()
		local expected = {
			nautilus = "Nautilus", nemo = "Nemo", caja = "Caja", thunar = "Thunar", dolphin = "Dolphin",
			konqueror = "Konqueror", pcmanfm = "PCManFM", ["pcmanfm-qt"] = "PCManFM-Qt", spacefm = "SpaceFM",
			krusader = "Krusader", doublecmd = "Double Commander", peony = "Peony", ["pantheon-files"] = "Files",
		}
		for id, name in pairs(expected) do
			helpers.assert_eq(Folder.file_manager_name(id), name, id)
			helpers.assert_eq(Folder.file_manager_name("ORG.Example." .. id:upper()), name, id)
		end
		-- "files" alone is too common a word to name a file manager.
		helpers.assert_eq(Folder.file_manager_name("io.elementary.Files"), "Files")
		for _, unknown in ipairs({ "files", "firefox", "", "nautilus.", "nautilus-desktop" }) do
			helpers.assert_nil(Folder.file_manager_name(unknown), unknown)
		end
		helpers.assert_nil(Folder.file_manager_name(nil))
		helpers.assert_nil(Folder.file_manager_name(7))
	end)

	helpers.it("reads the class of WM_CLASS, or its instance when the class is empty", function()
		helpers.assert_eq(Folder.parse_window_properties('WM_CLASS = "main", "Thunar"'), { WM_CLASS = "Thunar" })
		helpers.assert_eq(Folder.parse_window_properties('WM_CLASS = "thunar", ""'), { WM_CLASS = "thunar" })
		helpers.assert_eq(Folder.parse_window_properties('A_1 = "x"\nB:  not found.\nWM_CLASS = "i", "C"\n'),
			{ A_1 = "x", WM_CLASS = "C" })
		helpers.assert_eq(Folder.parse_window_properties(nil), {})
	end)

	helpers.it("supports Nautilus alone", function()
		helpers.assert_eq(Folder.SUPPORTED, { [NAUTILUS_ID] = "Nautilus" })
	end)
end)

helpers.describe("file manager folder: GVariant text", function()
	helpers.it("accepts the spacing and the escapes GVariant text allows", function()
		local cases = {
			{ "(<{ }>,)", {} }, { "(<{}  >,)", {} }, { "(<@a{sas} {}>,)", {} },
			{ "(<{'/w': @as []}>,)", { ["/w"] = {} } }, { "(<{'/w': @as ['a']}>,)", { ["/w"] = { "a" } } },
			{ "  (<  {  '/w/1'  :  @as  [  ]  ,  '/w/2'  :  [  'a'  ,  'b'  ]  }  >,)  ",
				{ ["/w/1"] = {}, ["/w/2"] = { "a", "b" } } },
			{ [[(<{'/w': ['\\', '\'', '\"', 'a\nb', 'a\tb', 'a\rb']}>,)]],
				{ ["/w"] = { "\\", "'", '"', "a\nb", "a\tb", "a\rb" } } },
			{ [[(<{'/w': ["it's", 'say "hi"', '']}>,)]], { ["/w"] = { "it's", 'say "hi"', "" } } },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Folder.parse_windows_with_locations(case[1]), case[2], case[1])
		end
	end)

	helpers.it("refuses a reply that is cut, unquoted, wrongly separated or followed by junk", function()
		for _, body in ipairs({
			"['/w': ['a']}", "'/w': ['a']}", "{/w: ['a']}", "{x/wx: ['a']}", "{'/w', ['a']}", "{'/w': {'a']}", "{'/w': [xax]}",
			"{'/w': ['a';'b']}", "{'/w': ['a'];'/v': ['b']}", "{'/w': ['a", "{'/w", "{'/w'", "{'/w': ['a',]}",
			"{}x", "{} x", "{'/w': ['a']}x", "{'/w': []}x", "{'/w': ['a'],}", "{", "",
			"{'/w': ['a\\u0041']}", "{'/w': ['a'], '/w': ['b']}",
		}) do
			helpers.assert_nil(Folder.parse_windows_with_locations("(<" .. body .. ">,)"), body)
		end
		helpers.assert_nil(Folder.parse_windows_with_locations(nil))
		helpers.assert_nil(Folder.parse_windows_with_locations(42))
	end)

	helpers.it("says why a tab list names no single folder", function()
		local cases = {
			{ nil, "no_folder" }, { {}, "no_folder" }, { "file:///a", "no_folder" },
			{ { "file:///a", "file:///a", "file:///b" }, "ambiguous_tabs" },
			{ { "trash:///" }, "not_local" }, { { "file:///a\nfile:///b" }, "not_local" }, { { "" }, "not_local" },
		}
		for index = 1, #cases do
			local path, reason = Folder.single_folder(cases[index][1])
			helpers.assert_nil(path, "case " .. index)
			helpers.assert_eq(reason, cases[index][2], "case " .. index)
		end
		helpers.assert_eq({ Folder.single_folder({ "file:///a%20b" }) }, { "/a b" })
	end)
end)

helpers.describe("file manager folder: the active window", function()
	helpers.it("asks the active window, then the process that owns it, and returns their identity", function()
		local calls, folder, reason = on_desktop(Folder, { nautilus() }, Folder.read_active_folder)
		helpers.assert_nil(reason)
		helpers.assert_eq(folder, { path = "/home/ana/a", bus = ":1.9", window_path = WINDOW_PATH,
			xid = "7", app = NAUTILUS_ID })
		local round = {
			"/usr/bin/xdotool getactivewindow 2>/dev/null",
			"/usr/bin/xprop -notype -id 7 _GTK_APPLICATION_ID _GTK_UNIQUE_BUS_NAME _GTK_WINDOW_OBJECT_PATH WM_CLASS"
				.. " 2>/dev/null",
			"/usr/bin/gdbus call --session --timeout 2 --dest ':1.9' --object-path /org/freedesktop/FileManager1"
				.. " --method org.freedesktop.DBus.Properties.Get org.freedesktop.FileManager1"
				.. " OpenWindowsWithLocations 2>/dev/null",
		}
		helpers.assert_eq(calls, { round[1], round[2], round[3], round[1], round[2], round[3] })
	end)

	helpers.it("refuses a window it cannot identify, without a D-Bus query", function()
		local cases = {
			{ "no window", { xid = false }, "no_window" },
			{ "a window id that is not a number", { xid = "7; true\n" }, "no_window" },
			{ "an empty window id", { xid = "\n" }, "no_window" },
			{ "no xprop answer", { props = false }, "no_window" },
			{ "no owner", { props = window_props({ _GTK_UNIQUE_BUS_NAME = false }) }, "query_failed" },
			{ "a well-known bus name", { props = window_props({ _GTK_UNIQUE_BUS_NAME = "org.gnome.Nautilus" }) }, "query_failed" },
			{ "a bus name with a tail", { props = window_props({ _GTK_UNIQUE_BUS_NAME = ":1.9 x" }) }, "query_failed" },
			{ "no object path", { props = window_props({ _GTK_WINDOW_OBJECT_PATH = false }) }, "query_failed" },
			{ "an invalid object path", { props = window_props({ _GTK_WINDOW_OBJECT_PATH = "/org/a b" }) }, "query_failed" },
			{ "another application", { props = window_props({ _GTK_APPLICATION_ID = "org.gnome.Terminal" }) }, "not_file_manager" },
		}
		for _, case in ipairs(cases) do
			local calls, folder, reason = on_desktop(Folder, { nautilus(case[2]) }, Folder.read_active_folder)
			helpers.assert_nil(folder, case[1])
			helpers.assert_eq(reason, case[3], case[1])
			for _, command in ipairs(calls) do
				helpers.assert_nil(command:find("gdbus", 1, true), case[1])
			end
		end
	end)

	helpers.it("names a known file manager that publishes no folder, by its application or its class", function()
		for _, case in ipairs({
			{ { _GTK_APPLICATION_ID = "org.xfce.Thunar", WM_CLASS = "other" }, "Thunar" },
			{ { _GTK_APPLICATION_ID = false, WM_CLASS = "dolphin" }, "Dolphin" },
			{ { _GTK_APPLICATION_ID = "org.example.app", WM_CLASS = "Nemo" }, "Nemo" },
		}) do
			local calls, folder, reason, name = on_desktop(Folder, { nautilus({ props = window_props(case[1]) }) }, Folder.read_active_folder)
			helpers.assert_eq({ folder or false, reason, name, #calls }, { false, "unsupported_file_manager", case[2], 2 })
		end
	end)

	helpers.it("passes on why the window's tabs name no folder", function()
		for _, case in ipairs({ { { "file:///a", "file:///b" }, "ambiguous_tabs" }, { { "trash:///" }, "not_local" } }) do
			local _, folder, reason = on_desktop(Folder, { nautilus({ locations = reply(case[1]) }) }, Folder.read_active_folder)
			helpers.assert_eq({ folder or false, reason }, { false, case[2] })
		end
	end)

	helpers.it("refuses a D-Bus query that failed or answered something else", function()
		for _, locations in ipairs({ false, "()", reply({ "file:///a" }, "/other/window") }) do
			local _, folder, reason = on_desktop(Folder, { nautilus({ locations = locations }) }, Folder.read_active_folder)
			helpers.assert_nil(folder)
			helpers.assert_eq(reason, "query_failed", tostring(locations))
		end
	end)
end)

helpers.describe("file manager folder: a window that changes", function()
	helpers.it("refuses when any part of the window's identity or tabs changed between the reads", function()
		local other_path = "/org/gnome/Nautilus/window/2"
		local two = { "file:///home/ana/a", "file:///home/ana/a" }
		local changes = {
			{ "window", nautilus(), nautilus({ xid = "8\n" }) },
			{ "process", nautilus(), nautilus({ props = window_props({ _GTK_UNIQUE_BUS_NAME = ":1.8" }) }) },
			{ "window path", nautilus(), nautilus({ props = window_props({ _GTK_WINDOW_OBJECT_PATH = other_path }),
				locations = reply({ "file:///home/ana/a" }, other_path) }) },
			{ "tab opened", nautilus(), nautilus({ locations = reply(two) }) },
			{ "tab closed", nautilus({ locations = reply(two) }), nautilus() },
			{ "window closed", nautilus(), nautilus({ xid = false }) },
			{ "navigation", nautilus(), nautilus({ locations = reply({ "file:///home/ana/b" }) }) },
		}
		for _, change in ipairs(changes) do
			local _, folder, reason = on_desktop(Folder, { change[2], change[3] }, Folder.read_active_folder)
			helpers.assert_nil(folder, change[1])
			helpers.assert_eq(reason, "focus_changed", change[1])
		end
	end)

	helpers.it("says a folder is still active only while the same window shows it alone", function()
		local folder = { path = "/home/ana/a", bus = ":1.9", window_path = WINDOW_PATH, xid = "7" }
		local other_path = "/org/gnome/Nautilus/window/2"
		local cases = {
			{ "unchanged", nautilus(), true },
			{ "the same folder twice", nautilus({ locations = reply({ "file:///home/ana/a", "file:///home/ana/a" }) }), true },
			{ "no window", nautilus({ xid = false }), false },
			{ "another window", nautilus({ xid = "8\n" }), false },
			{ "another process", nautilus({ props = window_props({ _GTK_UNIQUE_BUS_NAME = ":1.8" }) }), false },
			{ "another window path", nautilus({ props = window_props({ _GTK_WINDOW_OBJECT_PATH = other_path }),
				locations = reply({ "file:///home/ana/a" }, other_path) }), false },
			{ "another folder", nautilus({ locations = reply({ "file:///home/ana/b" }) }), false },
			{ "a second folder", nautilus({ locations = reply({ "file:///home/ana/a", "file:///home/ana/b" }) }), false },
		}
		for _, case in ipairs(cases) do
			local _, active = on_desktop(Folder, { case[2] }, function() return Folder.still_active(folder) end)
			helpers.assert_eq(active, case[3], case[1])
		end
	end)

	helpers.it("asks the window's own process to reveal a file, whatever the file is called", function()
		helpers.assert_eq(Folder.reveal_command({ bus = ":1.9" }, "/home/ana/l'été.txt"),
			"/usr/bin/gdbus call --session --timeout 2 --dest ':1.9' --object-path /org/freedesktop/FileManager1"
				.. " --method org.freedesktop.FileManager1.ShowItems '['\\''file:///home/ana/l%27%C3%A9t%C3%A9.txt'\\'']' ''")
	end)

	helpers.it("records its reads under its own module name", function()
		local restore = helpers.keep_loaded({ "core.logger.engine.shim" })
		local records, logger = {}, helpers.make_logger_stub()
		logger.debug = function(owner, _, detail) records[#records + 1] = { owner, detail } end
		package.loaded["core.logger.engine.shim"] = logger
		local ok, logged = pcall(helpers.fresh_module, MODULE)
		restore()
		assert(ok, logged)
		on_desktop(logged, { nautilus() }, logged.read_active_folder)
		on_desktop(logged, { nautilus(), nautilus({ xid = false }) }, logged.read_active_folder)
		helpers.assert_eq(records, { { MODULE, "Nautilus" }, { MODULE, "no_window" } })
	end)
end)

helpers.describe("file manager folder: availability and native ports", function()
	helpers.it("names each missing tool, and the file manager only when its tools are there", function()
		for _, tool in ipairs({ "xdotool", "xprop", "gdbus" }) do
			Folder._set_deps({ is_x11 = function() return true end, has_command = function(name) return name ~= tool end })
			local available, missing = Folder.available()
			Folder._reset_deps()
			helpers.assert_eq({ available, missing }, { false, "tool:" .. tool })
		end
		for _, installed in ipairs({ true, false }) do
			Folder._set_deps({ has_command = function(name) return installed and name == "nautilus" end })
			local supported = Folder.supported_installed()
			Folder._reset_deps()
			helpers.assert_eq(supported, installed)
		end
	end)

	helpers.it("probes the session and the trusted programs through the native ports", function()
		local Display = require("core.ui.engine.display_server")
		local kind = Display.kind
		local function availability(session, programs)
			Display.kind = function() return session end
			local result = helpers.with_available_programs(programs, function() return { Folder.available() } end)
			return result
		end
		local all = { xdotool = true, xprop = true, gdbus = true, nautilus = true }
		local ok, err = pcall(function()
			helpers.assert_eq(availability(Display.X11, all), { true })
			helpers.assert_eq(availability(Display.WAYLAND, all), { false, "session:x11" })
			helpers.assert_eq(availability(Display.UNKNOWN, all), { false, "session:x11" })
			helpers.assert_eq(availability(Display.X11, { xdotool = true, xprop = true, gdbus = true }), { false, "file_manager" })
		end)
		Display.kind = kind
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("file manager folder: the native reads", function()
	helpers.it("takes a command's output only when the command succeeded, and a real folder only", function()
		local Shell = require("core.process.adapters.shell_runner")
		local root = assert(luv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-folder-XXXXXX"))
		local file = root .. "/file"
		assert(assert(io.open(file, "w")):close())
		local shown, window_ok = root, true
		Shell._set_runner(function(command)
			if command:find("getactivewindow", 1, true) then return { ok = window_ok, output = "7\n" } end
			if command:find("/xprop ", 1, true) then return window_props() end
			return reply({ Folder.file_uri(shown) })
		end)
		local results = {}
		local ok, err = pcall(function()
			-- Earlier overrides are gone, and an override of one port keeps the others native.
			Folder._set_deps({ exec = function() return nil end })
			Folder._reset_deps()
			for _, path in ipairs({ root, file, root .. "/absent" }) do
				shown = path
				local folder, reason = Folder.read_active_folder()
				results[#results + 1] = folder and folder.path or reason
			end
			window_ok = false
			results[#results + 1] = select(2, Folder.read_active_folder())
		end)
		Shell._reset_runner()
		os.remove(file)
		luv.fs_rmdir(root)
		if not ok then error(err, 0) end
		helpers.assert_eq(results, { root, "not_directory", "not_directory", "no_window" })
	end)

	helpers.it("refuses the folder when its metadata cannot be read", function()
		local restore = helpers.keep_loaded({ "luv" })
		local real = package.loaded.luv
		local answers = {}
		local bindings = {
			absent = false, invalid = true,
			raising = { fs_stat = function() error("stat refused") end },
			healthy = { fs_stat = function() return { type = "directory" } end },
		}
		local preload = package.preload.luv
		local ok, err = pcall(function()
			for name, binding in pairs(bindings) do
				package.preload.luv = function()
					if binding == false then error("no luv") end
					return binding
				end
				local state = nautilus()
				Folder._set_deps({ exec = function(command)
					if command:find("getactivewindow", 1, true) then return state.xid end
					return command:find("/xprop ", 1, true) and state.props or state.locations
				end })
				package.loaded.luv = nil
				local folder, reason = Folder.read_active_folder()
				package.loaded.luv = real
				answers[name] = folder and folder.path or reason
			end
		end)
		Folder._reset_deps()
		package.preload.luv = preload
		restore()
		if not ok then error(err, 0) end
		helpers.assert_eq(answers, { absent = "not_directory", invalid = "not_directory",
			raising = "not_directory", healthy = "/home/ana/a" })
	end)
end)
