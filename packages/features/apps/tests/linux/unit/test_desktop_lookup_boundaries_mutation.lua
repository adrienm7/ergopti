--- tests/unit/apps/test_desktop_lookup_boundaries_mutation.lua

--- ==============================================================================
--- MODULE: Desktop Worker and Lookup Boundary Tests (Linux)
--- DESCRIPTION:
--- Refusals of the two one-shot desktop workers, of the application chooser and
--- of the bounded desktop entry lookup, each played over doubles that record
--- what was reached after the point of refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_modules = require("tests.support.apps.module_overrides").with
local GioWorker = require("tests.support.apps.gio_worker_harness")
local Chooser = require("apps.ui.chooser")

local RESOLUTION = "apps.ui.desktop_application_resolution"
local GIO_WORKER = "apps.ui.desktop_application_resolution_worker"
local ENTRY = "/usr/share/applications/e.desktop"

local function callable(body)
	return setmetatable({}, { __call = function(_, ...) return body(...) end })
end





-- =====================================
-- =====================================
-- ======= 1/ Launch worker argv =======
-- =====================================
-- =====================================

helpers.describe("desktop opener worker: refused arguments", function()
	helpers.it("answers 64 before reaching any native port", function()
		local reached = 0
		local function reach() reached = reached + 1; return nil end
		with_modules({
			luv = { new_timer = reach },
			["core.process.engine.system_commands"] = { resolve = reach },
		}, function()
			local worker = helpers.fresh_module("apps.adapters.desktop_opener_worker")
			for label, argv in pairs({
				["empty target"] = { "", "5" },
				["leading NUL"] = { "\0/etc/passwd", "5" },
				["fractional index"] = { "t", "5", [1.5] = "extra" },
			}) do
				helpers.assert_eq(worker.run(argv), 64, label)
			end
			helpers.assert_eq(reached, 0)
		end)
	end)

	helpers.it("launches a target whatever its text", function()
		with_modules({
			["core.process.engine.system_commands"] = { resolve = function() return nil end },
			luv = {},
		}, function()
			local worker = helpers.fresh_module("apps.adapters.desktop_opener_worker")
			local stderr = io.stderr
			io.stderr = { write = function() end }
			local ok, status = pcall(worker.run, { "mutated", "5" })
			io.stderr = stderr
			helpers.assert_eq(ok, true)
			helpers.assert_eq(status, 69, "admitted, then refused only for the missing launcher")
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Chooser lookup =======
-- =================================
-- =================================

helpers.describe("Application chooser: refused paths and ports", function()
	helpers.it("derives no id from a relative path that spells an installed entry", function()
		helpers.assert_eq(Chooser.desktop_id(ENTRY), "e")
		helpers.assert_nil(Chooser.desktop_id((ENTRY:sub(2))))
	end)

	helpers.it("calls no lookup port that is not a function", function()
		local called, result = 0, nil
		with_modules({
			["core.ui.ui.native_dialog"] = { command = function() return "DIALOG" end },
			["core.ui.ui.modal"] = { run = function(fn) return fn() end },
		}, function()
			local shell = { quote = function(value) return value end,
				exec_checked = function() return true, ENTRY .. "\n" end }
			result = { Chooser.pick(shell, "T", {
				resolve = callable(function() called = called + 1; return ENTRY, "found" end),
				notify = function() return true end,
			}) }
		end)
		helpers.assert_eq(called, 0)
		helpers.assert_eq(result, { nil, "the selected application is not the effective native desktop entry" })
	end)

	helpers.it("runs nothing when the interpreter port is not a function", function()
		local ran, result = 0, nil
		with_modules({
			luv = { exepath = callable(function() return "/bin/lj" end) },
			["core.process.adapters.shell_runner"] = { quote = function(value) return value end,
				exec_checked = function() ran = ran + 1; return true, "/p/e.desktop\n" end },
			["core.ui.ui.modal"] = { run = function(fn) return fn() end },
		}, function()
			result = { helpers.fresh_module(RESOLUTION).resolve("id") }
		end)
		helpers.assert_eq(ran, 0)
		helpers.assert_eq(result, { [2] = "unavailable" })
	end)
end)





-- =============================
-- =============================
-- ======= 3/ Gio worker =======
-- =============================
-- =============================

helpers.describe("Gio desktop lookup worker: refusals stop there", function()
	helpers.it("refuses an id whose first byte is NUL before loading Gio", function()
		local seen = GioWorker.run({ arg = { "\0e" } }, GIO_WORKER)
		helpers.assert_eq(seen.status, 2)
		helpers.assert_eq(seen.loaded, {})
		helpers.assert_nil(seen.asked)
	end)

	helpers.it("opens no entry it could not release", function()
		for _, library in ipairs({ "gio.so", "gobject.so" }) do
			local seen = GioWorker.run({ missing = library }, GIO_WORKER)
			helpers.assert_eq(seen.status, 69, library)
			helpers.assert_nil(seen.asked, library)
		end
	end)

	helpers.it("neither reads nor releases an entry Gio did not return", function()
		for _, case in ipairs({ { no_info = true }, { new_fails = true } }) do
			local seen = GioWorker.run(case, GIO_WORKER)
			helpers.assert_eq(seen.status, 69)
			helpers.assert_eq(seen.released, {}, "nothing was opened, nothing is released")
		end
	end)
end)
