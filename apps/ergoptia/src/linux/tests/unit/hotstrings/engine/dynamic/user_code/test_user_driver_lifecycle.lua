--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_driver_lifecycle.lua

--- ==============================================================================
--- MODULE: Programmable Driver Lifecycle
--- DESCRIPTION:
--- The lifecycle both drivers share: what it reports, what it refuses, and the
--- posture it keeps through a failing source, a moved route and a stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Driver = require("hotstrings.engine.dynamic.user_code_driver")
local World = require("tests.unit.hotstrings.engine.dynamic.user_code.user_driver_world")

helpers.describe("programmable driver: construction and constants", function()
	helpers.it("needs a logger, a tag, a platform and every port", function()
		for _, name in ipairs({ "logger", "log", "platform" }) do
			local ports = World.new().ports
			ports[name] = nil
			local ok, failure = pcall(Driver.new, ports)
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(tostring(failure), "needs a logger")
		end
		for _, name in ipairs({ "read", "write", "config_dir", "translate", "notify", "default_time_seconds",
			"native_binding" }) do
			local ports = World.new().ports
			ports[name] = nil
			local ok, failure = pcall(Driver.new, ports)
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(tostring(failure), "port missing: " .. name)
		end
		for _, name in ipairs({ "apply_time", "claims", "defer_report", "preview_view" }) do
			local ports = World.new().ports
			ports[name] = 1
			local ok, failure = pcall(Driver.new, ports)
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(tostring(failure), "invalid user_code_driver port: " .. name)
		end
	end)

	helpers.it("names the source file and the error text", function()
		helpers.assert_eq(Driver.SOURCE_FILE, "personal_dynamic_hotstrings.lua")
		helpers.assert_eq(Driver.ERROR_TEXT_KEY, "menu.hotstrings.user_code.error")
		helpers.assert_eq(Driver.TIME_ACTIVATION_KEY, "hotstrings.dynamic.user_code.time_activation_seconds")
	end)

	helpers.it("answers quietly before it starts", function()
		local w = World.new()
		local module = w.module
		helpers.assert_eq(module.count(), 0)
		helpers.assert_eq(module.invalidate("t"), true)
		helpers.assert_eq(module.stop(), true)
		helpers.assert_eq(module.request("x@c"), false)
		helpers.assert_nil(module.preview("x@c"))
		helpers.assert_eq(module.is_enabled(), false)
		helpers.assert_eq((module.set_enabled(true)), false)
		helpers.assert_eq((module.set_time_activation(1)), false)
		helpers.assert_eq((module.reload()), false)
		helpers.assert_nil(module.scope_snapshot())
	end)
end)

