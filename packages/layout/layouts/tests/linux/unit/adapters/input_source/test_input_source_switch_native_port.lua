--- tests/unit/layouts/adapters/input_source/test_input_source_switch_native_port.lua

--- ==============================================================================
--- MODULE: Input Source Switch — the port over the session
--- DESCRIPTION:
--- Which desktop is asked, how each child is owned and bounded, when the X11
--- group worker follows setxkbmap, and what a kxkbrc that cannot be read says.
--- ==============================================================================

local helpers = require("tests.helpers")
local Switch = require("layouts.adapters.input_source_switch")

local REPLACED = { "core.process.adapters.owned_process", "luv", "core.fs.engine.paths", "_generated.native_runtime" }

--- Runs body(port, started) over a process owner that records its children.
--- @param modules table Module name -> double, among REPLACED; false removes it.
--- @param body function
--- @param refuse_after integer|nil Children started before the owner refuses.
local function with_port(modules, body, refuse_after)
	local old, started = {}, {}
	for _, name in ipairs(REPLACED) do old[name] = package.loaded[name] end
	modules["core.process.adapters.owned_process"] = { start = function(program, args, options, on_done)
		started[#started + 1] = { program = program, args = args, options = options, done = on_done }
		if refuse_after and #started > refuse_after then return nil, "refused" end
		return { started = true }
	end }
	local ok, err = pcall(function()
		for name, double in pairs(modules) do package.loaded[name] = double end
		body(Switch.native_port(), started)
	end)
	for _, name in ipairs(REPLACED) do package.loaded[name] = old[name] end
	if not ok then error(err, 0) end
end

--- A luv double offering only the named functions.
local function luv(...)
	local double = {}
	for _, name in ipairs({ ... }) do
		double[name] = name == "os_getpid" and function() return 123 end or function() return "/runtime/luajit" end
	end
	return double
end

local function healthy_modules()
	return {
		luv = luv("os_getpid", "exepath"),
		["core.fs.engine.paths"] = { driver_root = function() return "/driver" end },
		["_generated.native_runtime"] = { x11 = "libX11.so.6" },
	}
end

local function desktops()
	helpers.it("asks GNOME and KDE before X11, and no other Wayland desktop", function()
		local Display = require("core.ui.engine.display_server")
		local ok, err = pcall(function()
			for _, case in ipairs({
				{ "wayland", "ubuntu:GNOME", "gnome" }, { "x11", "GNOME", "gnome" }, { "wayland", "KDE", "kde" },
				{ "x11", "KDE", "kde" }, { "x11", "XFCE", "x11" }, { "wayland", "sway", nil },
			}) do
				Display._set_for_test(case[1], case[2])
				with_port({}, function(port) helpers.assert_eq(port.backend(), case[3], case[1] .. " " .. case[2]) end)
			end
		end)
		Display._set_for_test(nil, nil)
		if not ok then error(err, 0) end
	end)
end

local function children()
	helpers.it("owns and bounds each child under its own name", function()
		with_port(healthy_modules(), function(port, started)
			port.run("setxkbmap", { "-query" }, function() end)
			port.run("setxkbmap", { "-layout", "fr" }, function() end)
			started[2].done({ ok = true })
			local bound = require("core.timing.engine.timings").ms("ui", "input_source_operation_timeout_ms")
			helpers.assert_eq(#started, 3)
			for index, owner in ipairs({ "input_source_switch:1", "input_source_switch:2", "input_source_switch:2:group" }) do
				helpers.assert_eq(started[index].options, { owner = owner, timeout_ms = bound })
			end
		end)
	end)

	helpers.it("follows only an acknowledged setxkbmap layout with the group worker", function()
		for _, case in ipairs({
			{ "other", { "-layout" }, { ok = true } }, { "setxkbmap", { "-layout", "fr" }, nil },
			{ "setxkbmap", { "-layout", "fr" }, { ok = "yes" } },
		}) do
			with_port(healthy_modules(), function(port, started)
				local received = {}
				port.run(case[1], case[2], function(result) received[#received + 1] = { result } end)
				started[1].done(case[3])
				helpers.assert_eq(received, { { case[3] } }, case[1])
				helpers.assert_eq(#started, 1, "no worker for " .. case[1])
			end)
		end
	end)

	helpers.it("refuses the switch when the group worker cannot run", function()
		local function switch(modules, refuse_after)
			local received = {}
			with_port(modules, function(port, started)
				port.run("setxkbmap", { "-layout", "fr" }, function(result) received[#received + 1] = result end)
				started[1].done({ ok = true })
			end, refuse_after)
			return received
		end
		for label, runtime in pairs({ ["no luv"] = false, ["no process id"] = luv("exepath"), ["no executable"] = luv("os_getpid") }) do
			local modules = healthy_modules()
			local old_preload = package.preload.luv
			if runtime == false then
				modules.luv = nil
				package.preload.luv = function() error("luv is not installed") end
			else
				modules.luv = runtime
			end
			local loaded = package.loaded.luv
			if runtime == false then package.loaded.luv = nil end
			local ok, received = pcall(switch, modules)
			package.preload.luv, package.loaded.luv = old_preload, loaded
			helpers.assert_true(ok, tostring(received))
			helpers.assert_eq(received, { { ok = false, error = "X11 group worker unavailable" } }, label)
		end
		helpers.assert_eq(switch(healthy_modules(), 1), { { ok = false, error = "X11 group worker could not start" } },
			"the owner refused the worker")
	end)
end

--- Runs body with config_home() at a scratch folder.
local function with_config_home(body)
	local uv, Paths = require("luv"), require("settings.engine.paths")
	local root, old = os.tmpname(), Paths.config_home
	os.remove(root)
	assert(uv.fs_mkdir(root, 448))
	Paths.config_home = function() return root end
	local ok, err = pcall(body, root, uv)
	Paths.config_home = old
	uv.fs_rmdir(root)
	if not ok then error(err, 0) end
end

local function configuration()
	helpers.it("tells a missing kxkbrc from one it cannot read", function()
		with_config_home(function(root, uv)
			with_port({}, function(port)
				helpers.assert_eq(port.kde_config(), nil, "KDE never wrote one")
				assert(uv.fs_mkdir(root .. "/kxkbrc", 448))
				local text = port.kde_config()
				uv.fs_rmdir(root .. "/kxkbrc")
				helpers.assert_eq(text, false, "present but unreadable")
			end)
		end)
	end)

	helpers.it("closes kxkbrc after reading it", function()
		local closed, old_open = 0, io.open
		local text
		with_port({}, function(port)
			io.open = function()
				return { read = function() return "[Layout]\n" end, close = function() closed = closed + 1 return true end }
			end
			local ok, result = pcall(port.kde_config)
			io.open = old_open
			helpers.assert_true(ok, tostring(result))
			text = result
		end)
		helpers.assert_eq(text, "[Layout]\n")
		helpers.assert_eq(closed, 1, "a daemon that lives for weeks cannot leak a descriptor per listing")
	end)
end

helpers.describe("input source switch: desktops", desktops)
helpers.describe("input source switch: children", children)
helpers.describe("input source switch: kxkbrc on disk", configuration)

return true
