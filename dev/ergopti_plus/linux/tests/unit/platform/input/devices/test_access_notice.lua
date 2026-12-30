--- tests/unit/platform/input/devices/test_access_notice.lua

--- ==============================================================================
--- MODULE: What A Refused Keyboard Tells The User
--- DESCRIPTION:
--- The daemon that cannot read the keyboard says what is wrong and what repairs
--- it. The cases cover what each installation is told to run and what is left to
--- read when the catalogue or the notifier fails too.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.platform.input_devices_fixture")
local Access = helpers.fresh_module("platform.input.access")

local FLATPAK_INFO = "/.flatpak-info"

--- An environment holding only these variables.
local function environment(variables)
	return function(name) return variables[name] end
end

--- Runs a body with the process environment replaced.
local function with_process_environment(variables, body)
	local getenv = os.getenv
	os.getenv = environment(variables)
	local ok, result = pcall(body)
	os.getenv = getenv
	if not ok then error(result, 0) end
	return result
end

--- Runs report() and returns its status, the printed lines and the notifications.
local function report(deps, detail)
	local lines, sent = {}, {}
	deps.print = function(line) lines[#lines + 1] = line end
	if deps.notifier == nil then
		deps.notifier = { send = function(body, options) sent[#sent + 1] = { body = body, options = options } end }
	end
	return Access.report(deps, detail), lines, sent
end

helpers.describe("access notice: the repair of each installation", function()
	helpers.it("is the installer beside the driver, unless an image or a sandbox says so", function()
		local expected = "bash '/opt/driver/install.sh' --setup-perms"
		for _, variables in ipairs({ {}, { APPIMAGE = "" }, { APPIMAGE = "relative.AppImage" }, { FLATPAK_ID = "" } }) do
			helpers.assert_eq(Access.setup_command({ script_dir = "/opt/driver", getenv = environment(variables) }), expected)
		end
	end)

	helpers.it("finds the running driver and the process environment by itself", function()
		local root = require("core.fs.engine.paths").driver_root()
		local command = with_process_environment({}, function() return Access.setup_command({}) end)
		helpers.assert_contains(command, root .. "/install.sh")
		helpers.assert_eq(with_process_environment({ APPIMAGE = "/a.AppImage" }, function()
			return Access.setup_command({ script_dir = "/opt/driver" })
		end), "'/a.AppImage'")
	end)

	helpers.it("reads the host's folder of a Flatpak from the sandbox's own file", function()
		local info = "[Application]\nname=x\n\n[Instance]\napp-path=/var/app/files\nbranch=stable\n"
		local command
		local served = Fixture.with_file(FLATPAK_INFO, info, function()
			command = Access.setup_command({ getenv = environment({ FLATPAK_ID = "x" }) })
		end)
		helpers.assert_contains(command, "sudo bash '/var/app/files/")
		helpers.assert_eq(served, { opened = 1, closed = 1 }, "the file is given back")
	end)

	helpers.it("refuses to guess a Flatpak's folder", function()
		local unknown = {
			{ "no file", nil }, { "no instance", "[Application]\nname=x\n" },
			{ "a relative folder", "[Application]\n\n[Instance]\napp-path=files\n" },
			{ "a folder of another section", "[Application]\n\n[Instance]\nid=1\n[Other]\napp-path=/other\n" },
		}
		for index = 1, #unknown do
			Fixture.with_file(FLATPAK_INFO, unknown[index][2], function()
				local built, failure = pcall(Access.setup_command, { getenv = environment({ FLATPAK_ID = "x" }) })
				helpers.assert_eq(built, false, unknown[index][1])
				helpers.assert_contains(failure, FLATPAK_INFO, "the refusal names the file")
			end)
		end
	end)

	helpers.it("reads the missing program from the process environment, refusing what is no name", function()
		local name = Access.MISSING_PROGRAM_ENV
		helpers.assert_eq(name, "ERGOPTI_MISSING_PROGRAM", "the variable the launcher sets")
		helpers.assert_eq(with_process_environment({ [name] = "g++_x-1.0" }, Access.missing_program), "g++_x-1.0")
		helpers.assert_eq(with_process_environment({}, Access.missing_program), nil)
		local accepted, failure = pcall(Access.missing_program, environment({ [name] = "a b" }))
		helpers.assert_eq(accepted, false)
		helpers.assert_contains(failure, name, "the refusal names the variable")
	end)
end)

helpers.describe("access notice: whether the session is denied", function()
	helpers.it("asks the device itself when no probe is given", function()
		local asked = {}
		Fixture.with_modules({ ["platform.input.device_access"] = { readable = function(path)
			asked[#asked + 1] = path
			return false, "EACCES"
		end } }, function()
			helpers.assert_eq(Access.is_denied("/dev/input/event3"), true)
		end)
		helpers.assert_eq(asked, { "/dev/input/event3" })
	end)

	helpers.it("is not denied a device it reads, whatever the code says", function()
		helpers.assert_eq(Access.is_denied("/dev/input/event3", function() return true, "EACCES" end), false)
	end)
end)

helpers.describe("access notice: what stays readable when something else fails", function()
	helpers.it("falls back to the message keys, each on its own", function()
		local keys = { title = Access.TITLE_KEY, body = Access.BODY_KEY, label = Access.NOTIFICATION_LABEL_KEY }
		local failures = {
			function() error("catalogue lost") end,
			function() return nil end,
			function() return 5 end,
		}
		for part, broken in pairs(keys) do
			for _, failure in ipairs(failures) do
				local _, lines, sent = report({ i18n = { init = function() error("no catalogue") end, get = function(key)
					if key == broken then return failure() end
					return "<" .. key .. ">"
				end } }, "event3")
				local function shown(name) return name == part and broken or "<" .. keys[name] .. ">" end
				helpers.assert_eq(#lines, 2, "the cause and the repair")
				helpers.assert_contains(lines[1], shown("title") .. " — event3")
				helpers.assert_eq(lines[2], shown("body"))
				helpers.assert_eq(sent, { { body = shown("body"),
					options = { title = shown("label"), level = "error", persistent = true } } })
			end
		end
	end)

	helpers.it("loads the catalogue before it reads it", function()
		local ready = false
		local _, lines = report({ i18n = { init = function() ready = true end,
			get = function() return ready and "read" or "too soon" end } }, "x")
		helpers.assert_eq(lines, { "read — x", "read" })
	end)

	helpers.it("shows the keys without a catalogue, and any detail", function()
		local status, lines, sent = report({}, nil)
		helpers.assert_eq(status, 78)
		helpers.assert_eq(lines, { "startup.linux_input_access_title — nil", "startup.linux_input_access_body" })
		helpers.assert_eq(sent[1].options.title, "startup.linux_input_access_label")
	end)

	helpers.it("writes a program's name as it is, even one a pattern would read", function()
		local _, lines = report({ program = "100%1", body_key = Access.MISSING_PROGRAM_BODY_KEY,
			i18n = { init = function() end, get = function() return "{1} then {1}" end } }, "x")
		helpers.assert_eq(lines[2], "100%1 then 100%1")
		helpers.assert_eq(Access.MISSING_PROGRAM_BODY_KEY, "startup.linux_input_access_missing_program_body")
	end)

	helpers.it("keeps its status when the notifier refuses or is none", function()
		local calls = 0
		local notifiers = { { send = function() calls = calls + 1; error("no notification server") end }, {},
			{ send = "text" }, false }
		for _, notifier in ipairs(notifiers) do
			helpers.assert_eq((report({ notifier = notifier }, "x")), 78)
		end
		helpers.assert_eq(calls, 1)
	end)

	helpers.it("prints on the console when nothing at all is given", function()
		local console, lines = print, {}
		print = function(line) lines[#lines + 1] = line end
		local ok, status = pcall(Access.report, nil, "x")
		print = console
		helpers.assert_eq({ ok, status, #lines }, { true, 78, 2 })
	end)
end)
