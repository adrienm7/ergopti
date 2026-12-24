--- tests/unit/core/network/engine/test_vscode_bridge_extension_package.lua

--- ==============================================================================
--- MODULE: VS Code Extension Package And Setup
--- DESCRIPTION:
--- Pins what VS Code finds in its extensions folder (location, manifest, and a
--- script that speaks to the server the driver really opens), the reload notice
--- that follows an install, and the order in which setup() starts the feature.
---
--- WHY:
--- VS Code ignores a folder whose manifest disagrees with its name, and a script
--- that posts to another port or path fails silently by design. Neither end can
--- report the mismatch, so the installed package is checked against the live server.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"core.fs.adapters.json_codec",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"core.network.engine.vscode_bridge",
	"core.ui.engine.notifications",
}
local EXTENSION_FOLDER = "/.vscode/extensions/hs-caret-bridge-0.0.3"





-- ================================
-- ================================
-- ======= 1/ Package Rig =========
-- ================================
-- ================================

--- Points the process file functions at the rig's in-memory files.
--- @param rig table Rig that owns `files` and `events`.
--- @param execute_error string|nil Error raised by the mkdir command.
local function install_disk(rig, execute_error)
	io.open = function(path, mode)
		if mode == "rb" then
			local content = rig.files[path]
			if content == nil then return nil, path .. ": No such file or directory", 2 end
			return { read = function() return content end, close = function() return true end }
		end
		local handle = {}
		function handle:write(content) rig.files[path] = content; return self end
		function handle:flush() return true end
		function handle:close() return true end
		return handle
	end
	os.execute = function(command)
		rig.events[#rig.events + 1] = command
		if execute_error then error(execute_error, 0) end
		return true
	end
	os.rename = function(source, destination)
		rig.files[destination], rig.files[source] = rig.files[source], nil
		return true
	end
	os.remove = function(path)
		if rig.files[path] == nil then return nil, path .. ": No such file or directory", 2 end
		rig.files[path] = nil
		return true
	end
end

--- Loads the bridge over an empty in-memory disk and a server double.
--- @param options table|nil `home` (false: HOME unset), `notifications` (module
---   double), `execute_error` (raised by mkdir), `server` (false: construction refused).
--- @return table rig Bridge, files by absolute path, events, logs and request.
local function load_rig(options)
	options = options or {}
	local rig = { files = {}, events = {}, logs = {}, notices = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(_, format, ...)
			rig.logs[#rig.logs + 1] = level .. ": " .. string.format(format, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.ui.engine.notifications"] = options.notifications or {
		notify = function(...) rig.notices[#rig.notices + 1] = table.pack(...) end,
	}

	local server = { port = 0 }
	function server:setInterface() return self end
	function server:setPort(port) self.port = port; return self end
	function server:setCallback(callback) rig.request = callback; return self end
	function server:start() return self end
	function server:getPort() return self.port end
	function server:stop() self.port = 0; return self end
	rig.server = server

	local home = options.home
	if home == nil then home = "/Users/tester" end
	local real_getenv = os.getenv
	os.getenv = function(name)
		if name == "HOME" then return home or nil end
		return real_getenv(name)
	end
	local loaded, bridge = pcall(helpers.load_with_stubs, "core.network.engine.vscode_bridge", {
		httpserver = {
			new = function()
				rig.events[#rig.events + 1] = "server"
				if options.server == false then return nil end
				return server
			end,
		},
		timer = { secondsSinceEpoch = function() return 1000 end },
	})
	os.getenv = real_getenv
	if not loaded then error(bridge, 0) end
	rig.bridge = bridge
	package.loaded["core.i18n.engine.i18n"].get = function(key) return "translated " .. key end

	--- Calls one bridge entry point over the in-memory disk.
	--- @param name string Public function name.
	--- @return boolean returned Whether the call returned instead of raising.
	--- @return any result Result or raised error.
	function rig.call(name)
		local saved = { io.open, os.execute, os.rename, os.remove }
		install_disk(rig, options.execute_error)
		local returned, result = pcall(rig.bridge[name])
		io.open, os.execute, os.rename, os.remove = table.unpack(saved)
		return returned, result
	end
	return rig
end

--- Lists the paths present on the in-memory disk.
--- @param files table Content by path.
--- @return table paths Sorted paths.
local function paths_of(files)
	local paths = {}
	for path in pairs(files) do paths[#paths + 1] = path end
	table.sort(paths)
	return paths
end

--- Declares one case whose modules and globals are restored on every outcome.
--- @param name string Case name.
--- @param body function Case body.
local function case(name, body)
	helpers.it(name, function() helpers.with_stub_scope(OWNED_MODULES, body) end)
end





-- =====================================
-- =====================================
-- ======= 2/ Installed Package ========
-- =====================================
-- =====================================

helpers.describe("vscode_bridge installed package", function()
	case("the package lands in the extensions folder of the user's home", function()
		for _, sample in ipairs({
			{ home = "/Users/tester", quoted = "'/Users/tester" .. EXTENSION_FOLDER .. "'" },
			{ home = "/Volumes/Data disk/O'Neil",
				quoted = "'/Volumes/Data disk/O'\\''Neil" .. EXTENSION_FOLDER .. "'" },
			-- Without HOME the module must still load: only this feature may fail
			{ home = false, quoted = "'" .. EXTENSION_FOLDER .. "'" },
		}) do
			local rig = load_rig({ home = sample.home })
			local returned, result = rig.call("install_extension")
			local folder = (sample.home or "") .. EXTENSION_FOLDER
			helpers.assert_eq(returned, true, tostring(result))
			helpers.assert_eq(result, true)
			helpers.assert_eq(rig.events, { "/bin/mkdir -p " .. sample.quoted })
			helpers.assert_eq(paths_of(rig.files), { folder .. "/extension.js", folder .. "/package.json" })
		end
	end)

	case("the manifest declares the extension VS Code expects in that folder", function()
		local rig = load_rig()
		rig.call("install_extension")
		local folder = "/Users/tester" .. EXTENSION_FOLDER
		local manifest = hs.json.decode(rig.files[folder .. "/package.json"])
		helpers.assert_eq(manifest, {
			name = "hs-caret-bridge",
			displayName = "Hammerspoon Caret Bridge",
			description = "Sends caret pixel-position data to Hammerspoon",
			version = "0.0.3",
			publisher = "local",
			engines = { vscode = "^1.60.0" },
			activationEvents = { "onStartupFinished" },
			main = "./extension.js",
			contributes = {},
		})
		helpers.assert_not_nil(rig.files[folder .. "/" .. manifest.main:gsub("^%./", "")],
			"the manifest must point at the installed script")
	end)

	case("the installed script posts where the running server listens", function()
		local rig = load_rig()
		rig.call("install_extension")
		helpers.assert_eq(rig.bridge.start_server(), true)
		local script = rig.files["/Users/tester" .. EXTENSION_FOLDER .. "/extension.js"]
		helpers.assert_eq(script:match("hostname:%s*'([^']+)'"), "127.0.0.1",
			"the server only listens on the loopback interface")
		helpers.assert_eq(tonumber(script:match("port:%s*(%d+)")), rig.server.port)

		-- Send the script's own request, built from the fields it declares
		local method, path = script:match("method:%s*'([^']+)'"), script:match("path:%s*'([^']+)'")
		local fields = {}
		for name in script:match("post%(({%s*active:%s*true.-})%);"):gmatch("([%a]+):%s") do
			fields[#fields + 1] = string.format('"%s":%s', name, name == "active" and "true" or "3")
		end
		rig.request(method, path, {}, "{" .. table.concat(fields, ",") .. "}")
		helpers.assert_eq(rig.bridge.get_caret(5), {
			active = true, line = 3, character = 3, visibleStartLine = 3, visibleEndLine = 3,
			lineCount = 3, tabSize = 3, _ts = 1000,
		})
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Notice And Setup =======
-- ===================================
-- ===================================

helpers.describe("vscode_bridge reload notice", function()
	case("an install asks once, in the user's language, to reload VS Code", function()
		local rig = load_rig()
		rig.call("install_extension")
		helpers.assert_eq(rig.notices, { { n = 3, "translated vscode.reload_required", nil, "info" } })
		rig.call("install_extension")
		helpers.assert_eq(#rig.notices, 1, "an extension already up to date needs no reload")
		helpers.assert_eq(rig.logs, {})
	end)

	case("a notice that cannot be shown does not undo the install", function()
		for _, sample in ipairs({
			{ label = "raising", notifications = { notify = function() error("no banner", 0) end }, logs = 1 },
			{ label = "without notify", notifications = {}, logs = 0 },
		}) do
			local rig = load_rig({ notifications = sample.notifications })
			local returned, result = rig.call("install_extension")
			helpers.assert_eq(returned, true, sample.label .. ": " .. tostring(result))
			helpers.assert_eq(result, true, sample.label)
			helpers.assert_eq(#rig.logs, sample.logs, sample.label)
			if sample.logs == 1 then
				helpers.assert_contains(rig.logs[1], "warn: ")
				helpers.assert_contains(rig.logs[1], "no banner")
			end
		end
	end)

	case("a notification module that fails to load does not undo the install", function()
		local rig = load_rig()
		local name = "core.ui.engine.notifications"
		local saved_preload = package.preload[name]
		package.loaded[name] = nil
		package.preload[name] = function() error("broken module", 0) end
		local returned, result = rig.call("install_extension")
		package.preload[name] = saved_preload
		helpers.assert_eq(returned, true, tostring(result))
		helpers.assert_eq(result, true)
		helpers.assert_eq(rig.notices, {})
	end)
end)

helpers.describe("vscode_bridge setup", function()
	case("the server is up before the extension is installed", function()
		local rig = load_rig()
		local returned, result = rig.call("setup")
		helpers.assert_eq(returned, true, tostring(result))
		helpers.assert_eq(result, true)
		helpers.assert_eq(rig.events,
			{ "server", "/bin/mkdir -p '/Users/tester" .. EXTENSION_FOLDER .. "'" })
		helpers.assert_eq(#paths_of(rig.files), 2)
		helpers.assert_eq(rig.logs, {})
	end)

	case("without a server the extension is not installed", function()
		local rig = load_rig({ server = false })
		local returned, result = rig.call("setup")
		helpers.assert_eq(returned, true, tostring(result))
		helpers.assert_eq(result, false)
		helpers.assert_eq(rig.events, { "server" })
		helpers.assert_eq(rig.files, {})
	end)

	case("an install that raises is reported and leaves the server running", function()
		local rig = load_rig({ execute_error = "no shell" })
		local returned, result = rig.call("setup")
		helpers.assert_eq(returned, true, tostring(result))
		helpers.assert_eq(result, true)
		helpers.assert_eq(rig.server.port, 7878)
		helpers.assert_eq(#rig.logs, 1)
		helpers.assert_contains(rig.logs[1], "error: ")
		helpers.assert_contains(rig.logs[1], "no shell")
	end)
end)

return true
