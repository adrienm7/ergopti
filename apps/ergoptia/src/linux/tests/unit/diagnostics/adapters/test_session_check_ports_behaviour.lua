--- tests/unit/diagnostics/adapters/test_session_check_ports_behaviour.lua

--- ==============================================================================
--- MODULE: Session Health Check Ports Behaviour (Linux)
--- DESCRIPTION:
--- Every in-process reading of the « session » check over doubles of the
--- modules that own each fact, the files it parses, and the command runner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local GROUP_FILE = "root:x:0:\nwheel:x:10:ada\ninput:x:104:ada\nuinput:x:999:\nada:x:1000:\n"
local STATUS = "Name:\tdaemon\nUid:\t1000\t1000\nGid:\t1000\t1000\nGroups:\t10 104 \n"

local RULE = "/etc/udev/rules.d/"

local function new_world()
	return {
		files = { ["/etc/group"] = GROUP_FILE, ["/proc/self/status"] = STATUS,
			["/sys/class/input/event7/device/name"] = "Virtual Keyboard\n",
			["/sys/class/input/event9/device/name"] = "Virtual Pointer\n",
			["/sys/class/input/event3/device/name"] = "Real Keyboard\n" },
		entries = { "event7", "mouse0", "event9", "event3", "eventX" },
		stats = {}, desktops = {}, wayland = true, status = "ready", script = "loaded",
		extension = nil, searched = {}, present = true,
	}
end

