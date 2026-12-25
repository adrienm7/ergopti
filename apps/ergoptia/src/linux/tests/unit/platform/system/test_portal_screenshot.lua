--- tests/unit/platform/system/test_portal_screenshot.lua

--- ==============================================================================
--- MODULE: Portal Screenshot Step Tests
--- DESCRIPTION:
--- The portal step of the region cascade runs for real under `sh`, against
--- stand-in `gdbus` and `gio` programs that answer as the portal does: the
--- Response signal read from the monitor, the file URI copied to the private
--- destination and the portal's own copy removed. Every refusal ends non-zero
--- with no file: no Wayland session, no client, a cancelled selection, a
--- failed call, an answer that never comes.
--- ==============================================================================

local helpers = require("tests.helpers")
local ProgramBox = require("tests.support.core.program_box")
local Portal = helpers.load_module("platform.system.portal_screenshot")

local uv = require("luv")

--- Writes a file and marks it executable.
local function write_program(path, body)
	local handle = assert(io.open(path, "wb"))
	handle:write("#!/bin/sh\n", body, "\n")
	handle:close()
	assert(uv.fs_chmod(path, 493))
end

--- Builds a sandbox: a PATH holding the stand-in programs and a "portal" picture.
--- @param opts table { code = response code, no_gdbus, no_gio, call_fails, silent }
local function sandbox(opts)
	opts = opts or {}
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-portal-XXXXXX"))
	local bin = root .. "/bin"
	assert(uv.fs_mkdir(bin, 448))
	-- The step's own utilities, linked in: the PATH holds nothing else, so a
	-- stand-in left out is truly absent even on a host that has the real one.
	for _, program in ipairs({ "mktemp", "grep", "sed", "sleep", "rm", "cp", "env", "sh" }) do
		for _, directory in ipairs({ "/usr/bin/", "/bin/" }) do
			if uv.fs_stat(directory .. program) then assert(uv.fs_symlink(directory .. program, bin .. "/" .. program)); break end
		end
	end
	local picture = root .. "/Screenshot from today.png"
	local handle = assert(io.open(picture, "wb")); handle:write("PNGDATA"); handle:close()
	local uri = "file://" .. root .. "/Screenshot%20from%20today.png"
	if not opts.no_gdbus then
		write_program(bin .. "/gdbus", table.concat({
			'case "$1" in',
			'monitor)',
			opts.silent and "	sleep 30" or table.concat({
				"	sleep 0.3",
				"	printf '%s\\n' \"/org/freedesktop/portal/desktop/request/1_9/other_1: org.freedesktop.portal.Request.Response (uint32 0, {})\"",
				"	printf '%s\\n' \"/org/freedesktop/portal/desktop/request/1_9/ergopti_$PPID: org.freedesktop.portal.Request.Response (uint32 " ..
					tostring(opts.code or 0) .. ", {'uri': <'" .. uri .. "'>})\"",
				"	sleep 30",
			}, "\n"),
			'	;;',
			'call)',
			'	printf "%s\\n" "$*" >> "' .. root .. '/calls"',
			opts.call_fails and "	exit 1" or "	exit 0",
			'	;;',
			'esac',
		}, "\n"))
	end
	if not opts.no_gio then
		write_program(bin .. "/gio", table.concat({
			'verb=$1; shift; [ "$1" = -- ] && shift',
			'case "$verb" in',
			'copy) src=${1#file://}; src=$(printf "%s" "$src" | sed "s/%20/ /g"); [ ! -e "$2" ] && cp "$src" "$2" ;;',
			'remove) src=${1#file://}; src=$(printf "%s" "$src" | sed "s/%20/ /g"); ' .. helpers.program("rm") .. ' -f "$src"; echo removed >> "' .. root .. '/removed" ;;',
			'esac',
		}, "\n"))
	end
	return { root = root, bin = bin, picture = picture, out = root .. "/capture.png" }
end

local function cleanup(box)
	os.execute(helpers.program("rm") .. " -rf '" .. box.root .. "'")
end

--- Runs the step as the cascade does: the destination reserved empty first.
--- @return integer exit code
local function run(box, interactive, env)
	local handle = assert(io.open(box.out, "wb")); handle:close()
	local command = "PATH='" .. box.bin .. "' " .. (env or "WAYLAND_DISPLAY=wayland-0") .. " "
		-- A wait of seconds in place of the minutes a user is given.
		.. ProgramBox.move((Portal.command(interactive):gsub("%-lt " .. Portal.WAIT_STEPS, "-lt 50")), box.bin, true) .. " '" .. box.out .. "' >/dev/null 2>&1"
	local ok, kind, code = os.execute(command)
	if ok == true then return 0 end
	if type(ok) == "number" then return ok / 256 end
	return kind == "exit" and code or 255
end

local function size(path)
	local stat = uv.fs_stat(path)
	return stat and stat.size or nil
end

