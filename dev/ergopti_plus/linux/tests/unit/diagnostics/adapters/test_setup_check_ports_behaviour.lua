--- tests/unit/diagnostics/adapters/test_setup_check_ports_behaviour.lua

--- ==============================================================================
--- MODULE: Session Setup Check Ports Behaviour (Linux)
--- DESCRIPTION:
--- The native side of the « setup » check over doubles of libuv and of the
--- asynchronous runner: deadlines, argv split, and every answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local function with_ports(world, body)
	local uv = {
		fs_access = function(path, mode)
			world.accessed = { path, mode }
			if world.denied then return nil, "denied message", world.denied end
			return world.access_value
		end,
		fs_scandir = function(dir)
			world.scanned = dir
			if not world.entries then return nil end
			return { index = 0 }
		end,
		fs_scandir_next = function(handle)
			handle.index = handle.index + 1
			return world.entries[handle.index]
		end,
	}
	local shell = {
		has_command = function(name, trusted) world.asked = { name, trusted }; return world.present ~= false end,
		run_async = function(program, argv, opts, done)
			world.program, world.argv, world.opts, world.done = program, argv, opts, done
			return "handle"
		end,
	}
	local window_info = { compositor_focus_status = function()
		local status = world.focus
		return status
	end }
	Doubles.with({ luv = uv, ["core.process.adapters.shell_runner"] = shell, ["platform.focus.window_info"] = window_info },
		{ "diagnostics.adapters.setup_check_ports" }, function()
			body(require("diagnostics.adapters.setup_check_ports"))
		end)
end

helpers.describe("setup check ports behaviour", function()
	helpers.it("reads each declared step's deadline in milliseconds", function()
		with_ports({}, function(Ports)
			helpers.assert_eq(Ports.step_deadline_ms("setup"), 30000)
			helpers.assert_eq(Ports.step_deadline_ms("tray"), 90000)
			helpers.assert_eq(Ports.step_deadline_ms("session"), 60000)
			helpers.assert_eq(Ports.step_deadline_ms("composer"), 120000)
			local ok, err = pcall(Ports.step_deadline_ms, "absent")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "no field run step runs the absent check")
		end)
	end)

	helpers.it("answers access as a boolean with the native error name", function()
		local world = { access_value = true }
		with_ports(world, function(Ports)
			local ports = Ports.new("setup")
			helpers.assert_eq({ ports.access("/dev/uinput", "W") }, { true })
			helpers.assert_eq(world.accessed, { "/dev/uinput", "W" })
			world.access_value = false
			helpers.assert_eq(ports.access("/x", "R"), false)
			world.denied = "EACCES"
			helpers.assert_eq({ ports.access("/x", "R") }, { false, "EACCES" })
		end)
	end)

	helpers.it("lists a folder, and answers nil for one it cannot scan", function()
		local world = { entries = { "a", "b" } }
		with_ports(world, function(Ports)
			local ports = Ports.new("setup")
			helpers.assert_eq(ports.list_dir("/dev/input"), { "a", "b" })
			helpers.assert_eq(world.scanned, "/dev/input")
			world.entries = {}
			helpers.assert_eq(ports.list_dir("/empty"), {})
			world.entries = nil
			helpers.assert_nil(ports.list_dir("/absent"))
		end)
	end)

end)

helpers.describe("setup check ports commands behaviour", function()
	helpers.it("runs a command without its program name in the arguments, bounded by half the step", function()
		local world = {}
		with_ports(world, function(Ports)
			local handle = Ports.new("setup").run({ "pgrep", "-f", "polkit" }, function() end)
			helpers.assert_eq(handle, "handle")
		end)
		helpers.assert_eq(world.asked, { "pgrep", true })
		helpers.assert_eq(world.program, "pgrep")
		helpers.assert_eq(world.argv, { "-f", "polkit" })
		helpers.assert_eq(world.opts, { timeout_ms = 15000 })
	end)

	helpers.it("refuses an absent program without running it", function()
		local world = { present = false }
		with_ports(world, function(Ports)
			local handle, why = Ports.new("setup").run({ "systemctl" }, function() error("never") end)
			helpers.assert_nil(handle)
			helpers.assert_eq(why, "not_found")
		end)
		helpers.assert_nil(world.program)
	end)

	helpers.it("answers the exit code, a timeout, or an error", function()
		local world = {}
		with_ports(world, function(Ports)
			local got
			Ports.new("setup").run({ "x" }, function(...) got = { select("#", ...), ... } end)
			world.done({ code = 3 })
			helpers.assert_eq(got, { 1, 3 })
			world.done({ code = 0, timed_out = true })
			helpers.assert_eq(got, { 2, nil, "timeout" })
			world.done({})
			helpers.assert_eq(got, { 2, nil, "error" })
		end)
	end)

	helpers.it("asks the focus source for its own status", function()
		local world = { focus = "failed" }
		with_ports(world, function(Ports)
			helpers.assert_eq(Ports.new("setup").focus_status(), "failed")
			world.focus = nil
			helpers.assert_nil(Ports.new("setup").focus_status())
		end)
	end)
end)
