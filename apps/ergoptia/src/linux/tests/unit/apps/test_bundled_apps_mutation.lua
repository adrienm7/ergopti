--- tests/unit/apps/test_bundled_apps_mutation.lua

--- ==============================================================================
--- MODULE: Linux Bundled Apps Launcher Boundary Tests
--- DESCRIPTION:
--- Pins apps/ui/bundled_apps.lua: the exact words, environment, desktop entries,
--- registration steps and log lines of a launch, and the default native ports
--- over a luv double and a real folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote
local APP_FOLDER = require("core.fs.engine.app_dirs").linux.folder_name

local LOGGER = "core.logger.engine.shim"

--- The entry script the launcher hands the interpreter for one bundled app: a
--- spawned argument asserted by value, never a source file this test reads.
local function app_script(name)
	return "apps/" .. name .. ".lua"
end

--- Runs the body with package.loaded entries replaced.
local function with_modules(modules, body)
	local previous = {}
	for name, value in pairs(modules) do
		previous[name] = package.loaded[name]
		package.loaded[name] = value
	end
	local ok, err = pcall(body)
	for name in pairs(modules) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- A fresh launcher module with a recording logger.
local function launcher(body, modules)
	local logs = {}
	local logger = {}
	for _, level in ipairs({ "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			logs[#logs + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
		end
	end
	local all = { [LOGGER] = logger }
	for name, value in pairs(modules or {}) do all[name] = value end
	with_modules(all, function() body(helpers.fresh_module("apps.ui.bundled_apps"), logs) end)
end

local function fake_deps(overrides)
	local state = { spawned = {}, writes = {} }
	local deps = {
		exepath = function() return "/i" end,
		driver_root = function() return "/drv" end,
		locales_dir = function() return "/loc" end,
		locale = function() return "fr" end,
		text = function(key) return "[" .. key .. "]" end,
		icon = function(id) return "/icons/" .. id end,
		getenv = function() return nil end,
		data_home = function() return "/d" end,
		spawn = function(executable, args, environment, on_exit)
			state.spawned[#state.spawned + 1] = { executable, args, environment, on_exit }
			return true
		end,
		write_file = function(path, text) state.writes[#state.writes + 1] = { path, text }; return true end,
	}
	for key, value in pairs(overrides or {}) do deps[key] = value end
	return deps, state
end

local function paths_environment(extra)
	local list = { { "LUA_PATH", package.path }, { "LUA_CPATH", package.cpath } }
	for _, pair in ipairs(extra or {}) do list[#list + 1] = pair end
	return list
end

local function tools(update, default)
	return { ["update-mime-database"] = update, ["xdg-mime"] = default }
end





-- ========================
-- ========================
-- ======= 1/ Texts =======
-- ========================
-- ========================

helpers.describe("Bundled apps launcher: texts", function()
	helpers.it("lists exactly the two bundled apps", function()
		launcher(function(Apps)
			helpers.assert_eq(Apps.APPS, {
				{ id = "app-cloner", name = "App Cloner", script = app_script("cloner"),
					description_key = "menu.apps.clone_desc" },
				{ id = "encryptor", name = "Encryptor", script = app_script("encryptor"),
					description_key = "menu.apps.encrypt_desc", desktop_entry = "ergopti-encryptor" },
			})
		end)
	end)

	helpers.it("exports the module paths, then each non-empty runtime variable in order", function()
		launcher(function(Apps)
			local values = { ERGOPTI_RUNTIME_PREFIX = "p", ERGOPTI_LITERAL_DRIVER_ROOT = "d",
				ERGOPTI_LITERAL_SHARED_ROOT = "s", ERGOPTI_LITERAL_DIRECT = "1", ERGOPTI_LITERAL_NATIVE_MODULES = "n",
				OTHER = "o" }
			helpers.assert_eq(Apps.app_environment({ getenv = function(name) return values[name] end }),
				paths_environment({ { "ERGOPTI_RUNTIME_PREFIX", "p" }, { "ERGOPTI_LITERAL_DRIVER_ROOT", "d" },
					{ "ERGOPTI_LITERAL_SHARED_ROOT", "s" }, { "ERGOPTI_LITERAL_DIRECT", "1" },
					{ "ERGOPTI_LITERAL_NATIVE_MODULES", "n" } }))
			helpers.assert_eq(Apps.app_environment({ getenv = function() return "" end }), paths_environment())
		end)
	end)

	helpers.it("writes the launcher whole", function()
		launcher(function(Apps)
			local deps = fake_deps({ getenv = function(name)
				if name == "ERGOPTI_RUNTIME_PREFIX" then return "/r t" end
			end })
			helpers.assert_eq(Apps.launcher_text("/i's", { "a b", "c" }, deps), table.concat({
				"#!/bin/sh",
				"# Ergopti bundled app launcher, rewritten each time the tray opens the app.",
				"export LUA_PATH=" .. quote(package.path),
				"export LUA_CPATH=" .. quote(package.cpath),
				"export ERGOPTI_RUNTIME_PREFIX='/r t'",
				"exec '/i'\\''s' 'a b' 'c' -- \"$@\"",
			}, "\n") .. "\n")
		end)
	end)

	helpers.it("declares the encrypted type on its extension", function()
		launcher(function(Apps)
			helpers.assert_eq(Apps.mime_package({ mime_type = "application/x-t", encrypted_extension = ".t" }),
				table.concat({ '<?xml version="1.0" encoding="UTF-8"?>',
					'<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">',
					'\t<mime-type type="application/x-t">',
					"\t\t<comment>Ergopti Encryptor file</comment>",
					'\t\t<glob pattern="*.t"/>',
					"\t</mime-type>",
					"</mime-info>" }, "\n") .. "\n")
		end)
	end)

	helpers.it("labels each row with its app and launches that app", function()
		launcher(function(Apps)
			local deps, state = fake_deps()
			local rows = Apps.rows(deps)
			helpers.assert_eq(#rows, 2)
			helpers.assert_eq({ rows[1].label, rows[1].image },
				{ "App Cloner — [menu.apps.clone_desc]", "/icons/app-cloner" })
			helpers.assert_eq(rows[1].action(), true)
			helpers.assert_eq(state.spawned[1][2][1], "/drv/" .. app_script("cloner"))
		end)
	end)
end)





-- =========================
-- =========================
-- ======= 2/ Launch =======
-- =========================
-- =========================

local ROOT = "/d/" .. APP_FOLDER .. "/apps/ergopti-encryptor.sh"

local function entry(mime_type, hidden)
	return table.concat({ "[Desktop Entry]", "Type=Application", "Name=Encryptor",
		"Comment=[menu.apps.encrypt_desc]", 'Exec="/bin/sh" "' .. ROOT .. '" %F', "Icon=dialog-password",
		"MimeType=" .. mime_type .. ";", "Terminal=false", "X-Ergopti-Bundled-App=true" }, "\n")
		.. (hidden and "\nNoDisplay=true" or "") .. "\n"
end

local function register_spawn_cases()
	helpers.it("spawns the interpreter with the app's words and logs the pair", function()
		launcher(function(Apps, logs)
			local deps, state = fake_deps()
			helpers.assert_eq(Apps.launch(Apps.APPS[1], deps), true)
			local call = state.spawned[1]
			helpers.assert_eq(call[1], "/i")
			helpers.assert_eq(call[2], { "/drv/" .. app_script("cloner"), "--locales-dir", "/loc", "--locale", "fr" })
			helpers.assert_eq(call[3], paths_environment())
			helpers.assert_eq(logs, { "start apps.ui.bundled_apps Opening bundled app 'App Cloner'…",
				"success apps.ui.bundled_apps Bundled app 'App Cloner' opened." })
			call[4](0)
			helpers.assert_eq(#logs, 2)
			call[4](2)
			helpers.assert_eq(logs[3], "error apps.ui.bundled_apps Bundled app 'App Cloner' exited 2.")
		end)
	end)

	helpers.it("passes no locale option when no locale is active", function()
		for _, locale in ipairs({ false, "", 3 }) do
			launcher(function(Apps)
				local deps, state = fake_deps({ locale = function() return locale or nil end })
				Apps.launch(Apps.APPS[1], deps)
				helpers.assert_eq(state.spawned[1][2], { "/drv/" .. app_script("cloner"), "--locales-dir", "/loc" })
			end)
		end
	end)

	helpers.it("refuses to start without an absolute interpreter and both folders", function()
		for _, overrides in ipairs({
			{ exepath = function() return nil end }, { exepath = function() return "luajit" end },
			{ exepath = function() return 4 end },
			{ driver_root = function() return nil end }, { locales_dir = function() return nil end },
		}) do
			launcher(function(Apps, logs)
				local deps, state = fake_deps(overrides)
				helpers.assert_eq(Apps.launch(Apps.APPS[2], deps), false)
				helpers.assert_eq(state.spawned, {})
				helpers.assert_eq(state.writes, {})
				helpers.assert_eq(logs,
					{ "error apps.ui.bundled_apps Cannot locate the interpreter or the app 'Encryptor'." })
			end)
		end
	end)

	helpers.it("reports an app that could not start", function()
		launcher(function(Apps, logs)
			local deps = fake_deps({ spawn = function() return false end })
			helpers.assert_eq(Apps.launch(Apps.APPS[1], deps), false)
			helpers.assert_eq(logs[2], "error apps.ui.bundled_apps Bundled app 'App Cloner' could not start.")
		end)
	end)
end

local function register_drop_target_cases()
	helpers.it("writes the launcher, both entries and the type before registering it", function()
		launcher(function(Apps, logs)
			local deps, state = fake_deps()
			helpers.assert_eq(helpers.with_available_programs(tools(true, true),
				function() return Apps.launch(Apps.APPS[2], deps) end), true)
			local format = require("apps.encryptor_core").load_format()
			helpers.assert_eq(state.writes, {
				{ ROOT, Apps.launcher_text("/i",
					{ "/drv/" .. app_script("encryptor"), "--locales-dir", "/loc", "--locale", "fr" }, deps) },
				{ "/d/applications/ergopti-encryptor.desktop", entry("application/x-ergopti-encrypted") },
				{ "/d/applications/ergopti-encryptor-any.desktop", entry("application/octet-stream", true) },
				{ "/d/mime/packages/ergopti-encryptor.xml", Apps.mime_package(format) },
			})
			local commands = require("core.process.engine.system_commands")
			local register = state.spawned[1]
			helpers.assert_eq({ register[1], register[2], register[3] }, { "/bin/sh", { "-c",
				commands.path("update-mime-database") .. " '/d/mime'; " .. commands.path("xdg-mime")
					.. " default 'ergopti-encryptor.desktop' 'application/x-ergopti-encrypted'" }, {} })
			local before = #logs
			register[4](0)
			helpers.assert_eq(#logs, before)
			register[4](3)
			helpers.assert_eq(logs[#logs],
				"warn apps.ui.bundled_apps The Encryptor file type was registered with status 3.")
		end)
	end)

	helpers.it("registers only with the tools that are installed", function()
		local commands = require("core.process.engine.system_commands")
		for _, case in ipairs({
			{ true, false, commands.path("update-mime-database") .. " '/d/mime'" },
			{ false, true, commands.path("xdg-mime")
				.. " default 'ergopti-encryptor.desktop' 'application/x-ergopti-encrypted'" },
			{ false, false },
		}) do
			launcher(function(Apps, logs)
				local deps, state = fake_deps()
				helpers.with_available_programs(tools(case[1], case[2]),
					function() return Apps.launch(Apps.APPS[2], deps) end)
				helpers.assert_eq(#state.spawned, case[3] and 2 or 1)
				if case[3] then helpers.assert_eq(state.spawned[1][2], { "-c", case[3] }) end
				helpers.assert_eq(#logs, 2, "no warning")
			end)
		end
	end)

	helpers.it("still opens the app, with a warning, when the drop target cannot be installed", function()
		local warning = "warn apps.ui.bundled_apps The desktop entry of 'Encryptor' could not be written."
		for failing = 1, 4 do
			launcher(function(Apps, logs)
				local writes = 0
				local deps, state = fake_deps({ write_file = function()
					writes = writes + 1
					return writes ~= failing
				end })
				helpers.assert_eq(helpers.with_available_programs(tools(true, true),
					function() return Apps.launch(Apps.APPS[2], deps) end), true)
				helpers.assert_eq(writes, failing, "a failed write ends the installation")
				helpers.assert_eq(#state.spawned, 1)
				helpers.assert_eq(state.spawned[1][1], "/i")
				helpers.assert_eq(logs[1], warning)
			end)
		end
		launcher(function(Apps, logs)
			local deps = fake_deps({ spawn = function(executable) return executable ~= "/bin/sh" end })
			helpers.assert_eq(helpers.with_available_programs(tools(true, false),
				function() return Apps.launch(Apps.APPS[2], deps) end), true)
			helpers.assert_eq(logs[1], warning)
		end)
	end)
end

helpers.describe("Bundled apps launcher: launch", function()
	register_spawn_cases()
	register_drop_target_cases()
end)





-- ================================
-- ================================
-- ======= 3/ Default ports =======
-- ================================
-- ================================

--- A luv double mirroring spawn, handle and environment calls.
local function fake_luv(options)
	local state = { spawned = {}, unrefs = {}, closes = 0 }
	local uv = {
		exepath = function() return "/the/luajit" end,
		os_environ = function() return { KEPT = "k=v", LUA_PATH = "daemon" } end,
		spawn = function(executable, settings, on_exit)
			if options.refuse then return nil end
			local handle = { closing = options.closing }
			function handle:is_closing() return self.closing == true end
			function handle:close() state.closes = state.closes + 1 end
			state.spawned[#state.spawned + 1] = { executable, settings, on_exit, handle }
			return handle
		end,
		unref = function(handle) state.unrefs[#state.unrefs + 1] = handle end,
	}
	return uv, state
end

--- The daemon modules the default ports read.
local function native_modules(uv, data_home)
	local real = require("core.fs.engine.paths")
	return {
		luv = uv,
		["core.fs.engine.paths"] = {
			driver_root = function() return "/the/driver" end,
			-- The Encryptor format is read for real; only the locales folder is doubled.
			shared = function(path)
				if path:match("^apps/") then return real.shared(path) end
				return "/the/shared/" .. path
			end,
		},
		["core.i18n.engine.i18n"] = { get_locale = function() return "de" end,
			get = function(key) return "<" .. key .. ">" end },
		["menu.engine.row_icons"] = { app = function(id) return "icon:" .. id end },
		["settings.engine.paths"] = { data_home = function() return data_home end },
	}
end

local function sorted(list)
	local copy = {}
	for index, value in ipairs(list) do copy[index] = value end
	table.sort(copy)
	return copy
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

local function work_dir()
	local pipe = assert(io.popen(helpers.program("mktemp") .. " -d"))
	local dir = pipe:read("*l")
	pipe:close()
	return dir
end

helpers.describe("Bundled apps launcher: default native ports", function()
	helpers.it("spawns detached with the daemon's variables overridden, then retires the handle", function()
		for _, closing in ipairs({ false, true }) do
			local uv, state = fake_luv({ closing = closing })
			launcher(function(Apps, logs)
				local rows = Apps.rows()
				helpers.assert_eq({ rows[1].label, rows[1].image },
					{ "App Cloner — <menu.apps.clone_desc>", "icon:app-cloner" })
				helpers.assert_eq(rows[1].action(), true)
				local executable, settings, on_exit, handle = unpack(state.spawned[1])
				helpers.assert_eq(executable, "/the/luajit")
				helpers.assert_eq(settings.args, { "/the/driver/" .. app_script("cloner"), "--locales-dir",
					"/the/shared/core/i18n/data/locales", "--locale", "de" })
				helpers.assert_eq(settings.detached, true)
				helpers.assert_eq(settings.stdio, {})
				local expected = { "KEPT=k=v", "LUA_CPATH=" .. package.cpath, "LUA_PATH=" .. package.path }
				for _, pair in ipairs(Apps.app_environment({ getenv = os.getenv })) do
					if pair[1]:sub(1, 8) == "ERGOPTI_" then expected[#expected + 1] = pair[1] .. "=" .. pair[2] end
				end
				helpers.assert_eq(sorted(settings.env), sorted(expected))
				helpers.assert_eq(state.unrefs, { handle })
				helpers.assert_eq(Apps._children[handle], true)
				on_exit(5)
				helpers.assert_nil(Apps._children[handle])
				helpers.assert_eq(state.closes, closing and 0 or 1)
				helpers.assert_eq(logs[#logs], "error apps.ui.bundled_apps Bundled app 'App Cloner' exited 5.")
			end, native_modules(uv, "/unused"))
		end
	end)

	helpers.it("reports a spawn libuv refuses", function()
		local uv, state = fake_luv({ refuse = true })
		launcher(function(Apps)
			helpers.assert_eq(Apps.launch(Apps.APPS[1]), false)
			helpers.assert_eq(state.unrefs, {})
			helpers.assert_nil(next(Apps._children))
		end, native_modules(uv, "/unused"))
	end)

	helpers.it("writes the drop target into the data folder, creating its folders", function()
		local dir = work_dir()
		local uv, state = fake_luv({})
		local ok, err = pcall(function()
			launcher(function(Apps)
				helpers.assert_eq(helpers.with_available_programs(tools(false, false),
					function() return Apps.launch(Apps.APPS[2]) end), true)
				helpers.assert_eq(#state.spawned, 1)
				local script = read(dir .. "/" .. APP_FOLDER .. "/apps/ergopti-encryptor.sh")
				helpers.assert_contains(script, "exec '/the/luajit' '/the/driver/" .. app_script("encryptor") .. "'")
				helpers.assert_contains(read(dir .. "/applications/ergopti-encryptor.desktop"),
					"Comment=<menu.apps.encrypt_desc>\n")
				helpers.assert_contains(read(dir .. "/mime/packages/ergopti-encryptor.xml"), "</mime-info>\n")
			end, native_modules(uv, dir))
		end)
		os.execute("rm -rf " .. quote(dir))
		if not ok then error(err, 0) end
	end)

	helpers.it("reports a drop target that cannot be written, by folder or by file", function()
		local dir = work_dir()
		local ok, err = pcall(function()
			local warning = "warn apps.ui.bundled_apps The desktop entry of 'Encryptor' could not be written."
			local blocked = assert(io.open(dir .. "/file", "wb"))
			blocked:close()
			local target = dir .. "/data/" .. APP_FOLDER .. "/apps/ergopti-encryptor.sh"
			assert(os.execute("mkdir -p " .. quote(target)))
			for _, data_home in ipairs({ dir .. "/file", dir .. "/data" }) do
				local uv = fake_luv({})
				launcher(function(Apps, logs)
					helpers.assert_eq(Apps.launch(Apps.APPS[2]), true)
					helpers.assert_eq(logs[1], warning, data_home)
				end, native_modules(uv, data_home))
			end
		end)
		os.execute("rm -rf " .. quote(dir))
		if not ok then error(err, 0) end
	end)
end)
