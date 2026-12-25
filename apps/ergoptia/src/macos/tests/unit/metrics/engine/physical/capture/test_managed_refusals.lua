--- tests/unit/metrics/engine/physical/capture/test_managed_refusals.lua

--- What the managed source owner answers when it is busy, refused or observed by
--- a caller that reenters or raises.
local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

--- Binds one managed source and returns its owner, token and capability.
local function bind(capture, controls)
	helpers.assert_eq(capture.init(controls.dependencies), true)
	local owner = {}
	local capability = assert(capture.bind_managed_source(owner))
	return owner, capability.identity(owner), capability
end

helpers.describe("managed physical source refusals", function()
	helpers.it("refuses a managed source while a plain session holds the owner", function()
		with_capture(function(capture, _, controls)
			capture.init(controls.dependencies)
			capture.start(controls.options)
			local capability, reason = capture.bind_managed_source({})
			helpers.assert_eq(capability, nil)
			helpers.assert_eq(reason, "source_busy")
		end)
	end)

	helpers.it("says why an unavailable selection was refused", function()
		with_capture(function(capture, _, controls)
			local owner, token, capability = bind(capture, controls)
			local ok, failure = pcall(capability.select_unavailable, owner, token, "")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("unavailable reason", 1, true) ~= nil, tostring(failure))
		end)
	end)

	helpers.it("raises a refused start as the port raised it", function()
		with_capture(function(capture, _, controls)
			local owner, token, capability = bind(capture, controls)
			local marker = "raised by the options"
			local options = setmetatable({}, { __index = function() error(marker, 0) end })
			local ok, failure = pcall(capability.start, owner, token, options)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(failure, marker)
		end)
	end)

	helpers.it("refuses a reentrant lease stop from inside its own stop observer", function()
		with_capture(function(capture, observed, controls)
			local owner, token, capability = bind(capture, controls)
			helpers.assert_eq(capability.start(owner, token, controls.options), true)
			local nested
			capability.stop_lease(owner, token, function() nested = { capability.stop_lease(owner, token) } end)
			observed.tasks[1].done(0)
			observed.tasks[1].settle()
			helpers.assert_eq(nested, { false, "source_pending" })
		end)
	end)

	helpers.it("reports a final stop observer that raises, and still retires", function()
		with_capture(function(capture, observed, controls)
			local owner, token, capability = bind(capture, controls)
			capability.shutdown(owner, token, function() error("observer broke") end)
			helpers.assert_eq(#observed.errors, 1)
			helpers.assert_true(observed.errors[1]:find("observer broke", 1, true) ~= nil, observed.errors[1])
			helpers.assert_eq(capability.retired(owner, token), true)
		end)
	end)

	helpers.it("stays pending, then retires, while accounting refuses its release", function()
		with_capture(function(capture, _, controls)
			local owner, token, capability = bind(capture, controls)
			helpers.assert_eq(capability.select_unavailable(owner, token, "unbound"), true)
			local release = controls.mode.release
			controls.mode.release = function() return false end
			local stopped, reason = capability.shutdown(owner, token)
			helpers.assert_eq(stopped, false)
			helpers.assert_eq(reason, "pending")
			controls.mode.release = release
			helpers.assert_eq(capability.shutdown(owner, token), true)
			helpers.assert_eq(capability.retired({}, token), false)
			helpers.assert_eq(capability.retired(owner, token), true)
		end)
	end)
end)
