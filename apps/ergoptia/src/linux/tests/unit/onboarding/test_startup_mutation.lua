--- tests/unit/onboarding/test_startup_mutation.lua

--- ==============================================================================
--- MODULE: First-use Startup Boundary Tests
--- DESCRIPTION:
--- Pins how the configuration file is probed, what each probe outcome means and
--- the exact failure messages of the first-use wizard.
--- ==============================================================================

local helpers = require("tests.helpers")
local Startup = require("onboarding.ui.startup")
local Reader = require("core.fs.engine.regular_file_reader")

local function returning(...)
	local values, count = { ... }, select("#", ...)
	return function() return (table.unpack or unpack)(values, 1, count) end
end

local function file(close)
	return function() return { close = close } end
end

helpers.describe("first-use configuration probe", function()
	helpers.it("opens the given path for binary reading and closes it", function()
		local asked, closed = nil, nil
		local handle = {}
		handle.close = function(self) closed = self; return true end
		local absent, detail = Startup.config_absent("/c/config.toml", function(path, mode)
			asked = { path, mode }
			return handle
		end)
		helpers.assert_eq(absent, false)
		helpers.assert_nil(detail)
		helpers.assert_eq(asked, { "/c/config.toml", "rb" })
		helpers.assert_true(rawequal(closed, handle))
	end)

	helpers.it("cannot tell presence when the close is not literally confirmed", function()
		local cases = {
			{ returning(false, "busy"), "busy" },
			{ returning(nil), "nil" },
			{ returning("yes"), "yes" },
			{ function() error("io", 0) end, "io" },
		}
		for _, case in ipairs(cases) do
			local absent, detail = Startup.config_absent("/c", file(case[1]))
			helpers.assert_nil(absent)
			helpers.assert_eq(detail, case[2])
		end
	end)

	helpers.it("calls only a missing file absent", function()
		helpers.assert_eq(Startup.config_absent("/c", returning(nil, "no such file", Reader.ENOENT)), true)
		local absent, detail = Startup.config_absent("/c", returning(nil, "denied", "EACCES"))
		helpers.assert_nil(absent)
		helpers.assert_eq(detail, "denied")
	end)

	helpers.it("uses the regular-file opener by default", function()
		local genuine = Reader.open
		local asked
		Reader.open = function(path, mode)
			asked = { path, mode }
			return nil, "gone", Reader.ENOENT
		end
		local ok, absent = pcall(Startup.config_absent, "/c")
		Reader.open = genuine
		helpers.assert_true(ok, tostring(absent))
		helpers.assert_eq(absent, true)
		helpers.assert_eq(asked, { "/c", "rb" })
	end)
end)

helpers.describe("first-use wizard startup", function()
	local function run(graphical, open, show)
		local seen = { shown = {}, failures = {}, opened = 0 }
		local result = Startup.run({ graphical = graphical, path = "/c",
			open = function(...) seen.opened = seen.opened + 1; return open(...) end,
			show = function(app) seen.shown[#seen.shown + 1] = app; return show() end,
			fail = function(message) seen.failures[#seen.failures + 1] = message end })
		return result, seen
	end

	local missing = returning(nil, "no such file", Reader.ENOENT)

	helpers.it("does nothing without a graphical session", function()
		local result, seen = run(false, missing, returning(true))
		helpers.assert_eq(result, true)
		helpers.assert_eq({ seen.opened, #seen.shown, #seen.failures }, { 0, 0, 0 })
	end)

	helpers.it("shows the wizard only for an absent configuration", function()
		local result, seen = run(true, missing, returning(true))
		helpers.assert_eq(result, true)
		helpers.assert_eq(seen.shown, { "onboarding" })
		helpers.assert_eq(seen.failures, {})
		result, seen = run(true, file(returning(true)), returning(true))
		helpers.assert_eq(result, true)
		helpers.assert_eq(seen.shown, {})
		helpers.assert_eq(seen.failures, {})
	end)

	helpers.it("reports an uninspectable configuration without showing anything", function()
		local result, seen = run(true, returning(nil, "denied", "EACCES"), returning(true))
		helpers.assert_eq(result, false)
		helpers.assert_eq(seen.shown, {})
		helpers.assert_eq(seen.failures, { "First-use configuration could not be inspected: denied" })
	end)

	helpers.it("reports a wizard that did not open", function()
		for _, case in ipairs({
			{ returning(false), "false" },
			{ returning("yes"), "yes" },
			{ returning(nil), "nil" },
			{ function() error("no display", 0) end, "no display" },
		}) do
			local result, seen = run(true, missing, case[1])
			helpers.assert_eq(result, false)
			helpers.assert_eq(seen.failures, { "First-use wizard could not be opened: " .. case[2] })
		end
	end)
end)