local function doubles(world)
	local uv = {
		fs_stat = function(path) return world.stats[path] end,
		fs_scandir = function(dir)
			world.scanned = dir
			return world.entries and { index = 0 } or nil
		end,
		fs_scandir_next = function(handle)
			handle.index = handle.index + 1
			return world.entries[handle.index]
		end,
	}
	local shell = {
		has_command = function(name, trusted)
			world.asked = world.asked or {}
			world.asked[#world.asked + 1] = { name, trusted }
			return world.present
		end,
		run_async = function(program, argv, opts, done)
			world.program, world.argv, world.opts, world.done = program, argv, opts, done
			return "handle"
		end,
	}
	return {
		luv = uv,
		["core.process.adapters.shell_runner"] = shell,
		["core.fs.engine.regular_file_reader"] = { read_source = function(path) return world.files[path] end,
			open_source = require("core.fs.engine.regular_file_reader").open_source },
		["platform.input.device_names"] = { VIRTUAL_KEYBOARD = "Virtual Keyboard", VIRTUAL_POINTER = "Virtual Pointer" },
		["core.ui.engine.display_server"] = {
			is_wayland = function() return world.wayland end,
			desktop_is = function(name) return world.desktops[name] == true end,
		},
		["platform.focus.window_info"] = {
			compositor_focus_status = function() return world.status end,
			compositor_script_state = function() return world.script end,
			compositor_extension_problem = function() return world.extension end,
		},
		["updater.engine.installer"] = { resolve = function(path)
			world.resolved = path
			return { kind = "appimage", launcher = world.launcher }
		end },
		["platform.focus.text_automation_status"] = {
			mode = function() return "window", "no_field" end,
			accessibility = function() return "enabled" end,
		},
		["layouts.adapters.keyboard_layout"] = { layout_name = function() return "French" end },
		["core.logger.engine.perf_counters"] = { snapshot = function()
			return { spans = world.spans or {} }
		end },
		["layouts.engine.kde_layout_watch"] = { status = function() return "watching" end },
		["platform.input.hook_supervisor"] = { lifetime = function() return { outages = 2 } end },
		["platform.input.keyboard_hook"] = { last_stop = function() return { reason = "r" } end },
		["clipboard.adapters.clipboard"] = { restore_failures = function() return 4 end },
		["platform.input.evdev_reader"] = { grabbed_paths = function() return { "/dev/input/event3" } end },
		["diagnostics.adapters.bus_query"] = { MAX_OUTPUT_BYTES = 123, new = function(ms)
			world.bus_ms = ms
			return "bus-port"
		end },
		["diagnostics.adapters.setup_check_ports"] = { step_deadline_ms = function(check)
			world.deadline_of = check
			return 16000
		end },
	}
end

local function with_ports(world, body)
	Doubles.with(doubles(world), { "diagnostics.adapters.session_check_ports" }, function()
		local Ports = require("diagnostics.adapters.session_check_ports")
		body(Ports, Ports.new("session"))
	end)
end

local function facts(world)
	local result
	with_ports(world, function(_, ports) result = ports.facts() end)
	return result
end

helpers.describe("session check ports behaviour", function()
	helpers.it("names its fixed paths and command share", function()
		with_ports(new_world(), function(Ports)
			local rule = require("core.text._generated.identifiers").linux_desktop.uinput_udev_rule_file
			helpers.assert_eq(Ports.UINPUT_RULE, RULE .. rule)
			helpers.assert_eq(Ports.UINPUT_PATH, "/dev/uinput")
			helpers.assert_eq(Ports.INPUT_CLASS_DIR, "/sys/class/input")
			helpers.assert_eq(Ports.COMMAND_SHARE, 8)
		end)
	end)

	helpers.it("bounds the bus and every command by a share of the step's deadline", function()
		local world = new_world()
		with_ports(world, function(_, ports)
			helpers.assert_eq(world.deadline_of, "session")
			helpers.assert_eq(world.bus_ms, 2000)
			helpers.assert_eq(ports.bus, "bus-port")
			local got
			helpers.assert_eq(ports.run({ "libinput", "list-devices" }, function(...) got = { select("#", ...), ... } end), "handle")
			helpers.assert_eq(world.program, "libinput")
			helpers.assert_eq(world.argv, { "list-devices" })
			helpers.assert_eq(world.opts, { timeout_ms = 2000, max_output_bytes = 123 })
			world.done({ code = 2, stdout = "out" })
			helpers.assert_eq(got, { 2, 2, "out" })
			world.done({ code = 0, stdout = "x", timed_out = true })
			helpers.assert_eq(got, { 3, nil, nil, "timeout" })
			world.done({ stdout = "x" })
			helpers.assert_eq(got, { 3, nil, nil, "error" })
			world.present = false
			local handle, why = ports.run({ "udevadm" }, function() error("never") end)
			helpers.assert_nil(handle)
			helpers.assert_eq(why, "not_found")
		end)
	end)

	helpers.it("gathers each fact from its owner", function()
		local world = new_world()
		world.launcher = "/usr/bin/x"
		world.desktops = { kde = true }
		world.spans = { ["input.dispatch"] = { n = 3, sum_ms = 9, max_ms = 5, slow = 1 } }
		local got = facts(world)
		helpers.assert_eq(got.install, { kind = "appimage", launcher = true })
		helpers.assert_true(world.resolved:match("/updater/engine/[%w_]+%.lua$") ~= nil, world.resolved)
		helpers.assert_eq(got.text_automation, { state = "window", reason = "no_field", accessibility = "enabled" })
		helpers.assert_eq(got.layout, { name = "French", kde_wayland = true, watch = "watching" })
		helpers.assert_eq(got.hook_lifetime, { outages = 2 })
		helpers.assert_eq(got.hook_stop, { reason = "r" })
		helpers.assert_eq(got.clipboard_restore_failures, 4)
		helpers.assert_eq(got.dispatch, { n = 3, sum_ms = 9, max_ms = 5, slow = 1 })
		helpers.assert_eq(got.grabbed, { "/dev/input/event3" })
		helpers.assert_eq(got.notify_send, true)
		helpers.assert_eq(world.asked[#world.asked], { "notify-send", true })
	end)

	helpers.it("reports no launcher, no dispatch span and no notify-send", function()
		local world = new_world()
		world.present = false
		local got = facts(world)
		helpers.assert_eq(got.install.launcher, false)
		helpers.assert_eq(got.dispatch, {})
		helpers.assert_eq(got.notify_send, false)
	end)

end)

helpers.describe("session check ports system readings behaviour", function()
	helpers.it("names the daemon's own groups: supplementary then primary", function()
		helpers.assert_eq(facts(new_world()).groups, { "wheel", "input", "ada" })
		local world = new_world()
		world.files["/proc/self/status"] = "Name:\td\nGid:\t999\t999\n"
		helpers.assert_eq(facts(world).groups, { "uinput" }, "no Groups line leaves the primary group")
		world.files["/proc/self/status"] = nil
		helpers.assert_eq(facts(world).groups, {})
		world = new_world()
		world.files["/etc/group"] = nil
		helpers.assert_eq(facts(world).groups, {})
	end)

	helpers.it("reads the udev rule and the group /dev/uinput carries", function()
		local rule = require("core.text._generated.identifiers").linux_desktop.uinput_udev_rule_file
		local world = new_world()
		world.stats = { [RULE .. rule] = {}, ["/dev/uinput"] = { gid = 999 } }
		helpers.assert_eq(facts(world).uinput_rule, { present = true, group = "uinput" })
		world.stats = { ["/dev/uinput"] = { gid = 4242 } }
		helpers.assert_eq(facts(world).uinput_rule, { present = false, group = "4242" })
		world.stats = {}
		helpers.assert_eq(facts(world).uinput_rule, { present = false, group = "absent" })
	end)

	helpers.it("finds the /dev/input node of each virtual device from sysfs", function()
		local world = new_world()
		helpers.assert_eq(facts(world).devices, { keyboard_name = "Virtual Keyboard", keyboard = "/dev/input/event7",
			pointer = "/dev/input/event9" })
		helpers.assert_eq(world.scanned, "/sys/class/input")
		world.entries = nil
		helpers.assert_eq(facts(world).devices, { keyboard_name = "Virtual Keyboard" })
		world.entries = { "xevent7", "event7x", "event9" }
		world.files["/sys/class/input/xevent7/device/name"] = "Virtual Keyboard"
		world.files["/sys/class/input/event7x/device/name"] = "Virtual Keyboard"
		helpers.assert_eq(facts(world).devices, { keyboard_name = "Virtual Keyboard", pointer = "/dev/input/event9" })
	end)

	helpers.it("names the focus desktop only on Wayland with a compositor source", function()
		local function focus(change)
			local world = new_world()
			for key, value in pairs(change) do world[key] = value end
			return facts(world).focus
		end
		helpers.assert_eq(focus({ desktops = { kde = true } }), { desktop = "kde", script_state = "loaded" })
		helpers.assert_eq(focus({ desktops = { gnome = true }, extension = "old" }),
			{ desktop = "gnome", script_state = "loaded", extension_problem = "old" })
		helpers.assert_eq(focus({ desktops = {} }).desktop, nil)
		helpers.assert_eq(focus({ desktops = { kde = true }, wayland = false }).desktop, nil)
		local world = new_world()
		world.desktops = { kde = true }
		world.status = nil
		helpers.assert_eq(facts(world).focus.desktop, nil)
		helpers.assert_eq(facts(world).layout.kde_wayland, true)
		world.wayland = false
		helpers.assert_eq(facts(world).layout.kde_wayland, false)
	end)

end)

helpers.describe("session check ports lgi behaviour", function()
	helpers.it("finds lgi when loaded, or when both its files are on the paths", function()
		local runtime = _VERSION:match("(%d+%.%d+)")
		local saved_search, saved_lgi = package.searchpath, package.loaded["lgi"]
		local found = {}
		package.searchpath = function(name, path)
			found[name] = path
			return found.answers[name]
		end
		local function lgi(answers, loaded)
			found = { answers = answers }
			package.loaded["lgi"] = loaded
			return facts(new_world()).lgi
		end
		local ok, err = pcall(function()
			helpers.assert_eq(lgi({}), { found = false, runtime = runtime })
			helpers.assert_eq(found["lgi.corelgi"], package.cpath)
			helpers.assert_eq(found["lgi"], package.path)
			helpers.assert_eq(lgi({ ["lgi.corelgi"] = "/usr/lib/lua/5.4/lgi/corelgi.so" }),
				{ found = false, target = "5.4", runtime = runtime })
			helpers.assert_eq(lgi({ lgi = "/usr/share/lua/5.1/lgi.lua" }), { found = false, runtime = runtime })
			helpers.assert_eq(lgi({ lgi = "a.lua", ["lgi.corelgi"] = "/opt/lib/corelgi.so" }), { found = true, runtime = runtime })
			helpers.assert_eq(lgi({}, {}), { found = true, runtime = runtime })
		end)
		package.searchpath, package.loaded["lgi"] = saved_search, saved_lgi
		if not ok then error(err, 0) end
	end)
end)
