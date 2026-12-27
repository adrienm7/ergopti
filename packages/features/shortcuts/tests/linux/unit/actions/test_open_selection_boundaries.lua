--- tests/unit/shortcuts/actions/test_open_selection_boundaries.lua

--- ==============================================================================
--- MODULE: copy_selected_path against the Linux session (refusals and ports)
--- DESCRIPTION:
--- Drives the real open_selection module with only the session boundaries
--- replaced (window information, AT-SPI, clipboard, notifier, opener), then
--- checks what reaches the user and the log when something is refused.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"shortcuts.engine.open_selection", "core.logger.engine.shim", "core.i18n.engine.i18n",
	"apps.adapters.desktop_opener", "core.fs.adapters.file_system", "platform.system.notifier",
	"platform.focus.window_info", "platform.focus.atspi_focus", "gestures.engine.combo_emitter",
	"clipboard.adapters.clipboard", "core.events.loop",
}

local MANAGER = "nautilus"

--- @param world table Session state, filled by the stubs.
local function install_session(world)
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return world.messages[key] or (key .. " %s") end }
	package.loaded["apps.adapters.desktop_opener"] = { open = function(target, on_done)
		world.opened[#world.opened + 1] = target
		if world.answer then on_done(world.answer) end
		return world.request
	end }
	package.loaded["core.fs.adapters.file_system"] = {
		exists = function(path) return world.files[path] == true end,
		path_status = function(path) return world.status(path) end,
	}
	package.loaded["platform.system.notifier"] = { send = function(message, options)
		world.notices[#world.notices + 1] = { message, options.level }
		return world.shown
	end }
	package.loaded["platform.focus.window_info"] = { focused_snapshot = function() return world.window() end }
	package.loaded["platform.focus.atspi_focus"] = { get_context_snapshot = function() return world.atspi() end }
	package.loaded["gestures.engine.combo_emitter"] = { press = function(combo)
		world.pressed[#world.pressed + 1] = combo
		return true
	end }
	package.loaded["core.events.loop"] = { sleep_ms = function() end }
	package.loaded["clipboard.adapters.clipboard"] = {
		read_selection_uri_list = function(press) return world.read(press) end,
		write = function(text) world.written[#world.written + 1] = text; return world.writes end,
	}
end

--- @param body function fn(Subject, world)
local function with_session(body)
	local saved = {}
	for index, name in ipairs(OWNED) do saved[index] = package.loaded[name] end
	local ok, err = pcall(function()
		local world = { logs = {}, notices = {}, opened = {}, pressed = {}, written = {}, files = {},
			messages = {}, shown = true, writes = true, request = {}, answer = { ok = true } }
		world.status = function() return "absent" end
		world.window = function() return { appId = MANAGER }, "x11:one" end
		world.atspi = function() return nil, false end
		world.read = function(press)
			press("ctrl+c")
			return true, "file:///tmp/a\n"
		end
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
			logger[level] = function(_, fmt, ...)
				world.logs[#world.logs + 1] = level .. " " .. string.format(tostring(fmt), ...)
			end
		end
		package.loaded["core.logger.engine.shim"] = logger
		install_session(world)
		package.loaded["shortcuts.engine.open_selection"] = nil
		body(require("shortcuts.engine.open_selection"), world)
	end)
	for index, name in ipairs(OWNED) do package.loaded[name] = saved[index] end
	if not ok then error(err, 0) end
end

--- @param world table
--- @param text string
--- @return boolean
local function logged(world, text)
	return table.concat(world.logs, "\n"):find(text, 1, true) ~= nil
end

local function no_primary() error("the primary selection must not be read") end

helpers.describe("copy_selected_path: what xdg-open receives", function()
	helpers.it("opens a link and logs the outcome", function()
		with_session(function(Subject, world)
			helpers.assert_eq(Subject.open("a.org"), true)
			helpers.assert_eq(world.opened, { "https://a.org" })
			helpers.assert_true(logged(world, "start Opening the selected url"))
			helpers.assert_true(logged(world, "success xdg-open accepted the selected url."))
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("tells the user when xdg-open refused or did not start", function()
		with_session(function(Subject, world)
			world.messages["open_target.open_failed"] = "No %s here %s"
			world.answer = { ok = false }
			helpers.assert_eq(Subject.open("a.org"), true)
			world.answer, world.request = nil, nil
			helpers.assert_eq(Subject.open("a.org"), false)
			helpers.assert_eq(world.notices,
				{ { "No \226\128\166 here \226\128\166", "error" }, { "No \226\128\166 here \226\128\166", "error" } })
			helpers.assert_true(logged(world, "error Could not open the selected target (failed)."))
			helpers.assert_true(not logged(world, "warn"))
		end)
	end)

	helpers.it("logs a notice that was not shown", function()
		with_session(function(Subject, world)
			world.shown = "yes"
			helpers.assert_eq(Subject.open("notes.txt"), false)
			helpers.assert_true(logged(world, "warn The selected-target notice was not shown."))
		end)
	end)

	helpers.it("reports each reason with its own message", function()
		with_session(function(Subject, world)
			for _, case in ipairs({
				{ "notes.txt", "open_target.bare_file_name" },
				{ "HKCU", "open_target.windows_only" },
				{ "/nowhere", "open_target.missing_path" },
			}) do
				helpers.assert_eq(Subject.open(case[1]), false)
				helpers.assert_eq(world.notices[#world.notices], { case[2] .. " \226\128\166", "error" })
			end
			helpers.assert_eq(#world.opened, 0)
		end)
	end)

	helpers.it("warns about an empty selection without opening or notifying", function()
		with_session(function(Subject, world)
			helpers.assert_eq(Subject.open("  "), false)
			helpers.assert_eq(#world.opened + #world.notices, 0)
			helpers.assert_true(logged(world, "no primary selection to open"))
		end)
	end)

end)

helpers.describe("copy_selected_path: searches and exact paths", function()
	helpers.it("searches plain text", function()
		with_session(function(Subject, world)
			helpers.assert_eq(Subject.open("a & b"), true)
			helpers.assert_eq(world.opened, { "https://www.google.com/search?q=a%20%26%20b" })
		end)
	end)

	helpers.it("opens the exact path when it exists, the cleaned one when it does not", function()
		with_session(function(Subject, world)
			world.files = { ["/tmp/a"] = true, ["/tmp/a."] = true }
			world.status = function() return "present" end
			helpers.assert_eq(Subject.open("/tmp/a."), true)
			world.status = function() return "absent" end
			helpers.assert_eq(Subject.open("/tmp/a."), true)
			helpers.assert_eq(world.opened, { "/tmp/a.", "/tmp/a" })
		end)
	end)

	helpers.it("opens nothing when the exact path cannot be examined", function()
		with_session(function(Subject, world)
			world.files = { ["/tmp/a"] = true }
			world.status = function() return "error" end
			helpers.assert_eq(Subject.open("/tmp/a."), false)
			world.status = function() error("stat") end
			helpers.assert_eq(Subject.open("/tmp/a."), false)
			helpers.assert_eq(#world.opened, 0)
			helpers.assert_eq(#world.notices, 2)
		end)
	end)
end)

helpers.describe("copy_selected_path: the file manager's selection", function()
	helpers.it("sends Ctrl+C to the manager and copies the paths", function()
		with_session(function(Subject, world)
			world.messages["shortcuts.copy_path_notif"] = "Copied %s"
			helpers.assert_eq(Subject.copy_selected_path(no_primary), true)
			helpers.assert_eq(world.pressed, { "ctrl+c" })
			helpers.assert_eq(world.written, { "/tmp/a" })
			helpers.assert_eq(world.notices, { { "Copied \226\128\166", "success" } })
			helpers.assert_true(logged(world, "success Copied the path of 1 selected item(s)"))
			helpers.assert_true(not logged(world, "warn"))
		end)
	end)

	helpers.it("sends no key once another window has the focus", function()
		with_session(function(Subject, world)
			local window = "x11:one"
			world.window = function() return { appId = MANAGER }, window end
			local pressed
			world.read = function(press)
				window = "x11:two"
				pressed = press("ctrl+c")
				return false, "", "refused"
			end
			helpers.assert_eq(Subject.copy_selected_path(no_primary), false)
			helpers.assert_eq(pressed, false)
			helpers.assert_eq(#world.pressed, 0)
			helpers.assert_true(not logged(world, "could not be read"))
		end)
	end)

	helpers.it("logs a selection that cannot be read, is not local files or cannot be written", function()
		with_session(function(Subject, world)
			world.read = function() return false, "", "timeout" end
			helpers.assert_eq(Subject.copy_selected_path(no_primary), false)
			helpers.assert_true(logged(world, "selection could not be read (timeout)."))
			world.read = function() return true, "http://a.org/x\n" end
			helpers.assert_eq(Subject.copy_selected_path(no_primary), false)
			helpers.assert_true(logged(world, "not a list of local files ("))
			world.read = function() return true, "file:///tmp/a\nfile:///tmp/b\n" end
			world.writes = "yes"
			helpers.assert_eq(Subject.copy_selected_path(no_primary), false)
			helpers.assert_true(logged(world, "the 2 selected path(s) could not be written"))
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("logs a copied-path notice that was not shown", function()
		with_session(function(Subject, world)
			world.shown = false
			helpers.assert_eq(Subject.copy_selected_path(no_primary), true)
			helpers.assert_true(logged(world, "warn The copied-path notice was not shown."))
		end)
	end)

end)

helpers.describe("copy_selected_path: a manager with nothing to copy", function()
	helpers.it("opens the primary selection when no file is selected", function()
		with_session(function(Subject, world)
			for _, answer in ipairs({
				{ false, "", "no_file_selection" },
				{ true, "" },
			}) do
				world.read = function() return answer[1], answer[2], answer[3] end
				helpers.assert_eq(Subject.copy_selected_path(function() return "a.org" end), true)
			end
			helpers.assert_eq(world.opened, { "https://a.org", "https://a.org" })
			helpers.assert_true(logged(world, "no file is selected in " .. MANAGER))
		end)
	end)
end)

--- @param world table
--- @param bus any
--- @param path any
--- @param conclusive any
local function atspi(world, app, bus, path, conclusive)
	world.atspi = function()
		return { app_id = app, window_bus_name = bus, window_object_path = path }, conclusive
	end
end

helpers.describe("copy_selected_path: who has the focus", function()
	helpers.it("takes the manager's window from AT-SPI when the compositor names none", function()
		with_session(function(Subject, world)
			world.window = function() return { appId = "" }, "ignored" end
			atspi(world, MANAGER, ":1.4", "/w", true)
			helpers.assert_eq(Subject.copy_selected_path(no_primary), true)
			local retained = Subject.capture_file_manager()
			helpers.assert_eq(retained(), true)
			atspi(world, MANAGER, ":1.4", "/other", true)
			helpers.assert_eq(retained(), false)
		end)
	end)

	helpers.it("retains no window without a conclusive, complete identity", function()
		with_session(function(Subject, world)
			world.window = function() return nil, nil end
			for _, snapshot in ipairs({
				{ MANAGER, ":1", "/w", false }, { MANAGER, nil, "/w", true }, { MANAGER, ":1", 4, true },
			}) do
				atspi(world, snapshot[1], snapshot[2], snapshot[3], snapshot[4])
				helpers.assert_eq(Subject.capture_file_manager(), nil)
			end
			world.atspi = function() return nil, true end
			helpers.assert_eq(Subject.capture_file_manager(), nil)
			atspi(world, "firefox", ":1", "/w", true)
			helpers.assert_eq(Subject.capture_file_manager(), nil)
		end)
	end)

	helpers.it("refuses a manager whose window has an empty or non-text identity", function()
		with_session(function(Subject, world)
			for _, identity in ipairs({ "", 5 }) do
				world.window = function() return { appId = MANAGER }, identity end
				helpers.assert_eq(Subject.capture_file_manager(), nil)
				helpers.assert_eq(Subject.copy_selected_path(no_primary), false)
			end
			helpers.assert_true(logged(world, "warn copy_selected_path: the file-manager window identity is unavailable."))
			helpers.assert_eq(#world.written + #world.opened, 0)
		end)
	end)

	helpers.it("treats a window whose application is not text as unnamed", function()
		with_session(function(Subject, world)
			world.window = function() return { appId = 7 }, "x11:one" end
			atspi(world, MANAGER, ":1", "/w", true)
			helpers.assert_eq(Subject.copy_selected_path(no_primary), true)
		end)
	end)

end)

helpers.describe("copy_selected_path: a focus that moves or cannot be read", function()
	helpers.it("stops authorizing once the focus cannot be read or leaves the manager", function()
		with_session(function(Subject, world)
			local retained = Subject.capture_file_manager()
			world.window = function() error("gone") end
			helpers.assert_eq(retained(), false)
			helpers.assert_eq(Subject.capture_file_manager(), nil)
			world.window = function() return { appId = "firefox" }, "x11:one" end
			helpers.assert_eq(retained(), false)
		end)
	end)

	helpers.it("asks the active frame for the application and opens when it is no manager", function()
		with_session(function(Subject, world)
			world.window = function() error("no compositor") end
			atspi(world, "firefox", ":1", "/w", true)
			helpers.assert_eq(Subject.copy_selected_path(function() return "a.org" end), true)
			helpers.assert_eq(#world.written, 0)
			helpers.assert_true(logged(world, "info copy_selected_path: the AT-SPI active frame names the application 'firefox'."))
			world.atspi = function() return nil, false end
			world.logs = {}
			helpers.assert_eq(Subject.copy_selected_path(function() return "a.org" end), true)
			helpers.assert_true(not logged(world, "active frame"))
		end)
	end)
end)

helpers.describe("copy_selected_path: what the log and the window say", function()
	helpers.it("names the module and the kind it opens", function()
		with_session(function(Subject, world)
			local logger = package.loaded["core.logger.engine.shim"]
			local tags, start = {}, logger.start
			logger.start = function(tag, ...)
				tags[#tags + 1] = tag
				return start(tag, ...)
			end
			helpers.assert_eq(Subject.open("two words"), true)
			helpers.assert_eq(tags, { "shortcuts.open_selection" })
			helpers.assert_true(logged(world, "start Opening the selected search"))
		end)
	end)

	helpers.it("examines no exact path for a path that has none", function()
		with_session(function(Subject, world)
			world.files = { ["/tmp/a"] = true }
			world.status = function(path) assert(type(path) == "string"); return "absent" end
			helpers.assert_eq(Subject.open("/tmp/a"), true)
			helpers.assert_eq(world.opened, { "/tmp/a" })
		end)
	end)

	helpers.it("treats a window without an application name as unnamed", function()
		with_session(function(Subject, world)
			world.window = function() return { appId = "" }, "x11:one" end
			world.atspi = function()
				return { app_id = MANAGER, window_bus_name = ":1", window_object_path = "/w" }, true
			end
			helpers.assert_eq(Subject.copy_selected_path(no_primary), true)
		end)
	end)

	helpers.it("keeps the compositor's application when AT-SPI names another", function()
		with_session(function(Subject, world)
			world.window = function() return { appId = MANAGER }, nil end
			world.atspi = function()
				return { app_id = "firefox", window_bus_name = ":1", window_object_path = "/w" }, true
			end
			helpers.assert_eq(Subject.copy_selected_path(no_primary), false)
			helpers.assert_true(not logged(world, "active frame"))
		end)
	end)

	helpers.it("asks the active frame when the focus snapshot names an empty application", function()
		with_session(function(Subject, world)
			Subject._set_deps_for_test({
				focused_context = function() return "", nil end,
				active_frame_app = function() return "firefox" end,
			})
			helpers.assert_eq(Subject.copy_selected_path(function() return "a.org" end), true)
			helpers.assert_true(logged(world, "names the application 'firefox'"))
			Subject._set_deps_for_test({ focused_context = function() return MANAGER, "" end })
			helpers.assert_eq(Subject.capture_file_manager(), nil)
			Subject._set_deps_for_test(nil)
		end)
	end)

	helpers.it("takes the AT-SPI identity when the compositor's is empty", function()
		with_session(function(Subject, world)
			world.window = function() return { appId = MANAGER }, "" end
			world.atspi = function()
				return { app_id = MANAGER, window_bus_name = ":1", window_object_path = "/w" }, true
			end
			local retained = Subject.capture_file_manager()
			helpers.assert_eq(type(retained), "function")
			helpers.assert_eq(retained(), true)
		end)
	end)
end)