helpers.describe("programmable driver: the source", function()
	helpers.it("reads the source at start and runs none of it", function()
		local w = World.new()
		w.source = "error('ran at boot')"
		helpers.assert_eq(w.module.start(w.native), true)
		helpers.assert_eq(#w.notified, 0)
		helpers.assert_eq(#w.warns, 0)
	end)

	helpers.it("starts over an unreadable source and says so", function()
		local w = World.new()
		w.status = "denied"
		helpers.assert_eq(w.module.start(w.native), true)
		helpers.assert_eq(#w.warns, 1)
		helpers.assert_contains(w.warns[1], "unreadable at start (source-read)")
	end)

	helpers.it("tells the platform to the factory and reports an unreadable source", function()
		local w = World.new()
		w.source = 'return function(api) return { { id = "a", suffix = "@c", preview = api.platform, '
			.. 'callback = print } } end'
		w.module.start(w.native)
		helpers.assert_eq((w.module.set_enabled(true)), true)
		helpers.assert_eq(w.module.preview("x@c").preview, "testos")
		w.status = "denied"
		helpers.assert_eq((w.module.reload()), false)
		helpers.assert_eq(w.module.problem(), "failed")
		helpers.assert_eq(w.module.is_enabled(), false)
	end)

	helpers.it("logs each different refusal once and drops the problem when switched off", function()
		local w = World.new()
		w.module.start(w.native)
		w.module.set_enabled(true)
		helpers.assert_contains(w.warns[1], "/owned/personal_dynamic_hotstrings.lua")
		w.source = "not lua!"
		w.module.set_enabled(true)
		helpers.assert_eq(#w.warns, 2)
		helpers.assert_contains(w.warns[2], "source-syntax")
		w.source = 'error("x")'
		w.module.set_enabled(true)
		helpers.assert_eq(#w.warns, 3, "another failure is another line")
		helpers.assert_eq((w.module.set_enabled(false)), true)
		helpers.assert_nil(w.module.problem())
		w.module.set_enabled(true)
		helpers.assert_eq(#w.warns, 4)
	end)
end)

helpers.describe("programmable driver: posture", function()
	helpers.it("refuses a posture that is no boolean", function()
		local w = World.ready()
		helpers.assert_eq((w.module.set_enabled("yes")), false)
		helpers.assert_eq(w.module.is_enabled(), true)
	end)

	helpers.it("does not run the factory again for an enabled source that did not move", function()
		local counting = "return function() programmable_runs = (programmable_runs or 0) + 1; "
			.. World.SOURCE:match("^return function%(%) (.*)$")
		rawset(_G, "programmable_runs", 0)
		local ok, failure = pcall(function()
			local w = World.ready(nil, counting)
			helpers.assert_eq((w.module.set_enabled(true)), true)
			helpers.assert_eq(rawget(_G, "programmable_runs"), 1)
			w.source = counting .. " "
			helpers.assert_eq((w.module.set_enabled(true)), true)
			helpers.assert_eq(rawget(_G, "programmable_runs"), 2)
			w.dir = "/other"
			helpers.assert_eq((w.module.set_enabled(true)), true)
			helpers.assert_eq(rawget(_G, "programmable_runs"), 3)
		end)
		rawset(_G, "programmable_runs", nil)
		if not ok then error(failure, 0) end
	end)

	helpers.it("stays disabled after a failed enable and says so to the next disable", function()
		local w = World.new()
		w.module.start(w.native)
		w.module.set_enabled(true)
		helpers.assert_eq((w.module.set_enabled(false)), true)
		helpers.assert_eq(w.module.is_enabled(), false)
	end)

	helpers.it("keeps the interval it was given over the default", function()
		local w = World.new()
		w.source = World.SOURCE
		w.module.start(w.native)
		helpers.assert_eq((w.module.set_time_activation(2)), true)
		w.module.set_enabled(true)
		helpers.assert_eq(w.module.time_activation(), 2)
		helpers.assert_eq((w.module.set_time_activation(2)), true)
	end)

	helpers.it("admits zero and refuses a negative, infinite or missing interval", function()
		local w = World.ready()
		for _, bad in ipairs({ -1, math.huge, 0 / 0, "1", false }) do
			helpers.assert_eq((w.module.set_time_activation(bad)), false, tostring(bad))
		end
		helpers.assert_eq(w.module.time_activation(), 0.5)
		helpers.assert_eq((w.module.set_time_activation(0)), true)
	end)

	helpers.it("applies the same interval once", function()
		local calls = 0
		local w = World.ready({ apply_time = function() calls = calls + 1; return true end })
		w.module.set_time_activation(0.5)
		helpers.assert_eq(calls, 1)
		w.module.set_time_activation(1)
		helpers.assert_eq(calls, 2)
	end)
end)

helpers.describe("programmable driver: stop", function()
	helpers.it("forgets everything at stop and starts again for another owner", function()
		local w = World.ready()
		helpers.assert_eq(w.module.stop(), true)
		helpers.assert_eq(w.module.is_enabled(), false)
		helpers.assert_eq(w.module.count(), 0)
		helpers.assert_nil(w.module.time_activation())
		helpers.assert_nil(w.module.problem())
		helpers.assert_eq(w.module.start({}), true)
		helpers.assert_eq(w.module.is_enabled(), false)
		helpers.assert_eq((w.module.set_enabled(false)), true)
	end)

	helpers.it("retains a refused cancellation through invalidate and stop", function()
		local w = World.ready()
		w.hold = true
		w.module.request("x@c")
		w.cancel_answer = false
		helpers.assert_eq(w.module.invalidate("t"), false)
		helpers.assert_eq(w.module.is_enabled(), false)
		helpers.assert_eq(w.module.stop(), false)
		helpers.assert_eq(w.module.start({}), false, "the generation is still owned")
		helpers.assert_eq((w.module.set_enabled(false)), false)
		w.cancel_answer = true
		helpers.assert_eq(w.module.stop(), true)
	end)
end)

helpers.describe("programmable driver: reports", function()
	local function failing(extra)
		local w = World.new(extra)
		w.source = 'return function() return { { id = "boom", suffix = "@b", preview = "B", '
			.. 'callback = function() error("x") end } } end'
		w.module.start(w.native)
		w.module.set_enabled(true)
		w.module.request("x@b")
		return w
	end

	helpers.it("warns for the user's script and notifies it as an error", function()
		local w = failing()
		helpers.assert_eq(w.warns[1],
			"Programmable hotstring script failed (execution-failed; rule=boom; content withheld).")
		helpers.assert_eq(#w.errors, 0)
		helpers.assert_eq(w.notified[1].severity, "error")
		helpers.assert_eq(w.notified[1].text, "T:menu.hotstrings.user_code.error")
	end)

	helpers.it("logs an error for a driver refusal", function()
		local w = World.ready()
		w.commit_answer = false
		w.module.request("x@c")
		helpers.assert_eq(w.errors[1],
			"Programmable hotstring refused (output-refused; rule=a; content withheld).")
	end)

	helpers.it("lets a deferred report decide, and reports when it declines", function()
		local seen = {}
		local w = failing({ defer_report = function(report, kind, id)
			seen = { kind, id, type(report) }
			return false
		end })
		helpers.assert_eq(seen[1], "execution-failed")
		helpers.assert_eq(seen[2], "boom")
		helpers.assert_eq(seen[3], "function")
		helpers.assert_eq(#w.notified, 0)
		w = failing({ defer_report = function() return nil end })
		helpers.assert_eq(#w.notified, 1)
	end)
end)
