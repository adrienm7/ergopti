--- tests/unit/metrics/engine/physical/capture/test_unprintable_errors_and_release.lua

--- ==============================================================================
--- MODULE: A Capture Always Ends, And Lets Its Observers Go (macOS)
--- DESCRIPTION:
--- An error nobody can print must still end the capture with a verdict, or it
--- would seem to start for ever; and a finished stop holds nobody in memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

local function capturing(capture, controls)
	capture.init(controls.dependencies)
	helpers.assert_true(capture.start(controls.options))
	controls.verified()
	controls.open()
end

helpers.describe("the page question of a key position", function()
	helpers.it("refuses a page question that is not a function, even one that can be called", function()
		with_capture(function(capture, _, controls)
			capturing(capture, controls)
			local page = setmetatable({}, { __call = function() return true end })
			helpers.assert_eq(capture.capture_position(page, function() end), nil)
		end)
	end)
end)

helpers.describe("a clock reader that breaks", function()
	helpers.it("ends the capture when the clock reader raises an error that cannot be printed", function()
		with_capture(function(capture, observed, controls)
			local decode = controls.dependencies.decode
			controls.dependencies.decode = function(line)
				if line:find("clock", 1, true) then
					error(setmetatable({}, { __tostring = function() error("no text", 0) end }), 0)
				end
				return decode(line)
			end
			local verdicts = {}
			controls.dependencies.on_verdict = function(record) verdicts[#verdicts + 1] = record.state return true end
			capture.init(controls.dependencies)
			helpers.assert_true(capture.start(controls.options))
			controls.verified()
			controls.clocked()
			helpers.assert_eq({ capture.status().state, verdicts, #observed.errors }, { "failed", { "failed" }, 1 })
		end)
	end)
end)

--- Stops through an observer nobody else holds, and says whether it was let go.
local function released(stop, settle)
	local held, told = setmetatable({}, { __mode = "k" }), {}
	do
		local observer = function(value) told[#told + 1] = value end
		held[observer] = true
		stop(observer)
	end
	settle()
	collectgarbage()
	collectgarbage()
	helpers.assert_eq(told, { true })
	return next(held) == nil
end

helpers.describe("the observer of a finished stop", function()
	helpers.it("is let go by the stopped capture", function()
		with_capture(function(capture, observed, controls)
			capture.init(controls.dependencies)
			capture.start(controls.options)
			helpers.assert_true(released(capture.stop, function() observed.tasks[1].settle() end))
		end)
	end)

	helpers.it("is let go by the closed source", function()
		with_capture(function(capture, observed, controls)
			capture.init(controls.dependencies)
			local owner = {}
			local source = capture.bind_managed_source(owner)
			source.start(owner, source.identity(owner), controls.options)
			helpers.assert_true(released(capture.stop, function() observed.tasks[1].settle() end))
		end)
	end)
end)
