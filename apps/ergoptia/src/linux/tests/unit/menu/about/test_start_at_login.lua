--- tests/unit/menu/about/test_start_at_login.lua

--- ==============================================================================
--- MODULE: Login Startup Menu Tests
--- DESCRIPTION:
--- Exercises state queries and explicit changes without altering real startup.
--- ==============================================================================

local helpers = require("tests.helpers")
local Startup = require("onboarding.ui.menu_start_at_login")

helpers.describe("login startup", function()
	helpers.it("queries without changing startup and verifies both toggle directions (login-startup)", function()
		local enabled = false
		local changes = 0
		local function run(command)
			if command:match(" status$") then return true, enabled and "enabled\n" or "disabled\n" end
			changes = changes + 1
			enabled = command:match(" enable$") ~= nil
			return true, ""
		end
		helpers.assert_eq(Startup.enabled(run), false)
		helpers.assert_eq(changes, 0)
		helpers.assert_true(Startup.toggle(run))
		helpers.assert_true(enabled)
		helpers.assert_true(Startup.toggle(run))
		helpers.assert_eq(enabled, false)
		helpers.assert_eq(changes, 2)
	end)
	helpers.it("tells both confirmed directions, never a refused change (start-at-login-notice)", function()
		local enabled = false
		local told = {}
		local function notice(state) told[#told + 1] = state end
		local function run(command)
			if command:match(" status$") then return true, enabled and "enabled\n" or "disabled\n" end
			enabled = command:match(" enable$") ~= nil
			return true, ""
		end
		helpers.assert_true(Startup.toggle(run, notice))
		helpers.assert_true(Startup.toggle(run, notice))
		helpers.assert_eq(told, { true, false })
		helpers.assert_eq(Startup.toggle(function() return true, "disabled\n" end, notice), false)
		helpers.assert_eq(told, { true, false }, "an unconfirmed change tells nothing")
	end)
	helpers.it("the default notice reaches the notifier with the localized text (start-at-login-notice)", function()
		local previous = package.loaded["platform.system.notifier"]
		local sent = {}
		package.loaded["platform.system.notifier"] = { send = function(text, opts)
			sent[#sent + 1] = { text = text, level = opts.level }
			return true
		end }
		local okay, detail = pcall(function()
			local enabled = true
			helpers.assert_true(Startup.toggle(function(command)
				if command:match(" status$") then return true, enabled and "enabled\n" or "disabled\n" end
				enabled = command:match(" enable$") ~= nil
				return true, ""
			end))
		end)
		package.loaded["platform.system.notifier"] = previous
		assert(okay, detail)
		local i18n = require("core.i18n.engine.i18n")
		helpers.assert_eq(sent, { { text = i18n.get("notify.start_at_login.disabled"), level = "error" } })
		helpers.assert_true(sent[1].text ~= "notify.start_at_login.disabled", "the key is translated")
	end)
	helpers.it("a watched menu never waits for the helper, reads again at each build and redraws on a change (menu-build-no-fork)", function()
		local shell = require("core.process.adapters.shell_runner")
		local menu = helpers.load_module("onboarding.ui.menu_start_at_login")
		local pending, waited, redraws = {}, 0, 0
		shell._set_runner(function() waited = waited + 1; return "enabled\n" end)
		shell._set_async_runner(function(executable, args, options, callback)
			helpers.assert_eq({ executable, args[1], options.timeout_ms > 0 }, { "/bin/sh", "-c", true })
			helpers.assert_contains(args[2], "start_at_login.sh")
			pending[#pending + 1] = callback
			return {}
		end)
		local called, failure = pcall(function()
			menu.watch(function() redraws = redraws + 1 end)
			helpers.assert_eq(menu.snapshot(), {}, "not read yet: neither on, nor another installation's")
			helpers.assert_eq(#pending, 1, "one read at a time")
			pending[1]({ ok = true, stdout = "enabled\n" })
			helpers.assert_eq(redraws, 1)
			helpers.assert_eq(menu.snapshot(), { enabled = true, command_available = true })
			helpers.assert_eq(#pending, 2, "each build reads the entry again")
			pending[2]({ ok = true, stdout = "enabled\n" })
			helpers.assert_eq(redraws, 1, "an unchanged answer redraws nothing")
			-- Changed outside the menu.
			menu.snapshot(); pending[3]({ ok = true, stdout = "disabled\n" })
			helpers.assert_eq({ redraws, menu.snapshot().enabled }, { 2, false })
			helpers.assert_eq(waited, 0)
			-- A click reads for itself; the older background answer must not undo it.
			helpers.assert_eq(menu.enabled(), true)
			pending[4]({ ok = true, stdout = "disabled\n" })
			helpers.assert_eq({ redraws, menu.snapshot().enabled }, { 2, true })
			pending[5]({ ok = false, error = "timeout" })
			helpers.assert_eq({ redraws, menu.snapshot().enabled }, { 3, nil }, "a failed read is unknown, never the old answer")
		end)
		shell._reset_runner(); shell._reset_async_runner()
		if not called then error(failure, 0) end
	end)
	helpers.it("refuses failed queries, failed mutations and unconfirmed changes (login-startup)", function()
		helpers.assert_eq(Startup.toggle(function() return false, "" end), false)
		helpers.assert_eq(Startup.toggle(function(command)
			return command:match(" status$") ~= nil, "disabled\n"
		end), false)
		helpers.assert_eq(Startup.toggle(function() return true, "disabled\n" end), false)
	end)
	helpers.it("another startup command disables mutation without a false owned state (login-startup)", function()
		local commands = {}
		local function run(command)
			commands[#commands + 1] = command
			return true, "other\n"
		end
		helpers.assert_eq(Startup.command_available(run), false)
		helpers.assert_eq(Startup.enabled(run), nil)
		helpers.assert_eq(Startup.toggle(run), false)
		helpers.assert_eq(#commands, 3)
		for _, command in ipairs(commands) do
			helpers.assert_true(command:match(" status$") ~= nil, "no mutation crosses the existing helper")
		end
		helpers.assert_eq(Startup.command_available(function() return false, "" end), nil)
		helpers.assert_eq(Startup.command_available(function() return true, "enabled\n" end), true)
		helpers.assert_eq(Startup.command_available(function() return true, "disabled\n" end), true)
	end)
	helpers.it("logs a failed read once until a read succeeds, and every failed change (login-startup)", function()
		local previous_logger = package.loaded["core.logger.engine.shim"]
		local previous_subject = package.loaded["onboarding.ui.menu_start_at_login"]
		local logs = {}
		local logger = assert(dofile(require("core.fs.engine.paths").shared("core/logger/engine/init.lua")))
		logger.set_level("trace"); logger.set_sink(function(line) logs[#logs + 1] = line end)
		package.loaded["core.logger.engine.shim"] = logger
		local okay, detail = pcall(function()
			local subject = helpers.load_module("onboarding.ui.menu_start_at_login")
			local function failing() return false, "", "command exited with status 78" end
			helpers.assert_eq(subject.enabled(failing), nil)
			helpers.assert_eq(subject.command_available(failing), nil)
			local function count(pattern)
				local found = 0
				for _, line in ipairs(logs) do if line:find(pattern, 1, true) then found = found + 1 end end
				return found
			end
			helpers.assert_eq(count("Startup state could not be read: command exited with status 78."), 1)
			helpers.assert_eq(subject.enabled(function() return true, "disabled\n" end), false)
			-- The logger folds consecutive identical lines; a line between keeps this one apart.
			logger.info("test", "separator")
			helpers.assert_eq(subject.enabled(failing), nil)
			helpers.assert_eq(count("Startup state could not be read"), 2, "a success re-arms the log")
			helpers.assert_eq(subject.toggle(function(command)
				if command:match(" status$") then return true, "disabled\n" end
				return false, "", "command exited with status 78"
			end), false)
			helpers.assert_eq(count("Startup enable failed: command exited with status 78."), 1)
			helpers.assert_eq(subject.toggle(function() return true, "disabled\n" end), false)
			helpers.assert_eq(count("Startup enable was not confirmed by the next read."), 1)
		end)
		package.loaded["core.logger.engine.shim"], package.loaded["onboarding.ui.menu_start_at_login"] = previous_logger, previous_subject
		assert(okay, detail)
	end)
end)


--- Runs the genuine menu and shell capture against an installed private helper.
--- @param mode string Native metadata/retirement outcome supplied by systemctl.
--- @param body function Receives the menu, desktop path and actual command ledger.
local function with_installed_startup(mode, body)
	local uv, Paths = require("luv"), require("core.fs.engine.paths")
	local loaded = { "core.process.adapters.shell_runner", "onboarding.ui.menu_start_at_login" }
	local previous = {}
	for _, name in ipairs(loaded) do previous[name] = package.loaded[name] end
	local Shell, menu
	local source_root, original_root = Paths.driver_root(), Paths.driver_root
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-login-menu-XXXXXX"))
	local prefix = root .. "/a space d'été Ω"
	local environment = { PATH = root .. "/commands:" .. assert(os.getenv("PATH")), XDG_CONFIG_HOME = root .. "/config",
		XDG_RUNTIME_DIR = root .. "/runtime", ERGOPTI_TEST_MODE = mode, ERGOPTI_TEST_CALLS = root .. "/calls",
		ERGOPTI_TEST_FRAGMENT = root .. "/owned.service" }
	local saved = {}
	for key in pairs(environment) do saved[key] = os.getenv(key) end
	local okay, detail = xpcall(function()
		Shell = helpers.load_module("core.process.adapters.shell_runner")
		menu = helpers.load_module("onboarding.ui.menu_start_at_login")
		for _, relative in ipairs({ "/a space d'été Ω", "/a space d'été Ω/lib", "/a space d'été Ω/lib/ergopti",
			"/a space d'été Ω/lib/ergopti/linux", "/a space d'été Ω/lib/ergopti/linux/install", "/commands", "/runtime" }) do
			assert(uv.fs_mkdir(root .. relative, 448))
		end
		local function write(path, text)
			local file = assert(io.open(path, "wb")); assert(file:write(text)); assert(file:close())
		end
		assert(uv.fs_mkdir(prefix .. "/lib/ergopti/linux/install/startup", 448))
		for _, name in ipairs({ "start_at_login.sh", "startup/desktop_entry.sh", "config_home.sh" }) do
			local file = assert(io.open(source_root .. "/install/" .. name, "rb"))
			local text = assert(file:read("*a")); assert(file:close())
			write(prefix .. "/lib/ergopti/linux/install/" .. name, text)
		end
		require("tests.support.shell_messages_fixture").provide(prefix .. "/lib/ergopti/linux/install")
		local calls = root .. "/calls"
		write(root .. "/owned.service", "[Service]\nExecStart=" .. prefix .. "/bin/ergopti-hotstrings --tray\n")
		write(root .. "/commands/systemctl", [[#!/bin/bash
printf '%s\n' "$*" >> "$ERGOPTI_TEST_CALLS"
if [ "$2" = is-enabled ]; then exit 1; fi
if [ "$4" = list-unit-files ]; then
 if [ "$ERGOPTI_TEST_MODE" = query-refusal ]; then exit 23; fi
 if [ "$ERGOPTI_TEST_MODE" = absent ] || [ "$ERGOPTI_TEST_MODE" = near-miss ]; then
  [ "$#" -eq 4 ] || exit 1
  if [ "$ERGOPTI_TEST_MODE" = near-miss ]; then
   printf '%s\n' 'fooergopti-hotstrings.service disabled enabled' 'ergopti-hotstrings.service.other disabled enabled'
  fi
 else printf '%s\n' 'ergopti-hotstrings.service disabled enabled'; fi
 exit 0
fi
if [ "$2" = show ]; then printf 'FragmentPath=%s\nDropInPaths=\n' "$ERGOPTI_TEST_FRAGMENT"; exit 0; fi
if [ "$2 $3" = '--no-reload disable' ] && [ "$ERGOPTI_TEST_MODE" = present ]; then exit 0; fi
exit 24
]])
		assert(uv.fs_chmod(root .. "/commands/systemctl", 493))
		for key, value in pairs(environment) do assert(uv.os_setenv(key, value)) end
		Paths.driver_root = function() return prefix .. "/lib/ergopti/linux" end
		body(menu, root .. "/config/autostart/ergopti-hotstrings.desktop", function()
			local file = assert(io.open(calls, "rb")); local text = assert(file:read("*a")); assert(file:close()); return text
		end)
	end, debug.traceback)
	Paths.driver_root = original_root
	for key in pairs(environment) do
		if saved[key] == nil then assert(uv.os_unsetenv(key)) else assert(uv.os_setenv(key, saved[key])) end
	end
	for _, name in ipairs(loaded) do package.loaded[name] = previous[name] end
	if Shell then assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(root))) else assert(uv.fs_rmdir(root)) end
	if not okay then error(detail, 0) end
end

helpers.describe("installed login startup menu and native helper", function()
	for _, mode in ipairs({ "absent", "near-miss", "present" }) do
		helpers.it("(login-native-helper) confirms both toggles with " .. mode .. " unit metadata", function()
			with_installed_startup(mode, function(menu, desktop, ledger)
				helpers.assert_eq(menu.enabled(), false)
				helpers.assert_eq(menu.command_available(), true)
				helpers.assert_eq(menu.toggle(), true)
				helpers.assert_eq(menu.enabled(), true)
				helpers.assert_eq(menu.toggle(), true)
				helpers.assert_eq(menu.enabled(), false)
				local file = assert(io.open(desktop, "rb")); local bytes = assert(file:read("*a")); assert(file:close())
				helpers.assert_true(bytes:find("Hidden=true", 1, true) ~= nil)
				local calls = ledger()
				local _, disables = calls:gsub("%-%-no%-reload disable ergopti%-hotstrings%.service", "")
				helpers.assert_eq(disables, mode == "present" and 2 or 0)
				helpers.assert_true(calls:find("list-unit-files", 1, true) ~= nil)
			end)
		end)
	end
	for _, mode in ipairs({ "query-refusal", "mutation-refusal" }) do
		helpers.it("(login-native-helper) refuses " .. mode .. " without publishing startup", function()
			with_installed_startup(mode, function(menu, desktop, ledger)
				helpers.assert_eq(menu.command_available(), true)
				helpers.assert_eq(menu.enabled(), false)
				helpers.assert_eq(menu.toggle(), false)
				local file = io.open(desktop, "rb")
				if file then assert(file:close()) end
				helpers.assert_nil(file)
				helpers.assert_eq(menu.enabled(), false)
				local calls = ledger()
				helpers.assert_true(calls:find("list-unit-files", 1, true) ~= nil)
				helpers.assert_nil(calls:find("--now", 1, true))
			end)
		end)
	end
end)

--- Runs the genuine menu and helper against a private source checkout (SAD-1).
--- @param body function Receives the menu, the checkout's launcher, the entry path and a writer.
local function with_source_startup(body)
	local uv, Paths = require("luv"), require("core.fs.engine.paths")
	local loaded = { "core.process.adapters.shell_runner", "onboarding.ui.menu_start_at_login" }
	local previous = {}
	for _, name in ipairs(loaded) do previous[name] = package.loaded[name] end
	local Shell
	local source_root, original_root = Paths.driver_root(), Paths.driver_root
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-source-login-XXXXXX"))
	local driver = root .. "/clone d'été/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"]
	local environment = { PATH = root .. "/commands:" .. assert(os.getenv("PATH")), XDG_CONFIG_HOME = root .. "/config" }
	local saved = {}
	for key in pairs(environment) do saved[key] = os.getenv(key) end
	local function write(path, text)
		local file = assert(io.open(path, "wb")); assert(file:write(text)); assert(file:close())
	end
	local okay, detail = xpcall(function()
		Shell = helpers.load_module("core.process.adapters.shell_runner")
		local menu = helpers.load_module("onboarding.ui.menu_start_at_login")
		assert(Shell.run(helpers.program("mkdir") .. " -p -- " .. Shell.quote(driver .. "/install") .. " " .. Shell.quote(driver .. "/bin")
			.. " " .. Shell.quote(driver .. "/../common/core/i18n/data/locales") .. " " .. Shell.quote(root .. "/commands")))
		assert(uv.fs_mkdir(driver .. "/install/startup", 448))
		for _, name in ipairs({ "start_at_login.sh", "startup/desktop_entry.sh", "config_home.sh" }) do
			local file = assert(io.open(source_root .. "/install/" .. name, "rb"))
			local text = assert(file:read("*a")); assert(file:close())
			write(driver .. "/install/" .. name, text)
		end
		require("tests.support.shell_messages_fixture").provide(driver .. "/install")
		write(driver .. "/install/ergopti-hotstrings", "#!/usr/bin/env bash\n")
		write(driver .. "/../common/core/i18n/data/locales/en.json", "{}\n")
		-- No user unit and no enabled service: the XDG entry alone is the startup.
		write(root .. "/commands/systemctl", "#!/bin/bash\nif [ \"$2\" = is-enabled ]; then exit 1; fi\nexit 0\n")
		assert(uv.fs_chmod(root .. "/commands/systemctl", 493))
		for key, value in pairs(environment) do assert(uv.os_setenv(key, value)) end
		Paths.driver_root = function() return driver end
		body(menu, driver .. "/install/ergopti-hotstrings", root .. "/config/autostart/ergopti-source.desktop", write)
	end, debug.traceback)
	Paths.driver_root = original_root
	for key in pairs(environment) do
		if saved[key] == nil then assert(uv.os_unsetenv(key)) else assert(uv.os_setenv(key, saved[key])) end
	end
	for _, name in ipairs(loaded) do package.loaded[name] = previous[name] end
	if Shell then assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(root))) end
	if not okay then error(detail, 0) end
end

--- Reads a whole file.
local function read_file(path)
	local file = assert(io.open(path, "rb")); local text = assert(file:read("*a")); assert(file:close()); return text
end

helpers.describe("login startup on a source run (SAD-1)", function()
	helpers.it("(login-source-run) starts the checkout's own launcher by absolute path", function()
		with_source_startup(function(menu, launcher, desktop)
			helpers.assert_eq(menu.command_available(), true)
			helpers.assert_eq(menu.enabled(), false)
			helpers.assert_eq(menu.toggle(), true)
			helpers.assert_eq(menu.enabled(), true)
			-- The standalone installer's entry name stays free (install.sh refuses an
			-- ergopti-hotstrings entry it does not own).
			helpers.assert_nil(io.open(desktop:gsub("ergopti%-source", "ergopti-hotstrings"), "rb"))
			local bytes = read_file(desktop)
			helpers.assert_true(bytes:find('Exec=/bin/bash "' .. launcher .. '" --tray\n', 1, true) ~= nil, bytes)
			helpers.assert_true(bytes:find("Hidden=false", 1, true) ~= nil)
			helpers.assert_eq(menu.toggle(), true)
			helpers.assert_eq(menu.enabled(), false)
			helpers.assert_true(read_file(desktop):find("Hidden=true", 1, true) ~= nil)
		end)
	end)
	helpers.it("(login-source-run) reports an entry whose launcher is gone and rewrites it on enable", function()
		with_source_startup(function(menu, launcher, desktop, write)
			assert(require("core.process.adapters.shell_runner").run(helpers.program("mkdir") .. " -p -- "
				.. require("core.process.adapters.shell_runner").quote(desktop:match("^(.*)/[^/]+$"))))
			write(desktop, '[Desktop Entry]\nType=Application\nName=Ergopti\n'
				.. 'Exec=/bin/bash "/moved/clone/' .. require("core.text._generated.repo_paths").ids["ergoptia.linux"] .. '/install/ergopti-hotstrings" --tray\n'
				.. 'Terminal=false\nHidden=false\nX-Ergopti-Startup=true\n')
			local previous_logger = package.loaded["core.logger.engine.shim"]
			local logs = {}
			local logger = assert(dofile(require("core.fs.engine.paths").shared("core/logger/engine/init.lua")))
			logger.set_level("trace"); logger.set_sink(function(line) logs[#logs + 1] = line end)
			package.loaded["core.logger.engine.shim"] = logger
			local ok, failure = pcall(function()
				local subject = helpers.load_module("onboarding.ui.menu_start_at_login")
				helpers.assert_eq(subject.enabled(), false, "a gone launcher starts nothing")
				helpers.assert_eq(subject.command_available(), true, "the entry is ours to rewrite")
				local warned = 0
				for _, line in ipairs(logs) do
					if line:find("names a launcher that no longer exists", 1, true) then warned = warned + 1 end
				end
				helpers.assert_eq(warned, 1, "the stale entry is said once")
				helpers.assert_eq(subject.toggle(), true)
				helpers.assert_eq(subject.enabled(), true)
				helpers.assert_true(read_file(desktop):find('Exec=/bin/bash "' .. launcher .. '" --tray\n', 1, true) ~= nil)
			end)
			package.loaded["core.logger.engine.shim"] = previous_logger
			assert(ok, failure)
		end)
	end)
	helpers.it("(login-source-run) keeps a live foreign entry as another command", function()
		with_source_startup(function(menu, _, desktop, write)
			assert(require("core.process.adapters.shell_runner").run(helpers.program("mkdir") .. " -p -- "
				.. require("core.process.adapters.shell_runner").quote(desktop:match("^(.*)/[^/]+$"))))
			write(desktop, '[Desktop Entry]\nType=Application\nExec=/bin/bash "/bin/sh" --tray\n'
				.. 'X-Ergopti-Startup=true\n')
			helpers.assert_eq(menu.command_available(), false)
			helpers.assert_eq(menu.toggle(), false)
			helpers.assert_true(read_file(desktop):find('Exec=/bin/bash "/bin/sh" --tray', 1, true) ~= nil)
		end)
	end)
end)

--- Runs the genuine menu and helper as an AppImage daemon: the driver inside a
--- mounted AppDir, the .AppImage file outside it.
--- @param body function Receives the menu, the .AppImage file and the entry path.
local function with_appimage_startup(body)
	local uv, Paths = require("luv"), require("core.fs.engine.paths")
	local loaded = { "core.process.adapters.shell_runner", "onboarding.ui.menu_start_at_login", "updater.engine.installer" }
	local previous = {}
	for _, name in ipairs(loaded) do previous[name] = package.loaded[name] end
	local Shell
	local source_root, original_root = Paths.driver_root(), Paths.driver_root
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-appimage-login-XXXXXX"))
	local mount = root .. "/.mount_ErgoptX"
	local driver = mount .. "/usr/lib/ergopti"
	local image = root .. "/Applications d'été/Ergoptia-x86_64.AppImage"
	local environment = { PATH = root .. "/commands:" .. assert(os.getenv("PATH")), XDG_CONFIG_HOME = root .. "/config",
		APPDIR = mount, APPIMAGE = image }
	local saved = {}
	for key in pairs(environment) do saved[key] = os.getenv(key) end
	local function write(path, text)
		local file = assert(io.open(path, "wb")); assert(file:write(text)); assert(file:close())
	end
	local okay, detail = xpcall(function()
		Shell = helpers.load_module("core.process.adapters.shell_runner")
		helpers.load_module("updater.engine.installer")
		local menu = helpers.load_module("onboarding.ui.menu_start_at_login")
		assert(Shell.run(helpers.program("mkdir") .. " -p -- " .. Shell.quote(driver .. "/install") .. " " .. Shell.quote(driver .. "/bin")
			.. " " .. Shell.quote(image:match("^(.*)/[^/]+$")) .. " " .. Shell.quote(root .. "/commands")))
		assert(uv.fs_mkdir(driver .. "/install/startup", 448))
		for _, name in ipairs({ "start_at_login.sh", "startup/desktop_entry.sh", "config_home.sh" }) do
			local file = assert(io.open(source_root .. "/install/" .. name, "rb"))
			local text = assert(file:read("*a")); assert(file:close())
			write(driver .. "/install/" .. name, text)
		end
		require("tests.support.shell_messages_fixture").provide(driver .. "/install")
		-- The AppDir carries the checkout's source launcher like the real AppImage does.
		write(driver .. "/install/ergopti-hotstrings", "#!/usr/bin/env bash\n")
		write(image, "AppImage stand-in\n")
		write(root .. "/commands/systemctl", "#!/bin/bash\nif [ \"$2\" = is-enabled ]; then exit 1; fi\nexit 0\n")
		assert(uv.fs_chmod(root .. "/commands/systemctl", 493))
		for key, value in pairs(environment) do assert(uv.os_setenv(key, value)) end
		Paths.driver_root = function() return driver end
		body(menu, image, root .. "/config/autostart/ergopti-appimage.desktop")
	end, debug.traceback)
	Paths.driver_root = original_root
	for key in pairs(environment) do
		if saved[key] == nil then assert(uv.os_unsetenv(key)) else assert(uv.os_setenv(key, saved[key])) end
	end
	for _, name in ipairs(loaded) do package.loaded[name] = previous[name] end
	if Shell then assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(root))) end
	if not okay then error(detail, 0) end
end

helpers.describe("login startup of an AppImage", function()
	helpers.it("(login-appimage) starts the .AppImage file itself, never the mounted AppDir", function()
		with_appimage_startup(function(menu, image, desktop)
			helpers.assert_eq(menu.command_available(), true, "an AppImage can own its login startup")
			helpers.assert_eq(menu.enabled(), false)
			helpers.assert_eq(menu.toggle(), true)
			helpers.assert_eq(menu.enabled(), true)
			local bytes = read_file(desktop)
			helpers.assert_true(bytes:find('Exec="' .. image .. '" --session-start --tray\n', 1, true) ~= nil, bytes)
			helpers.assert_nil(bytes:find(".mount_", 1, true), "the mount disappears with this process")
			helpers.assert_nil(bytes:find("/bin/bash", 1, true), "an AppImage is no Bash script")
			helpers.assert_eq(menu.toggle(), true)
			helpers.assert_eq(menu.enabled(), false)
			helpers.assert_true(read_file(desktop):find("Hidden=true", 1, true) ~= nil)
		end)
	end)
end)
