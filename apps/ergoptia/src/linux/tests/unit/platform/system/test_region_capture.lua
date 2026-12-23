--- tests/unit/platform/system/test_region_capture.lua

--- ==============================================================================
--- MODULE: Region Capture Cascade Tests (Linux)
--- DESCRIPTION:
--- The region cascade with scripted steps (order per session, Escape ends it,
--- an absent or failing tool passes to the next, no tool is a reason), then
--- for real under `sh` against stand-in programs: the desktop portal answered
--- through a stand-in `gdbus` and `gio` (the D-Bus side mocked), its Escape
--- never opening slurp, grim and slurp when no portal client is installed,
--- maim's cancel under X11 and a session with no tool at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Region = helpers.load_module("platform.system.region_capture")
local ProgramBox = require("tests.support.core.program_box")
local SystemCommands = require("core.process.engine.system_commands")

local uv = require("luv")

--- A scripted run port: each step answers with the given result, in order.
local function scripted(answers)
	local ran = {}
	local ports = {
		destination = "/tmp/ergopti-ocr.x/capture.png",
		run = function(script, _, callback)
			for _, step in ipairs(Region.STEPS) do
				if SystemCommands.fill(step.script) == script then ran[#ran + 1] = step.name end
			end
			callback(answers[ran[#ran]] or { ok = false, code = Region.EXIT_ABSENT })
		end,
		log = function() end,
	}
	return ports, ran
end

local function select(ports)
	local path, reason
	Region.select(ports, function(p, r) path, reason = p, r end)
	return path, reason
end

local function names(steps)
	local out = {}
	for index, step in ipairs(steps) do out[index] = step.name end
	return table.concat(out, ",")
end

--- Writes a file and marks it executable.
local function write_program(path, body)
	local handle = assert(io.open(path, "wb"))
	handle:write("#!/bin/sh\n", body, "\n")
	handle:close()
	assert(uv.fs_chmod(path, 493))
end

--- A sandbox whose PATH holds only the base utilities and the given stand-ins.
--- @param programs table name -> shell body
local function sandbox(programs)
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-region-XXXXXX"))
	local bin = root .. "/bin"
	assert(uv.fs_mkdir(bin, 448))
	for _, program in ipairs({ "mktemp", "grep", "sed", "sleep", "rm", "cp", "env", "sh", "kill", "printf" }) do
		for _, directory in ipairs({ "/usr/bin/", "/bin/" }) do
			if uv.fs_stat(directory .. program) then assert(uv.fs_symlink(directory .. program, bin .. "/" .. program)); break end
		end
	end
	for name, body in pairs(programs) do write_program(bin .. "/" .. name, (body:gsub("@ROOT@", root))) end
	return { root = root, bin = bin, out = root .. "/capture.png" }
end

--- Real-shell ports over a sandbox.
local function shell_ports(box, env, wayland)
	return {
		wayland = wayland, destination = box.out,
		run = function(script, file, callback)
			local command = "PATH='" .. box.bin .. "' " .. env .. " sh -c '" .. ProgramBox.move(script, box.bin, true):gsub("'", "'\\''")
				.. "' ergopti-region '" .. file .. "' >/dev/null 2>&1 </dev/null"
			local ok, kind, code = os.execute(command)
			if ok == true or ok == 0 then return callback({ ok = true, code = 0 }) end
			if type(ok) == "number" then code = ok / 256 elseif kind ~= "exit" then code = 255 end
			callback({ ok = false, code = code })
		end,
		log = function() end,
	}
end

local function exists(path) return uv.fs_stat(path) ~= nil end

-- The stand-in portal: the monitor prints the Response for the caller's token.
local function gdbus(code, uri)
	return table.concat({
		'case "$1" in',
		"monitor)",
		"	sleep 0.3",
		"	printf '%s\\n' \"/org/freedesktop/portal/desktop/request/1_9/ergopti_$PPID: org.freedesktop.portal.Request.Response (uint32 "
			.. code .. ", {'uri': <'" .. uri .. "'>})\"",
		"	sleep 30 ;;",
		"call) printf call >> @ROOT@/portal_called ;;",
		"esac",
	}, "\n")
end

local GIO = table.concat({
	'verb=$1; shift; [ "$1" = -- ] && shift',
	'case "$verb" in copy) cp "${1#file://}" "$2" ;; remove) rm -f "${1#file://}" ;; esac',
}, "\n")

helpers.describe("platform.system.region_capture: the region cascade", function()
	helpers.it("(region-capture-order) Wayland asks the portal first and never maim, X11 ends with maim", function()
		helpers.assert_eq(names(Region.steps(true)), "portal,grim_slurp,gnome_screenshot,spectacle")
		helpers.assert_eq(names(Region.steps(false)), "gnome_screenshot,spectacle,maim")
		helpers.assert_eq(Region.is_wayland(function(name) return name == "WAYLAND_DISPLAY" and "wayland-0" or nil end), true)
		helpers.assert_eq(Region.is_wayland(function(name) return name == "DISPLAY" and ":0" or nil end), false)
	end)

	helpers.it("(region-capture-cascade) the portal's capture is the answer", function()
		local ports, ran = scripted({ portal = { ok = true, code = 0 } })
		ports.wayland = true
		local path, reason = select(ports)
		helpers.assert_eq(path, ports.destination)
		helpers.assert_nil(reason)
		helpers.assert_eq(table.concat(ran, ","), "portal")
	end)

	helpers.it("(region-capture-cascade) Escape in the portal ends the cascade", function()
		local ports, ran = scripted({ portal = { ok = false, code = Region.EXIT_CANCELLED } })
		ports.wayland = true
		local path, reason = select(ports)
		helpers.assert_nil(path)
		helpers.assert_eq(reason, "cancelled")
		helpers.assert_eq(table.concat(ran, ","), "portal", "no second selector opens")
	end)

	helpers.it("(region-capture-cascade) an absent or failing tool passes to the next", function()
		local ports, ran = scripted({ portal = { ok = false, code = 1, error = "exit code 1" },
			gnome_screenshot = { ok = true, code = 0 } })
		ports.wayland = true
		local path = select(ports)
		helpers.assert_eq(path, ports.destination)
		helpers.assert_eq(table.concat(ran, ","), "portal,grim_slurp,gnome_screenshot")
	end)

	helpers.it("(region-capture-cascade) no tool, every tool failing and a hung selection are reasons", function()
		local ports = scripted({})
		ports.wayland = false
		local _, missing = select(ports)
		helpers.assert_eq(missing, "capture_tool_missing")
		local failing = scripted({ maim = { ok = false, code = 1 } })
		local _, failed = select(failing)
		helpers.assert_eq(failed, "capture_failed")
		local hung = scripted({ gnome_screenshot = { ok = false, timed_out = true } })
		local _, timed_out = select(hung)
		helpers.assert_eq(timed_out, "capture_timed_out")
	end)

	helpers.it("(region-capture-shell) the portal draws the region through D-Bus and its picture is the capture", function()
		local box = sandbox({})
		local picture = box.root .. "/portal.png"
		local handle = assert(io.open(picture, "wb")); handle:write("PNGDATA"); handle:close()
		write_program(box.bin .. "/gdbus", (gdbus(0, "file://" .. picture):gsub("@ROOT@", box.root)))
		write_program(box.bin .. "/gio", GIO)
		write_program(box.bin .. "/slurp", "printf ran > " .. box.root .. "/slurp_ran; exit 1")
		local path, reason = select(shell_ports(box, "WAYLAND_DISPLAY=wayland-0", true))
		helpers.assert_eq(path, box.out, tostring(reason))
		helpers.assert_eq(assert(io.open(box.out, "rb")):read("*a"), "PNGDATA")
		helpers.assert_eq(exists(picture), false, "the portal's own copy is removed")
		helpers.assert_eq(exists(box.root .. "/slurp_ran"), false, "slurp never ran")
		os.execute(helpers.program("rm") .. " -rf '" .. box.root .. "'")
	end)

	helpers.it("(region-capture-shell) Escape in the portal never opens slurp", function()
		local box = sandbox({ gio = GIO, slurp = "printf ran > @ROOT@/slurp_ran; exit 1" })
		write_program(box.bin .. "/gdbus", (gdbus(1, "file:///nowhere.png"):gsub("@ROOT@", box.root)))
		local path, reason = select(shell_ports(box, "WAYLAND_DISPLAY=wayland-0", true))
		helpers.assert_nil(path)
		helpers.assert_eq(reason, "cancelled")
		helpers.assert_eq(exists(box.root .. "/portal_called"), true, "the portal was asked")
		helpers.assert_eq(exists(box.root .. "/slurp_ran"), false, "slurp never ran")
		os.execute(helpers.program("rm") .. " -rf '" .. box.root .. "'")
	end)

	helpers.it("(region-capture-shell) without a portal client, grim and slurp capture the region", function()
		local box = sandbox({
			slurp = 'echo "10,10 50x20"',
			grim = 'for last; do :; done; printf png > "$last"',
		})
		local path, reason = select(shell_ports(box, "WAYLAND_DISPLAY=wayland-0", true))
		helpers.assert_eq(path, box.out, tostring(reason))
		helpers.assert_eq(assert(io.open(box.out, "rb")):read("*a"), "png")
		os.execute(helpers.program("rm") .. " -rf '" .. box.root .. "'")
	end)

	helpers.it("(region-capture-shell) a slurp Escape is a cancel, not a failure", function()
		local box = sandbox({ slurp = "exit 1", grim = "exit 1", ["gnome-screenshot"] = "printf ran > @ROOT@/gnome_ran" })
		local path, reason = select(shell_ports(box, "WAYLAND_DISPLAY=wayland-0", true))
		helpers.assert_nil(path)
		helpers.assert_eq(reason, "cancelled")
		helpers.assert_eq(exists(box.root .. "/gnome_ran"), false, "no second selector opens")
		os.execute(helpers.program("rm") .. " -rf '" .. box.root .. "'")
	end)

	helpers.it("(region-capture-shell) X11: maim's cancel is a cancel, its capture a capture", function()
		local box = sandbox({ maim = 'echo "Selection was cancelled by keystroke or right-click." >&2; exit 1' })
		local _, reason = select(shell_ports(box, "DISPLAY=:0 WAYLAND_DISPLAY=", false))
		helpers.assert_eq(reason, "cancelled")
		os.execute(helpers.program("rm") .. " -rf '" .. box.root .. "'")
		local drawn = sandbox({ maim = 'for last; do :; done; printf png > "$last"' })
		local path = select(shell_ports(drawn, "DISPLAY=:0 WAYLAND_DISPLAY=", false))
		helpers.assert_eq(path, drawn.out)
		os.execute(helpers.program("rm") .. " -rf '" .. drawn.root .. "'")
	end)

	helpers.it("(region-capture-shell) a session with no tool says so", function()
		local box = sandbox({})
		local path, reason = select(shell_ports(box, "WAYLAND_DISPLAY=wayland-0", true))
		helpers.assert_nil(path)
		helpers.assert_eq(reason, "capture_tool_missing")
		os.execute(helpers.program("rm") .. " -rf '" .. box.root .. "'")
	end)
end)