helpers.describe("platform.system.portal_screenshot: the cascade's portal step", function()
	helpers.it("(portal-screenshot-region) copies the answered picture to the destination and removes the portal's copy", function()
		local box = sandbox()
		helpers.assert_eq(run(box, true), 0)
		helpers.assert_eq(size(box.out), 7, "the destination holds the portal's picture")
		helpers.assert_nil(uv.fs_stat(box.picture), "the portal's own copy is gone")
		local calls = assert(io.open(box.root .. "/calls", "rb")):read("*a")
		helpers.assert_contains(calls, "org.freedesktop.portal.Screenshot.Screenshot")
		helpers.assert_contains(calls, '"interactive": <true>', "a region is interactive")
		helpers.assert_contains(calls, '"handle_token": <"ergopti_', "the request carries its own token")
		cleanup(box)
	end)

	helpers.it("(portal-screenshot-region) the whole screen is not interactive", function()
		local box = sandbox()
		helpers.assert_eq(run(box, false), 0)
		helpers.assert_contains(assert(io.open(box.root .. "/calls", "rb")):read("*a"), '"interactive": <false>')
		cleanup(box)
	end)

	helpers.it("(portal-screenshot-refusal) a cancelled selection exits as the cascade's cancellation and leaves no picture", function()
		local box = sandbox({ code = 1 })
		helpers.assert_eq(run(box, true), 3)
		helpers.assert_eq(size(box.out), 0)
		helpers.assert_true(uv.fs_stat(box.picture) ~= nil, "nothing was copied or removed")
		cleanup(box)
	end)

	helpers.it("(portal-screenshot-refusal) any other response code fails", function()
		local box = sandbox({ code = 2 })
		helpers.assert_eq(run(box, true), 1)
		cleanup(box)
	end)

	helpers.it("(portal-screenshot-refusal) a refused call fails without waiting", function()
		local box = sandbox({ call_fails = true })
		helpers.assert_eq(run(box, true), 1)
		cleanup(box)
	end)

	helpers.it("(portal-screenshot-refusal) no Wayland session means no portal detour", function()
		local box = sandbox()
		helpers.assert_eq(run(box, true, "WAYLAND_DISPLAY="), 1)
		helpers.assert_nil(uv.fs_stat(box.root .. "/calls"), "the portal was never called")
		cleanup(box)
	end)

	helpers.it("(portal-screenshot-refusal) a missing gdbus or gio is a plain failure", function()
		local without_gdbus = sandbox({ no_gdbus = true })
		helpers.assert_eq(run(without_gdbus, true), 1)
		cleanup(without_gdbus)
		local without_gio = sandbox({ no_gio = true })
		helpers.assert_eq(run(without_gio, true), 1)
		cleanup(without_gio)
	end)

	helpers.it("(portal-screenshot-refusal) a portal that never answers ends the step", function()
		local box = sandbox({ silent = true })
		-- The shipped bound is minutes; the same script with a tiny bound proves it ends.
		local saved_steps = Portal.WAIT_STEPS
		package.loaded["platform.system.portal_screenshot"] = nil
		local fast = helpers.load_module("platform.system.portal_screenshot")
		fast.SCRIPT = fast.SCRIPT:gsub("lt " .. tostring(saved_steps), "lt 3")
		local handle = assert(io.open(box.out, "wb")); handle:close()
		local command = "PATH='" .. box.bin .. "' WAYLAND_DISPLAY=wayland-0 " .. ProgramBox.move(fast.command(true), box.bin, true)
			.. " '" .. box.out .. "' >/dev/null 2>&1"
		local ok, _, code = os.execute(command)
		helpers.assert_true(not (ok == true or ok == 0), "the step failed")
		helpers.assert_true(code ~= 0 or type(ok) == "number")
		package.loaded["platform.system.portal_screenshot"] = nil
		cleanup(box)
	end)

	helpers.it("(portal-screenshot-quoting) the script travels as one single-quoted word", function()
		local command = Portal.command(true)
		helpers.assert_true(command:find("^/bin/sh %-c '") ~= nil)
		helpers.assert_true(command:find(" ergopti%-portal true$") ~= nil)
		helpers.assert_eq(pcall(Portal.command, "yes"), false, "the mode is a boolean")
	end)

	helpers.it("(portal-screenshot-cascade) the LLM capture script tries the portal last, in both modes, and still parses", function()
		local Capture = helpers.load_module("platform.system.screen_capture")
		local script = Capture.SCRIPT
		local guard = '[ -n "$WAYLAND_DISPLAY" ] && has @{gdbus} && has @{gio}'
		local first = script:find(guard, 1, true)
		local second = first and script:find(guard, first + 1, true)
		helpers.assert_true(first ~= nil and second ~= nil, "the region and the full capture each carry the step")
		local region = script:sub(first, script:find("has @{maim}", first, true) or #script)
		helpers.assert_contains(region, "ergopti-portal true", "a region asks the portal interactively")
		helpers.assert_contains(script:sub(second), "ergopti-portal false", "the full screen does not")
		helpers.assert_true(script:find("has @{maim}", first, true) > first, "the portal comes before maim")
		local file = os.tmpname()
		local handle = assert(io.open(file, "wb")); handle:write(require("core.process.engine.system_commands").fill(script)); handle:close()
		local ok = os.execute("sh -n '" .. file .. "'")
		os.remove(file)
		helpers.assert_true(ok == true or ok == 0, "the generated script is valid shell")
		local gestures = assert(helpers.read_module_source("gestures.engine.manager"))
		helpers.assert_contains(gestures, 'require("platform.system.portal_screenshot").command(true)')
	end)
end)
