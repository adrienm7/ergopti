--- tests/unit/updater/engine/test_host_system_version.lua

--- ==============================================================================
--- MODULE: Updater Host System Version (macOS)
--- DESCRIPTION:
--- The running macOS version is read as major.minor.patch; an unreadable one is
--- said in the log and answered by nil, so no release is withheld on a guess.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

--- Reads the version through a fresh adapter over one host answer.
local function version(answer, case)
	Log.with_recorded_log({ "updater.adapters.host_system" }, function(lines)
		local Host = helpers.load_with_stubs("updater.adapters.host_system",
			{ host = { operatingSystemVersion = answer } })
		case(Host.version(), lines)
	end)
end

helpers.describe("updater host system version", function()
	helpers.it("formats all three parts and completes the missing ones with zero", function()
		for _, case in ipairs({
			{ { major = 12, minor = 3, patch = 1 }, "12.3.1" },
			{ { major = 15 }, "15.0.0" },
			{ { major = 15, minor = 2 }, "15.2.0" },
			{ { major = 15, patch = 4 }, "15.0.4" },
		}) do
			version(function() return case[1] end, function(read, lines)
				helpers.assert_eq(read, case[2])
				helpers.assert_eq(#lines, 0)
			end)
		end
	end)

	for label, answer in pairs({
		raised = function() error("no host") end,
		nothing = function() return nil end,
		text = function() return "12.3.1" end,
		no_major = function() return { minor = 3 } end,
		text_major = function() return { major = "12" } end,
	}) do
		helpers.it("answers nil and warns for an unreadable version (" .. label .. ")", function()
			version(answer, function(read, lines)
				helpers.assert_nil(read)
				helpers.assert_eq(Log.texts(lines, "warn"),
					{ "The macOS version is unreadable: no release is withheld for its minimum system." })
				helpers.assert_eq(lines[1].tag, "updater")
			end)
		end)
	end
end)
