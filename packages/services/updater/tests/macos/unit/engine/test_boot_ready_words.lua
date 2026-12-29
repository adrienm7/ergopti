--- tests/unit/updater/engine/test_boot_ready_words.lua

--- ==============================================================================
--- MODULE: macOS Boot-Ready Reporter Wording
--- DESCRIPTION:
--- The launcher-facing reporter names the swap's environment variable and Quit
--- report, and each outcome of a report is logged in the release swap's words.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local TOKEN = "/private/tmp/ergopti-boot-ready.AbC123/ready"

--- Test ports over one environment; writes go to an in-memory file.
local function ports(environment, open_error)
	local written = {}
	return {
		getenv = function(name) return environment[name] end,
		io_open = function()
			if open_error then return nil, open_error end
			return {
				write = function(_, ...)
					written[#written + 1] = table.concat({ ... })
					return true
				end,
				close = function() return true end,
			}
		end,
		rename = function() return true end,
	}, written
end

--- Runs one case against a fresh reporter and a recording logger.
local function with_reporter(case)
	Log.with_recorded_log({ "updater.engine.boot_ready" }, function(lines)
		case(require("updater.engine.boot_ready"), lines)
	end)
end

helpers.describe("macOS boot-ready reporter wording", function()
	helpers.it("names the swap's environment variable and its Quit report", function()
		with_reporter(function(Ready)
			helpers.assert_eq(Ready.ENVIRONMENT, "ERGOPTI_UPDATER_BOOT_READY")
			helpers.assert_eq(Ready.QUIT_REPORT, "quit")
		end)
	end)

	helpers.it("logs a ready report and a Quit report under its own tag", function()
		with_reporter(function(Ready, lines)
			local deps, written = ports({ ERGOPTI_UPDATER_BOOT_READY = TOKEN, ERGOPTI_LAUNCHER_PID = "4242" })
			helpers.assert_eq(Ready.report("boot complete", deps), true)
			helpers.assert_eq(Ready.report_quit("menu_quit", deps), true)
			helpers.assert_eq(written, { "4242\n", "quit\n" })
			helpers.assert_eq(Log.texts(lines, "success"), {
				"Boot reported ready to the release swap (boot complete).",
				"The release swap was told that menu_quit quit the updated app.",
			})
			helpers.assert_eq(lines[1].tag, "updater_boot_ready")
		end)
	end)

	helpers.it("warns about a token outside the swap's folder", function()
		with_reporter(function(Ready, lines)
			local deps = ports({ ERGOPTI_UPDATER_BOOT_READY = "/etc/ready", ERGOPTI_LAUNCHER_PID = "4242" })
			helpers.assert_eq(Ready.report("boot complete", deps), false)
			helpers.assert_eq(Log.texts(lines, "warn"), { "Ignoring a boot-ready token outside the release swap's folder." })
		end)
	end)

	for _, pid in ipairs({ "absent", "0", "042", "4a", "a4" }) do
		helpers.it("refuses to report without the launcher's pid (" .. pid .. ")", function()
			with_reporter(function(Ready, lines)
				local deps, written = ports({ ERGOPTI_UPDATER_BOOT_READY = TOKEN,
					ERGOPTI_LAUNCHER_PID = pid ~= "absent" and pid or nil })
				helpers.assert_eq(Ready.report("boot complete", deps), false)
				helpers.assert_eq(written, {})
				helpers.assert_eq(Log.texts(lines, "error"),
					{ "The boot cannot report ready: the launcher exported no pid." })
			end)
		end)
	end

	helpers.it("says why no swap is waiting when the token cannot be written", function()
		with_reporter(function(Ready, lines)
			local deps = ports({ ERGOPTI_UPDATER_BOOT_READY = TOKEN, ERGOPTI_LAUNCHER_PID = "4242" }, "folder removed")
			helpers.assert_eq(Ready.report("boot complete", deps), false)
			helpers.assert_eq(Log.texts(lines, "info"), { "No release swap is waiting for this boot (folder removed)." })
		end)
	end)

	helpers.it("can report again once a test resets it", function()
		with_reporter(function(Ready)
			local deps, written = ports({ ERGOPTI_UPDATER_BOOT_READY = TOKEN, ERGOPTI_LAUNCHER_PID = "4242" })
			helpers.assert_eq(Ready.report("boot complete", deps), true)
			helpers.assert_eq(Ready.report("boot complete", deps), false)
			Ready.reset_for_tests()
			helpers.assert_eq(Ready.report("boot complete", deps), true)
			helpers.assert_eq(#written, 2)
		end)
	end)
end)
