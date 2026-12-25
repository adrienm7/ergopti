--- tests/unit/updater/engine/check/test_version_identity.lua

--- ==============================================================================
--- MODULE: Driver Version Identity
--- DESCRIPTION:
--- The version the updater compares releases with, and the row that shows it: a
--- package without a readable release version says it is unknown rather than a
--- source checkout, and an unresolvable commit is left out, never invented.
--- ==============================================================================

local helpers = require("tests.helpers")

local Version = helpers.load_module("updater.engine.version")
local Logger = require("core.logger.engine.shim")

local function logged(body)
	local lines, level = {}, Logger.get_level()
	Logger.set_level(10)
	Logger.set_sink(function(line) lines[#lines + 1] = tostring(line) end)
	local ok, failure = pcall(body)
	Logger.set_sink(nil)
	Logger.set_level(level)
	if not ok then error(failure, 0) end
	return table.concat(lines, "\n")
end

helpers.describe("driver version identity", function()
	helpers.it("(driver-version) an unreadable stamp is unknown, not a source checkout", function()
		local version, source
		local text = logged(function() version, source = Version.resolve({ fs = {}, shared_root = "/shared" }) end)
		helpers.assert_eq(version, Version.UNKNOWN)
		helpers.assert_eq(source, Version.SOURCE_UNKNOWN)
		helpers.assert_contains(text, "Version")
		helpers.assert_contains(text, "Driver version unknown: no file reader.")
	end)

	helpers.it("(driver-version) an unknown version source is refused at its caller", function()
		local ok, reason = pcall(function() Version.resolve_identity({ source = "nightly", version = "1.0.0" }) end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(reason:find("test_version_identity%.lua:%d+: unknown version source 'nightly'$") ~= nil,
			reason)
	end)

	helpers.it("(driver-version) a commit resolver that raises leaves the commit empty", function()
		local name = "diagnostics.engine.reports.snapshot"
		local real = package.loaded[name]
		package.loaded[name] = { resolve_commit = function() error("no repository") end }
		local identity
		local ok, failure = pcall(function()
			local text = logged(function()
				identity = Version.resolve_identity({ source = Version.SOURCE_BUILD, version = "1.2.3" })
			end)
			helpers.assert_contains(text, "Build commit resolution raised:")
			helpers.assert_contains(text, "1.2.3, commit " .. Version.UNKNOWN .. " ")
		end)
		package.loaded[name] = real
		helpers.assert_true(ok, tostring(failure))
		helpers.assert_eq(identity.commit, "")
		helpers.assert_eq(identity.version, "1.2.3")
	end)

	helpers.it("(driver-version) a resolved commit is named in the log and the row", function()
		local name = "diagnostics.engine.reports.snapshot"
		local real = package.loaded[name]
		package.loaded[name] = { resolve_commit = function() return "abc1234", "stamp" end }
		local identity, text
		local ok, failure = pcall(function()
			text = logged(function()
				identity = Version.resolve_identity({ source = Version.SOURCE_LOCAL })
			end)
		end)
		package.loaded[name] = real
		helpers.assert_true(ok, tostring(failure))
		helpers.assert_eq(identity.commit, "abc1234")
		helpers.assert_eq(identity.version, "")
		helpers.assert_contains(text, "commit abc1234 (commit read from: stamp).")
	end)
end)
